# preflight.ps1 ve verify.ps1'in ortak yardimcilari. Tek basina calistirilmaz.

$script:WarnCount = 0
$script:FailCount = 0
$script:CommandOk = $true

function Write-Section([string]$Title) { Write-Host ''; Write-Host $Title -ForegroundColor Cyan }
function Write-Ok([string]$Message) { Write-Host "  [OK]    $Message" -ForegroundColor Green }
function Write-Warn([string]$Message) { $script:WarnCount++; Write-Host "  [UYARI] $Message" -ForegroundColor Yellow }
function Write-Fail([string]$Message) { $script:FailCount++; Write-Host "  [HATA]  $Message" -ForegroundColor Red }

# Kosul dogruysa OK, degilse HATA yazar
function Assert-Check([bool]$Condition, [string]$Message, [string]$FailMessage = "Saglanmadi -> $Message") {
  if ($Condition) { Write-Ok $Message } else { Write-Fail $FailMessage }
}

# Komutu calistirir, JSON ciktisini nesneye cevirir. Basarisizsa $null doner ve $script:CommandOk = $false olur.
function Invoke-Json {
  $exe, $rest = $args
  $output = & $exe @rest 2>$null
  $script:CommandOk = ($LASTEXITCODE -eq 0)
  if (-not $script:CommandOk -or -not $output) { return $null }
  $value = ($output -join "`n") | ConvertFrom-Json
  return $value
}

# Sonucu ozetler ve cikis kodunu dondurur (HATA varsa 1)
function Complete-Checks {
  Write-Host ''
  $color = if ($script:FailCount -gt 0) { 'Red' } elseif ($script:WarnCount -gt 0) { 'Yellow' } else { 'Green' }
  Write-Host "Sonuc: $($script:FailCount) hata, $($script:WarnCount) uyari" -ForegroundColor $color
  return [int]($script:FailCount -gt 0)
}
