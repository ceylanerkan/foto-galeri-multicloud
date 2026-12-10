<#
  GitHub repo Variables: workflow'larin bulutlara OIDC ile girmesi icin gereken (secret OLMAYAN) degerler.
  azure.ps1 ve aws.ps1'den sonra calistirilir (az login, aws login --profile odev, gh auth login gerekli).

  Calistirma:  powershell -ExecutionPolicy Bypass -File bootstrap\github.ps1
#>
param(
  [string]$GitHubRepo = 'ceylanerkan/foto-galeri-multicloud',
  [string]$AzureAppName = 'github-actions',
  [string]$AwsProfile = 'odev',
  [string]$AwsRegion = 'eu-north-1',
  [string]$AwsRoleName = 'github-actions-role',
  [string]$GaMeasurementId = 'G-2GBM5KC2FG'
)

function Get-CliValue {
  $exe, $rest = $args
  $result = & $exe @rest
  if ($LASTEXITCODE -ne 0 -or -not $result) { throw "Deger alinamadi: $($args -join ' ')" }
  return $result
}

$awsAccountId = Get-CliValue aws sts get-caller-identity --query Account --output text --profile $AwsProfile
$vars = [ordered]@{
  AZURE_CLIENT_ID         = Get-CliValue az ad app list --display-name $AzureAppName --query '[0].appId' -o tsv
  AZURE_TENANT_ID         = Get-CliValue az account show --query tenantId -o tsv
  AZURE_SUBSCRIPTION_ID   = Get-CliValue az account show --query id -o tsv
  AWS_ROLE_ARN            = "arn:aws:iam::${awsAccountId}:role/$AwsRoleName"
  AWS_REGION              = $AwsRegion
  GA_MEASUREMENT_ID       = $GaMeasurementId
  # Betigi calistiran kullanici: Cosmos DB kayitlarini portalda salt-okur gorebilsin (infra/azure/cosmos.tf)
  COSMOS_READER_OBJECT_ID = Get-CliValue az ad signed-in-user show --query id -o tsv
}

foreach ($name in $vars.Keys) {
  & gh variable set $name --body $vars[$name] --repo $GitHubRepo
  if ($LASTEXITCODE -ne 0) { throw "gh variable set $name basarisiz" }
}
& gh variable list --repo $GitHubRepo
