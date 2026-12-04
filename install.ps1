<#
  pclog 설치 스크립트 (관리자 PowerShell에서 실행)

    powershell -ExecutionPolicy Bypass -File .\install.ps1
    powershell -ExecutionPolicy Bypass -File .\install.ps1 -NoShortcut

  하는 일
    1. 감사 정책 켜기: 프로세스 만들기(4688) / 프로세스 종료(4689)
    2. 보안 로그 최대 크기를 256MB로 늘리기
    3. pc-events.ps1 을 %USERPROFILE%\Scripts 로 복사
    4. 현재 사용자 실행 정책을 RemoteSigned 로 설정
    5. PowerShell 프로필에 pclog 명령 등록
    6. 바탕화면에 관리자 권한 바로가기 만들기 (-NoShortcut 으로 생략)
#>
param([switch]$NoShortcut)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host '관리자 권한 PowerShell에서 실행해 주세요.' -ForegroundColor Yellow; return }

$src = Join-Path $PSScriptRoot 'pc-events.ps1'
if (-not (Test-Path $src)) { Write-Host "pc-events.ps1 을 찾지 못했습니다: $src" -ForegroundColor Yellow; return }

# 1-2. 감사 정책 (GUID 를 써서 Windows 언어와 상관없이 동작)
auditpol /set /subcategory:"{0CCE922B-69AE-11D9-BED3-505054503030}" /success:enable | Out-Null
auditpol /set /subcategory:"{0CCE922C-69AE-11D9-BED3-505054503030}" /success:enable | Out-Null
wevtutil sl Security /ms:268435456
Write-Host '[1/5] 감사 정책(프로세스 만들기/종료)을 켜고 보안 로그 크기를 256MB로 늘렸습니다.' -ForegroundColor Green

# 3. 스크립트 복사
$dir = Join-Path $env:USERPROFILE 'Scripts'
New-Item -ItemType Directory -Force $dir | Out-Null
$dst = Join-Path $dir 'pc-events.ps1'
Copy-Item $src $dst -Force
Unblock-File $dst
Write-Host "[2/5] 스크립트를 복사했습니다: $dst" -ForegroundColor Green

# 4. 실행 정책
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
Write-Host '[3/5] 실행 정책을 RemoteSigned (현재 사용자)로 설정했습니다.' -ForegroundColor Green

# 5. pclog 명령 등록 (이미 있으면 새 내용으로 바꿈)
$PclogFunction = @'
function pclog {
    $script = "$env:USERPROFILE\Scripts\pc-events.ps1"
    # -1 같은 음수 날짜는 powershell -File 에서 옵션 이름으로 읽히므로 -Date:-1 형태로 바꿔 넘깁니다.
    $fwd = New-Object System.Collections.Generic.List[string]
    foreach ($a in $args) {
        $s = "$a"
        if ($s -match '^[+-]\d+$') {
            if ($fwd.Count -gt 0 -and $fwd[$fwd.Count - 1] -ieq '-Date') { $fwd[$fwd.Count - 1] = "-Date:$s" } else { $fwd.Add("-Date:$s") }
        } else { $fwd.Add($s) }
    }
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) { & powershell -NoProfile -ExecutionPolicy Bypass -File $script @fwd }
    else { Start-Process powershell -Verb RunAs -ArgumentList (@('-NoExit','-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$script`"") + $fwd) }
}
'@
if (-not (Test-Path $PROFILE)) { New-Item -ItemType File -Path $PROFILE -Force | Out-Null }
$prof = Get-Content $PROFILE -Raw
if ($null -eq $prof) { $prof = '' }
if ($prof -match '(?ms)^function pclog \{.*?^\}') {
    $prof = [regex]::Replace($prof, '(?ms)^function pclog \{.*?^\}', { param($m) $PclogFunction })
    Set-Content $PROFILE $prof -Encoding UTF8
    Write-Host "[4/5] PowerShell 프로필의 pclog 명령을 새 버전으로 바꿨습니다: $PROFILE" -ForegroundColor Green
} else {
    Add-Content $PROFILE ("`r`n" + $PclogFunction) -Encoding UTF8
    Write-Host "[4/5] PowerShell 프로필에 pclog 명령을 등록했습니다: $PROFILE" -ForegroundColor Green
}

# 6. 바로가기
if ($NoShortcut) {
    Write-Host '[5/5] 바로가기 만들기를 건너뜁니다.' -ForegroundColor DarkGray
} else {
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'PC 이벤트 기록.lnk'
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
    $sc.Arguments  = "-NoExit -NoProfile -ExecutionPolicy Bypass -File `"$dst`""
    $sc.IconLocation = "$env:WINDIR\System32\eventvwr.exe,0"
    $sc.Save()
    $b = [IO.File]::ReadAllBytes($lnk); $b[0x15] = $b[0x15] -bor 0x20; [IO.File]::WriteAllBytes($lnk, $b)   # 관리자 권한으로 실행
    Write-Host "[5/5] 바탕화면 바로가기를 만들었습니다: $lnk" -ForegroundColor Green
}

Write-Host ''
Write-Host '설치 완료. PowerShell을 새로 열고 pclog help 를 입력해 보세요.' -ForegroundColor Cyan
Write-Host '프로그램 시작/종료 기록은 지금부터 쌓이기 시작합니다.' -ForegroundColor Cyan
