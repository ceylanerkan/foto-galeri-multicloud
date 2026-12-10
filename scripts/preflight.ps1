<#
  Acilis oncesi kontrol: araclar, girisler, kotalar, butce alarmlari ve GitHub ayarlari hazir mi?
  SALT-OKUR: hicbir kaynak olusturmaz, degistirmez veya silmez.

  Bootstrap'tan once ve (degiskenler yazildi mi diye) sonra calistirilabilir.

  Calistirma:  powershell -ExecutionPolicy Bypass -File scripts\preflight.ps1
#>
param(
  [string]$GitHubRepo = 'ceylanerkan/foto-galeri-multicloud',
  [string]$AwsProfile = 'odev',
  [string]$AwsRegion = 'eu-north-1',
  [string]$AzureLocation = 'swedencentral',
  [string]$AzureStateAccount = 'tfstateerkan333',
  [string]$AwsStateBucket = 'tfstate-erkan333'
)

. "$PSScriptRoot\checks.ps1"
# Yeni kurulan araclar acik terminallerin PATH'inde olmayabilir
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')

Write-Section 'Araclar'
$missing = @()
foreach ($tool in 'git', 'node', 'az', 'aws', 'gh') {
  if (Get-Command $tool -ErrorAction SilentlyContinue) { Write-Ok $tool } else { $missing += $tool; Write-Fail "$tool bulunamadi" }
}
if ($missing.Count -gt 0) { exit (Complete-Checks) }

Write-Section 'Azure'
$account = Invoke-Json az account show -o json
if (-not $account) {
  Write-Fail 'Giris yok. Calistir: az login'
} else {
  Write-Ok "Giris var: $($account.name)"
  $subUrl = "https://management.azure.com/subscriptions/$($account.id)"

  $sub = Invoke-Json az rest --method get --url "${subUrl}?api-version=2021-04-01" -o json
  if ($sub) {
    Assert-Check ($sub.state -eq 'Enabled') 'Abonelik etkin' "Abonelik durumu: $($sub.state)"
    if ($sub.subscriptionPolicies.spendingLimit -eq 'On') { Write-Ok 'Harcama limiti acik (kredi bitince ucret kesilmez)' }
    else { Write-Warn 'Harcama limiti kapali: kredi bitince ucret olusabilir' }
  } else { Write-Warn 'Abonelik ayrintilari okunamadi' }

  $budgets = @(Invoke-Json az consumption budget list -o json)
  if (-not $script:CommandOk) { Write-Warn 'Butce alarmi okunamadi, portaldan kontrol et' }
  elseif ($budgets.Count -gt 0 -and $budgets[0]) { Write-Ok "Butce alarmi var: $($budgets[0].name)" }
  else { Write-Fail 'Butce alarmi yok' }

  $cosmos = @(Invoke-Json az cosmosdb list -o json) | Where-Object { $_.enableFreeTier }
  if (-not $script:CommandOk) { Write-Warn 'Cosmos DB hesaplari okunamadi' }
  elseif ($cosmos) { Write-Warn "Cosmos free tier kullanimda: $($cosmos.name) (bizim hesabimiz degilse kurulum basarisiz olur)" }
  else { Write-Ok 'Cosmos DB free tier hakki bos' }

  $flex = @(Invoke-Json az functionapp list-flexconsumption-locations -o json) | Where-Object { $_.name -eq $AzureLocation }
  if (-not $script:CommandOk) { Write-Warn 'Flex Consumption bolgeleri okunamadi' }
  else { Assert-Check ([bool]$flex) "Flex Consumption $AzureLocation bolgesinde destekleniyor" "Flex Consumption $AzureLocation bolgesinde yok" }

  $stateAccount = @(Invoke-Json az storage account list -o json) | Where-Object { $_.name -eq $AzureStateAccount }
  if ($stateAccount) {
    Write-Ok "Terraform state deposu kurulu: $AzureStateAccount"
  } else {
    $name = Invoke-Json az storage account check-name --name $AzureStateAccount -o json
    if (-not $name) { Write-Warn "$AzureStateAccount adi kontrol edilemedi" }
    else { Assert-Check $name.nameAvailable "Terraform state depo adi bos: $AzureStateAccount (bootstrap olusturacak)" "Depo adi alinmis: $AzureStateAccount" }
  }
}

Write-Section 'AWS'
$identity = Invoke-Json aws sts get-caller-identity --profile $AwsProfile --region $AwsRegion --output json
if (-not $identity) {
  Write-Fail "Giris yok veya suresi dolmus. Calistir: aws login --profile $AwsProfile"
} else {
  Write-Ok "Giris var: hesap $($identity.Account)"

  $plan = Invoke-Json aws freetier get-account-plan-state --profile $AwsProfile --region us-east-1 --output json
  if ($plan) {
    Write-Ok "Hesap plani: $($plan.accountPlanType), kalan kredi: $($plan.accountPlanRemainingCredits.amount) $($plan.accountPlanRemainingCredits.unit), bitis: $($plan.accountPlanExpirationDate)"
  } else { Write-Warn 'Hesap plani okunamadi, AWS konsolundan kontrol et' }

  $budgets = Invoke-Json aws budgets describe-budgets --account-id $identity.Account --profile $AwsProfile --region us-east-1 --output json
  if (-not $script:CommandOk) { Write-Warn 'Butce alarmi okunamadi, AWS konsolundan kontrol et' }
  elseif ($budgets.Budgets) { Write-Ok "Butce alarmi var: $(@($budgets.Budgets)[0].BudgetName)" }
  else { Write-Fail 'Butce alarmi yok' }

  $head = (& aws s3api head-bucket --bucket $AwsStateBucket --profile $AwsProfile --region $AwsRegion 2>&1 | Out-String)
  if ($LASTEXITCODE -eq 0) { Write-Ok "Terraform state bucket'i kurulu: $AwsStateBucket" }
  elseif ($head -match '404') { Write-Ok "Terraform state bucket adi bos: $AwsStateBucket (bootstrap olusturacak)" }
  elseif ($head -match '403') { Write-Fail "Bucket adi baska bir hesapta: $AwsStateBucket" }
  else { Write-Warn "$AwsStateBucket kontrol edilemedi" }
}

Write-Section 'GitHub'
$repo = Invoke-Json gh api "repos/$GitHubRepo"
if (-not $repo) {
  Write-Fail 'Repo okunamadi. Calistir: gh auth login'
} else {
  Assert-Check ($repo.visibility -eq 'public') "Repo public: $GitHubRepo" "Repo public degil: $GitHubRepo"

  $auth = (& gh auth status 2>&1 | Out-String)
  Assert-Check ($auth -match "'workflow'") "gh girisinde 'workflow' izni var" "gh girisinde 'workflow' izni yok. Calistir: gh auth refresh -h github.com -s workflow"

  $expected = 'AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'AZURE_SUBSCRIPTION_ID', 'AWS_ROLE_ARN', 'AWS_REGION', 'GA_MEASUREMENT_ID', 'COSMOS_READER_OBJECT_ID'
  $vars = @((Invoke-Json gh api "repos/$GitHubRepo/actions/variables?per_page=100").variables | ForEach-Object { $_.name })
  $absent = @($expected | Where-Object { $vars -notcontains $_ })
  if ($absent.Count -eq 0) { Write-Ok 'Repo Variables tamam' }
  else { Write-Warn "Eksik repo Variables: $($absent -join ', ') (bootstrap\github.ps1 yazar)" }
}

exit (Complete-Checks)
