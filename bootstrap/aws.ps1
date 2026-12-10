<#
  AWS bootstrap: Terraform'un kendi kendine olusturamayacagi ("tavuk-yumurta") kaynaklar.
  Bir kez, yerelde calistirilir (once: aws login --profile odev, gh auth login). Tekrar calistirmak guvenlidir.

  Olusturulanlar:
    - Terraform state S3 bucket'i (versioning acik, tum public erisim kapali, SSE-S3 sifreleme varsayilan)
    - GitHub OIDC identity provider (token.actions.githubusercontent.com)
    - github-actions-role: sadece bu repodaki main branch ve pull_request isleri ustlenebilir

  Hicbir erisim anahtari (access key) uretmez; GitHub Actions kisa omurlu OIDC token'i ile girer.

  Calistirma:  powershell -ExecutionPolicy Bypass -File bootstrap\aws.ps1
#>
param(
  [string]$AwsProfile = 'odev',
  [string]$Region = 'eu-north-1',
  [string]$StateBucket = 'tfstate-erkan333',
  [string]$GitHubRepo = 'ceylanerkan/foto-galeri-multicloud',
  [string]$RoleName = 'github-actions-role'
)

function Invoke-AwsCli {
  $result = & aws @args --profile $AwsProfile --region $Region
  if ($LASTEXITCODE -ne 0) { throw "Komut basarisiz: aws $($args -join ' ')" }
  return $result
}

function Test-AwsCli {
  & aws @args --profile $AwsProfile --region $Region 2>$null | Out-Null
  return ($LASTEXITCODE -eq 0)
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

$accountId = Invoke-AwsCli sts get-caller-identity --query Account --output text
Write-Host "AWS hesap: $accountId  Bolge: $Region"

# 1) Terraform state bucket
Write-Host '[1/3] Terraform state bucket...'
if (-not (Test-AwsCli s3api head-bucket --bucket $StateBucket)) {
  Invoke-AwsCli s3api create-bucket --bucket $StateBucket --create-bucket-configuration "LocationConstraint=$Region" | Out-Null
  Write-Host "  + $StateBucket olusturuldu"
}
Invoke-AwsCli s3api put-bucket-versioning --bucket $StateBucket --versioning-configuration Status=Enabled
Invoke-AwsCli s3api put-public-access-block --bucket $StateBucket --public-access-block-configuration 'BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true'

# 2) GitHub OIDC provider
Write-Host '[2/3] GitHub OIDC provider...'
$oidcArn = "arn:aws:iam::${accountId}:oidc-provider/token.actions.githubusercontent.com"
if (-not (Test-AwsCli iam get-open-id-connect-provider --open-id-connect-provider-arn $oidcArn)) {
  Invoke-AwsCli iam create-open-id-connect-provider --url https://token.actions.githubusercontent.com --client-id-list sts.amazonaws.com | Out-Null
  Write-Host '  + olusturuldu'
}

# 3) github-actions-role
Write-Host "[3/3] $RoleName..."
$subjectPrefix = Get-GitHubSubjectPrefix $GitHubRepo
$trust = @{
  Version   = '2012-10-17'
  Statement = @(@{
    Effect    = 'Allow'
    Principal = @{ Federated = $oidcArn }
    Action    = 'sts:AssumeRoleWithWebIdentity'
    Condition = @{
      StringEquals = @{
        'token.actions.githubusercontent.com:aud' = 'sts.amazonaws.com'
        'token.actions.githubusercontent.com:sub' = @("${subjectPrefix}:ref:refs/heads/main", "${subjectPrefix}:pull_request")
      }
    }
  })
} | ConvertTo-Json -Depth 10 -Compress
$file = Write-JsonTempFile $trust
$fileUri = 'file://' + ($file -replace '\\', '/')
if (-not (Test-AwsCli iam get-role --role-name $RoleName)) {
  Invoke-AwsCli iam create-role --role-name $RoleName --assume-role-policy-document $fileUri --description 'GitHub Actions (OIDC) - Terraform ve deploy' | Out-Null
  Write-Host '  + rol olusturuldu'
} else {
  Invoke-AwsCli iam update-assume-role-policy --role-name $RoleName --policy-document $fileUri
  Write-Host '  = rol vardi, guven politikasi guncellendi'
}
Remove-Item $file
# Terraform IAM/S3/Lambda/Secrets Manager kaynaklarini yonettigi icin genis yetki; guven politikasi sadece bu repo ile sinirli.
Invoke-AwsCli iam attach-role-policy --role-name $RoleName --policy-arn arn:aws:iam::aws:policy/AdministratorAccess

Write-Host ''
Write-Host 'Bitti. GitHub repo Variables icin degerler:'
Write-Host "  AWS_ROLE_ARN = arn:aws:iam::${accountId}:role/$RoleName"
Write-Host "  AWS_REGION   = $Region"
