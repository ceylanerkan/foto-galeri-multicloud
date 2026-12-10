<#
  Azure bootstrap: Terraform'un kendi kendine olusturamayacagi ("tavuk-yumurta") kaynaklar.
  Bir kez, yerelde, abonelik sahibi (Owner) ve kiraci yoneticisi olarak calistirilir
  (once: az login, gh auth login).
  Tekrar calistirmak guvenlidir (var olan kaynaklari atlar).

  Olusturulanlar:
    - Kaynak saglayici kayitlari (Storage, Web, DocumentDB, KeyVault, ...)
    - rg-tfstate + Terraform state storage account (versioning acik, shared key kapali) + tfstate container
    - github-actions app registration + service principal + federated credentials (GitHub OIDC, parola yok)
    - Rol atamalari: github-actions -> abonelikte Owner, state storage'da Storage Blob Data Contributor
                     calistiran kullanici -> state storage'da Storage Blob Data Contributor (yerel terraform icin)
                                             + abonelikte Key Vault Reader (secret adlarini gorur, degerlerini goremez)
    - Microsoft Graph Application.ReadWrite.OwnedBy (Entra app registration'larini Terraform yonetebilsin diye)

  Hicbir secret uretmez ve saklamaz.

  Calistirma:  powershell -ExecutionPolicy Bypass -File bootstrap\azure.ps1
#>
param(
  [string]$Location = 'swedencentral',  # West Europe bu abonelikte yeni musteri kabul etmiyor
  [string]$StateResourceGroup = 'rg-tfstate',
  [string]$StateStorageAccount = 'tfstateerkan333',
  [string]$StateContainer = 'tfstate',
  [string]$GitHubRepo = 'ceylanerkan/foto-galeri-multicloud',
  [string]$AppName = 'github-actions'
)

function Invoke-AzCli {
  $result = & az @args --only-show-errors
  if ($LASTEXITCODE -ne 0) { throw "Komut basarisiz: az $($args -join ' ')" }
  return $result
}

function Write-JsonTempFile([string]$Json) {
  $tmp = New-TemporaryFile
  [IO.File]::WriteAllText($tmp.FullName, $Json)
  return $tmp.FullName
}

# GitHub'in OIDC token'indaki "sub" oneki. 15 Temmuz 2026'dan sonra acilan repolarda ad + degismez ID icerir
# (repo:sahip@ID/repo@ID); elle yazmak yerine GitHub'dan okunur ki guven politikasi birebir eslessin.
function Get-GitHubSubjectPrefix([string]$Repo) {
  $response = & gh api "repos/$Repo/actions/oidc/customization/sub"
  if ($LASTEXITCODE -ne 0) { throw 'GitHub OIDC ayari okunamadi. Once: gh auth login' }
  $oidc = ($response -join '') | ConvertFrom-Json
  if (-not $oidc.use_default) { throw "Repo'da ozel OIDC subject sablonu var; bu betik varsayilan sablonu bekler." }
  if ($oidc.use_immutable_subject) { return $oidc.sub_claim_prefix }
  return "repo:$Repo"
}

function Set-RoleAssignment([string]$ObjectId, [string]$PrincipalType, [string]$Role, [string]$Scope) {
  # --assignee yerine principalId ile filtrele: yeni olusturulan kimlikler Graph'ta hemen gorunmeyebilir
  $principals = @(Invoke-AzCli role assignment list --role $Role --scope $Scope --query '[].principalId' -o tsv)
  if ($principals -notcontains $ObjectId) {
    Invoke-AzCli role assignment create --assignee-object-id $ObjectId --assignee-principal-type $PrincipalType --role $Role --scope $Scope -o none
    Write-Host "  + $Role -> $Scope"
  } else {
    Write-Host "  = $Role zaten var"
  }
}

$subscriptionId = Invoke-AzCli account show --query id -o tsv
$tenantId = Invoke-AzCli account show --query tenantId -o tsv
Write-Host "Abonelik: $subscriptionId  Tenant: $tenantId"

# 1) Kaynak saglayicilari (ucretsiz; yeni aboneliklerde kayitli gelmez)
Write-Host '[1/5] Kaynak saglayicilari kaydediliyor...'
$providers = @('Microsoft.Storage', 'Microsoft.Web', 'Microsoft.DocumentDB', 'Microsoft.KeyVault',
               'Microsoft.ManagedIdentity', 'Microsoft.Insights', 'Microsoft.OperationalInsights')
foreach ($p in $providers) { Invoke-AzCli provider register --namespace $p -o none }
do {
  $pending = @($providers | Where-Object { (Invoke-AzCli provider show --namespace $_ --query registrationState -o tsv) -ne 'Registered' })
  if ($pending.Count -gt 0) { Write-Host "  bekleniyor: $($pending -join ', ')"; Start-Sleep -Seconds 15 }
} while ($pending.Count -gt 0)

# 2) Terraform state storage
Write-Host '[2/5] Terraform state storage...'
Invoke-AzCli group create --name $StateResourceGroup --location $Location -o none
$existing = Invoke-AzCli storage account list --resource-group $StateResourceGroup --query "[?name=='$StateStorageAccount'].name" -o tsv
if (-not $existing) {
  $available = Invoke-AzCli storage account check-name --name $StateStorageAccount --query nameAvailable -o tsv
  if ($available -ne 'true') { throw "Storage adi '$StateStorageAccount' alinmis. -StateStorageAccount ile baska bir ad ver (or. ${StateStorageAccount}1)." }
  Invoke-AzCli storage account create --name $StateStorageAccount --resource-group $StateResourceGroup --location $Location `
    --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 `
    --allow-blob-public-access false --allow-shared-key-access false -o none
}
Invoke-AzCli storage account blob-service-properties update --account-name $StateStorageAccount --resource-group $StateResourceGroup --enable-versioning true -o none
$containerExists = Invoke-AzCli storage container-rm exists --storage-account $StateStorageAccount --resource-group $StateResourceGroup --name $StateContainer --query exists -o tsv
if ($containerExists -ne 'true') {
  Invoke-AzCli storage container-rm create --storage-account $StateStorageAccount --resource-group $StateResourceGroup --name $StateContainer -o none
}
$storageId = Invoke-AzCli storage account show --name $StateStorageAccount --resource-group $StateResourceGroup --query id -o tsv

# 3) GitHub Actions kimligi (OIDC)
Write-Host '[3/5] github-actions app registration + federated credentials...'
$appId = Invoke-AzCli ad app list --display-name $AppName --query '[0].appId' -o tsv
if (-not $appId) { $appId = Invoke-AzCli ad app create --display-name $AppName --sign-in-audience AzureADMyOrg --query appId -o tsv }
$spId = Invoke-AzCli ad sp list --filter "appId eq '$appId'" --query '[0].id' -o tsv
if (-not $spId) { $spId = Invoke-AzCli ad sp create --id $appId --query id -o tsv }

$subjectPrefix = Get-GitHubSubjectPrefix $GitHubRepo
$subjects = [ordered]@{
  'github-main' = "${subjectPrefix}:ref:refs/heads/main"
  'github-pr'   = "${subjectPrefix}:pull_request"
}
$existingCreds = Invoke-AzCli ad app federated-credential list --id $appId --query '[].name' -o tsv
foreach ($name in $subjects.Keys) {
  if ($existingCreds -notcontains $name) {
    $json = @{ name = $name; issuer = 'https://token.actions.githubusercontent.com'; subject = $subjects[$name]; audiences = @('api://AzureADTokenExchange') } | ConvertTo-Json -Compress
    $file = Write-JsonTempFile $json
    Invoke-AzCli ad app federated-credential create --id $appId --parameters "@$file" -o none
    Remove-Item $file
    Write-Host "  + $name ($($subjects[$name]))"
  }
}

# 4) Rol atamalari
Write-Host '[4/5] Rol atamalari...'
Set-RoleAssignment $spId 'ServicePrincipal' 'Owner' "/subscriptions/$subscriptionId"
Set-RoleAssignment $spId 'ServicePrincipal' 'Storage Blob Data Contributor' $storageId
$me = Invoke-AzCli ad signed-in-user show --query id -o tsv
Set-RoleAssignment $me 'User' 'Storage Blob Data Contributor' $storageId
# Portalda Key Vault secret ADLARINI gorebilmek icin (degerleri degil) - demo/ekran goruntusu
Set-RoleAssignment $me 'User' 'Key Vault Reader' "/subscriptions/$subscriptionId"

# 5) Microsoft Graph: Application.ReadWrite.OwnedBy (uygulama izni + yonetici onayi)
Write-Host '[5/5] Graph Application.ReadWrite.OwnedBy...'
$graphAppId = '00000003-0000-0000-c000-000000000000'
$roleId = '18a4783c-866b-4cc7-a460-3d5e5662c884'
$graphSpId = Invoke-AzCli ad sp show --id $graphAppId --query id -o tsv
# Sorguda parantez kullanma: Windows'ta az.cmd parantezli bagimsiz degiskenleri bozar
$assigned = @(Invoke-AzCli rest --method GET --uri "https://graph.microsoft.com/v1.0/servicePrincipals/$spId/appRoleAssignments" --query 'value[].appRoleId' -o tsv)
if ($assigned -notcontains $roleId) {
  Invoke-AzCli ad app permission add --id $appId --api $graphAppId --api-permissions "$roleId=Role" -o none
  $file = Write-JsonTempFile (@{ principalId = $spId; resourceId = $graphSpId; appRoleId = $roleId } | ConvertTo-Json -Compress)
  Invoke-AzCli rest --method POST --uri "https://graph.microsoft.com/v1.0/servicePrincipals/$spId/appRoleAssignments" --body "@$file" --headers 'Content-Type=application/json' -o none
  Remove-Item $file
  Write-Host '  + izin verildi ve onaylandi'
} else {
  Write-Host '  = zaten var'
}

Write-Host ''
Write-Host 'Bitti. GitHub repo Variables icin degerler:'
Write-Host "  AZURE_CLIENT_ID       = $appId"
Write-Host "  AZURE_TENANT_ID       = $tenantId"
Write-Host "  AZURE_SUBSCRIPTION_ID = $subscriptionId"
Write-Host "  (github-actions service principal object id: $spId)"
