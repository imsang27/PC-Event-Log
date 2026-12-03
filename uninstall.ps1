<#
  pclog 제거 스크립트 (관리자 PowerShell에서 실행)

    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1 -KeepAudit   # 감사 정책은 켜 둔 채로

  하는 일
    1. PowerShell 프로필에서 pclog 명령 제거
    2. 바탕화면 바로가기 삭제
    3. %USERPROFILE%\Scripts\pc-events.ps1 삭제
    4. 감사 정책(프로세스 만들기/종료) 끄기 (-KeepAudit 으로 생략)
  이미 쌓인 보안 로그와 실행 정책은 그대로 둡니다.
#>
param([switch]$KeepAudit)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host '관리자 권한 PowerShell에서 실행해 주세요.' -ForegroundColor Yellow; return }

# 1. 프로필에서 pclog 함수 블록 제거
if (Test-Path $PROFILE) {
    $text = Get-Content $PROFILE -Raw
    $new = [regex]::Replace($text, '(?ms)\r?\n?function pclog \{.*?\r?\n\}\r?\n?', "`r`n")
    if ($new -ne $text) { Set-Content $PROFILE $new.TrimEnd() -Encoding UTF8; Write-Host '[1/4] 프로필에서 pclog 명령을 제거했습니다.' -ForegroundColor Green }
    else { Write-Host '[1/4] 프로필에 pclog 명령이 없습니다.' -ForegroundColor DarkGray }
}

# 2. 바로가기
$lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'PC 이벤트 기록.lnk'
if (Test-Path $lnk) { Remove-Item $lnk; Write-Host '[2/4] 바탕화면 바로가기를 삭제했습니다.' -ForegroundColor Green }
else { Write-Host '[2/4] 바탕화면 바로가기가 없습니다.' -ForegroundColor DarkGray }

# 3. 스크립트
$dst = Join-Path $env:USERPROFILE 'Scripts\pc-events.ps1'
if (Test-Path $dst) { Remove-Item $dst; Write-Host "[3/4] 스크립트를 삭제했습니다: $dst" -ForegroundColor Green }
else { Write-Host '[3/4] 설치된 스크립트가 없습니다.' -ForegroundColor DarkGray }

# 4. 감사 정책
if ($KeepAudit) {
    Write-Host '[4/4] 감사 정책은 켜 둔 채로 둡니다.' -ForegroundColor DarkGray
} else {
    auditpol /set /subcategory:"{0CCE922B-69AE-11D9-BED3-505054503030}" /success:disable /failure:disable | Out-Null
    auditpol /set /subcategory:"{0CCE922C-69AE-11D9-BED3-505054503030}" /success:disable /failure:disable | Out-Null
    Write-Host '[4/4] 감사 정책(프로세스 만들기/종료)을 껐습니다.' -ForegroundColor Green
}
Write-Host ''
Write-Host '제거 완료. 보안 로그 크기를 원래대로 돌리려면: wevtutil sl Security /ms:20971520' -ForegroundColor Cyan
