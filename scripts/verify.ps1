<#
  Deploy sonrasi dogrulama: odevin zorunlu bilesenleri gercekten calisiyor ve guvenli mi?
  SALT-OKUR: hicbir kaynagi degistirmez; secret DEGERLERINI okumaz ve yazdirmaz.

  Once: az login, aws login --profile odev.
  Calistirma:  powershell -ExecutionPolicy Bypass -File scripts\verify.ps1
#>
param(
  [string]$ResourceGroup = 'rg-fotogaleri',
  [string]$AwsProfile = 'odev',
  [string]$AwsRegion = 'eu-north-1',
  [string]$LambdaName = 'fotogaleri-thumbnail',
  [string]$CallbackSecretName = 'fotogaleri/lambda-callback-secret',
  [string]$GaMeasurementId = 'G-2GBM5KC2FG'
)

. "$PSScriptRoot\checks.ps1"
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')

# curl.exe: Windows PowerShell'in Invoke-WebRequest'i 4xx yanitlarda hata firlatir
function Get-HttpStatus { [int](& curl.exe -s -o NUL -w '%{http_code}' --max-time 60 @args) }
function Get-HttpBody { (& curl.exe -s --max-time 60 @args) -join "`n" }
function Get-AllowedOrigin([string]$Url, [string]$Origin, [string]$Method) {
  $headers = & curl.exe -s -D - -o NUL --max-time 60 -X OPTIONS -H "Origin: $Origin" -H "Access-Control-Request-Method: $Method" $Url
  $line = $headers | Where-Object { $_ -match '^access-control-allow-origin:' } | Select-Object -First 1
  if ($line) { return ($line -replace '^[^:]+:\s*', '').Trim() }
  return ''
}
function Get-Arm([string]$Path, [string]$ApiVersion, [string]$Method = 'get') {
  Invoke-Json az rest --method $Method --url "https://management.azure.com${Path}?api-version=$ApiVersion" -o json
}
function Invoke-AwsJson { Invoke-Json aws @args --profile $AwsProfile --region $AwsRegion --output json }

$account = Invoke-Json az account show -o json
if (-not $account) { Write-Fail 'Azure girisi yok. Calistir: az login'; exit (Complete-Checks) }
if (-not (Invoke-AwsJson sts get-caller-identity)) { Write-Fail "AWS girisi yok. Calistir: aws login --profile $AwsProfile"; exit (Complete-Checks) }

$rg = "/subscriptions/$($account.id)/resourceGroups/$ResourceGroup/providers"
$site = @((Get-Arm "$rg/Microsoft.Web/sites" '2023-12-01').value)[0]
$swa = @((Get-Arm "$rg/Microsoft.Web/staticSites" '2023-12-01').value)[0]
if (-not $site -or -not $swa) { Write-Fail "$ResourceGroup icinde Function App / Static Web App yok: henuz deploy edilmemis"; exit (Complete-Checks) }
$api = "https://$($site.properties.defaultHostName)"
$web = "https://$($swa.properties.defaultHostname)"
$evil = 'https://example.com'
Write-Host "Site: $web"
Write-Host "API:  $api"

Write-Section 'Web arayuzu + Analytics'
$html = Get-HttpBody "$web/"
Assert-Check ($html -match '<title>Foto Galeri</title>') 'Site aciliyor'
$bundle = ''
if ($html -match 'src="(/assets/[^"]+\.js)"') { $bundle = Get-HttpBody "$web$($Matches[1])" }
Assert-Check ($bundle.Contains($GaMeasurementId)) "GA4 olcum kimligi sitede: $GaMeasurementId" 'GA4 olcum kimligi sitede yok (GA_MEASUREMENT_ID degiskenine bak)'
Assert-Check ($bundle.Contains('upload_photo')) "Ozel GA4 event'i sitede: upload_photo"

Write-Section 'Backend API + kimlik dogrulama'
Assert-Check ((Get-HttpStatus "$api/api/health") -eq 200) 'API ayakta (/api/health -> 200)'
Assert-Check ((Get-HttpStatus "$api/api/photos") -eq 401) "Token'siz istek reddediliyor (401)"
Assert-Check ((Get-HttpStatus -H 'Authorization: Bearer sahte.token.degeri' "$api/api/photos") -eq 401) 'Sahte token reddediliyor (401)'
$callback = "$api/api/photos/00000000-0000-0000-0000-000000000000/processed"
Assert-Check ((Get-HttpStatus -X POST -H 'Content-Length: 0' "$callback") -eq 401) "Sirsiz Lambda callback'i reddediliyor (401)"
Assert-Check ((Get-AllowedOrigin "$api/api/photos" $web 'GET') -eq $web) 'API CORS: site adresi izinli'
Assert-Check ((Get-AllowedOrigin "$api/api/photos" $evil 'GET') -eq '') 'API CORS: baska site izinli degil'

Write-Section 'Veritabani (Cosmos DB)'
$cosmos = @((Get-Arm "$rg/Microsoft.DocumentDB/databaseAccounts" '2024-05-15').value)[0]
Assert-Check ([bool]$cosmos.properties.enableFreeTier) 'Free tier acik'
Assert-Check ([bool]$cosmos.properties.disableLocalAuth) 'Anahtarla erisim kapali (yalnizca Entra ID)'

Write-Section 'Secrets (Key Vault + Secrets Manager)'
$settings = (Get-Arm "$($site.id)/config/appsettings/list" '2023-12-01' 'post').properties
$secretSettings = 'AWS_ACCESS_KEY_ID', 'AWS_SECRET_ACCESS_KEY', 'CALLBACK_SECRET'
$plain = @($secretSettings | Where-Object { -not ([string]$settings.$_).StartsWith('@Microsoft.KeyVault(') })
Assert-Check ($settings -and $plain.Count -eq 0) "App settings'te duz secret yok, hepsi Key Vault reference" "Key Vault reference olmayan ayar: $($plain -join ', ')"
if ($settings.AzureWebJobsStorage) { Write-Fail "App settings'te AzureWebJobsStorage var: managed identity ayariyla cakisir" }
else { Write-Ok 'Function storage baglantisi managed identity ile' }

$refs = @((Get-Arm "$($site.id)/config/configreferences/appsettings" '2023-12-01').value)
foreach ($name in $secretSettings) {
  $ref = $refs | Where-Object { $_.name -eq $name }
  if (-not $ref) { Write-Warn "$name durumu okunamadi: portalda Function App > Environment variables'a bak" }
  else { Assert-Check ($ref.properties.status -eq 'Resolved') "$name Key Vault'tan okunuyor" "$name cozulemedi: $($ref.properties.status)" }
}
$vault = @((Get-Arm "$rg/Microsoft.KeyVault/vaults" '2023-07-01').value)[0]
$names = @(Invoke-Json az keyvault secret list --vault-name $vault.name -o json | ForEach-Object { $_.name })
if ($script:CommandOk) { Assert-Check ($names.Count -ge 3) "Key Vault secret adlari: $($names -join ', ')" "Key Vault'ta 3 secret bekleniyordu, bulunan: $($names.Count)" }
else { Write-Warn 'Key Vault secret adlari okunamadi (Key Vault Reader rolu gerekli)' }
Assert-Check ([bool](Invoke-AwsJson secretsmanager describe-secret --secret-id $CallbackSecretName)) "Secrets Manager: $CallbackSecretName"

Write-Section 'Object storage (S3)'
$bucket = $settings.S3_BUCKET
$s3Url = "https://$bucket.s3.$AwsRegion.amazonaws.com"
$block = (Invoke-AwsJson s3api get-public-access-block --bucket $bucket).PublicAccessBlockConfiguration
Assert-Check ($block.BlockPublicAcls -and $block.IgnorePublicAcls -and $block.BlockPublicPolicy -and $block.RestrictPublicBuckets) "Bucket private, public erisim tamamen kapali: $bucket"
Assert-Check ((Get-HttpStatus "$s3Url/") -eq 403) 'Anonim istek reddediliyor (403)'
Assert-Check ((Get-AllowedOrigin "$s3Url/uploads/test.jpg" $web 'PUT') -eq $web) 'S3 CORS: site adresi PUT yapabilir'
Assert-Check ((Get-AllowedOrigin "$s3Url/uploads/test.jpg" $evil 'PUT') -eq '') 'S3 CORS: baska site izinli degil'

Write-Section 'Olay tetiklemeli fonksiyon (Lambda)'
$lambda = Invoke-AwsJson lambda get-function-configuration --function-name $LambdaName
Assert-Check ($lambda.State -eq 'Active') "Lambda etkin: $LambdaName ($($lambda.Runtime))" "Lambda etkin degil: $LambdaName"
$trigger = @((Invoke-AwsJson s3api get-bucket-notification-configuration --bucket $bucket).LambdaFunctionConfigurations)[0]
$prefix = @($trigger.Filter.Key.FilterRules | Where-Object { $_.Name -eq 'prefix' })[0].Value
Assert-Check ($trigger.LambdaFunctionArn -eq $lambda.FunctionArn -and $prefix -eq 'uploads/') 'S3 ObjectCreated (uploads/) -> Lambda baglantisi var'
$uploads = @((Invoke-AwsJson s3api list-objects-v2 --bucket $bucket --prefix uploads/).Contents | Where-Object { $_ }).Count
$thumbs = @((Invoke-AwsJson s3api list-objects-v2 --bucket $bucket --prefix thumbnails/).Contents | Where-Object { $_ }).Count
if ($uploads -eq 0) { Write-Warn 'Henuz fotograf yuklenmemis: siteden bir fotograf yukleyip tekrar calistir' }
else { Assert-Check ($thumbs -eq $uploads) "Her fotografin kucuk resmi var ($thumbs/$uploads)" "Kucuk resmi eksik fotograf var ($thumbs/$uploads): Lambda loglarina bak" }

Write-Host ''
Write-Host 'Elle bakilacak: tarayicida giris, yukleme ve GA4 > Raporlar > Gercek zamanli ekraninda upload_photo.'
exit (Complete-Checks)
