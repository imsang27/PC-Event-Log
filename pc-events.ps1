<#
  pclog — PC 이벤트 기록 보기
  Copyright (c) 2026 imsang27 — MIT License (https://github.com/imsang27/PC-Event-Log)
  자세한 사용법: pclog help

  구조
    1. 수집     : 프로세스(보안 로그 4688/4689), 시스템(켜짐/꺼짐/절전), 웹(크롬 방문 기록)
    2. 걸러내기 : 기본(목록 프로그램) / -All(잡음 제외 전부) / -Noise(전부)
    3. 보여주기 : 기본(시간순 목록) / -Tree(부모-자식 트리) / -Raw(원본 필드)
  축이 다른 옵션끼리는 자유롭게 섞을 수 있습니다. 형식(-Tree, -Raw)만 하나를 고릅니다.
#>
param(
    [Parameter(Position=0)][string]$Date,
    [switch]$All,
    [switch]$Noise,
    [switch]$Web,
    [switch]$Tree,
    [switch]$Raw,
    [switch]$Timing
)
# 주의: PowerShell 변수는 대소문자를 구분하지 않습니다.
#       $date, $all, $noise, $web, $tree, $raw 같은 이름은 위 옵션과 겹치므로 쓰지 않습니다.

# ════════════════════════════════════════════════════════════
#  설정
# ════════════════════════════════════════════════════════════

# 기본으로 보여 줄 프로그램: 실행 파일 경로에 맞는 정규식 = 표시 이름
$Programs = [ordered]@{
    'Wuthering Waves.*\\launcher_main\.exe$'    = '명조 런처'
    'Client-Win64-Shipping\.exe$'               = '명조'
    '\\Overwatch\.exe$'                         = '오버워치'
    '\\Battle\.net\.exe$'                       = '배틀넷'
    '\\Discord\.exe$'                           = '디스코드'
    '\\Obsidian\.exe$'                          = '옵시디언'
    '\\chrome\.exe$'                            = '크롬'
    'Tygem'                                     = '타이젬 바둑'
    'Minecraft'                                 = '마인크래프트'
}

# -All 에서 숨길 잡음 (실행 파일 이름). -Noise 를 쓰면 이것까지 보여 줍니다.
$NoiseExe = @(
    'conhost.exe','svchost.exe','dllhost.exe','WmiPrvSE.exe','SearchProtocolHost.exe','SearchFilterHost.exe',
    'backgroundTaskHost.exe','taskhostw.exe','RuntimeBroker.exe','consent.exe','smartscreen.exe','CompPkgSrv.exe',
    'sppsvc.exe','MoUsoCoreWorker.exe','SoftLandingTask.exe','OpenConsole.exe','rundll32.exe','more.com',
    'git.exe','git-remote-https.exe','git-credential-manager.exe','sh.exe','cmd.exe',
    'StoreDesktopExtension.exe','UserOOBEBroker.exe','FileCoAuth.exe','sdbinst.exe','auditpol.exe','wevtutil.exe'
)
$NoiseSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($x in $NoiseExe) { [void]$NoiseSet.Add($x) }

# 트리 출발점 이름
$FriendlyExe = @{
    'explorer.exe' = '탐색기 (작업 표시줄·바탕화면·시작 메뉴)'
    'svchost.exe'  = 'Windows 서비스'
    'services.exe' = 'Windows 서비스 관리자'
    'userinit.exe' = '로그인 시 자동 실행'
    'sihost.exe'   = 'Windows 셸'
}

# 시스템 이벤트
$SystemEventDefs = @(
    @{ P='Microsoft-Windows-Kernel-General';        Id=12; T='PC 켜짐' }
    @{ P='Microsoft-Windows-Kernel-General';        Id=13; T='PC 꺼짐' }
    @{ P='Microsoft-Windows-Kernel-Power';          Id=41; T='PC 비정상 종료 후 재시작' }
    @{ P='Microsoft-Windows-Kernel-Power';          Id=42; T='절전 모드 진입' }
    @{ P='Microsoft-Windows-Power-Troubleshooter';  Id=1;  T='절전 모드 복귀' }
)

# 크롬 방문 유형 중 기본으로 빼는 것: 3·4 = 페이지 안의 프레임, 8 = 새로고침·탭 복원
$WebHiddenTransitions = @(3, 4, 8)

# ════════════════════════════════════════════════════════════
#  공통 함수
# ════════════════════════════════════════════════════════════

function Show-Help {
    Write-Host 'pclog — PC 이벤트 기록 보기' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '사용법: pclog [날짜] [범위] [-Web] [형식]'
    Write-Host ''
    Write-Host '날짜' -ForegroundColor Cyan
    Write-Host '  (없음)              오늘'
    Write-Host '  2026-12-03          연-월-일'
    Write-Host '  20261203            연월일 8자리'
    Write-Host '  12-03 / 1203        월-일 (올해)'
    Write-Host '  3                   일만 (이번 달)'
    Write-Host '  -1                  어제 (-2 그저께, -7 일주일 전)'
    Write-Host ''
    Write-Host '범위 (하나 선택)' -ForegroundColor Cyan
    Write-Host '  (없음)              목록에 있는 프로그램만'
    Write-Host '  -All                모든 프로그램, 시스템 잡음(conhost, svchost, git 보조 등)은 제외'
    Write-Host '  -Noise              잡음과 하위 프로세스까지 전부, 웹은 새로고침·탭 복원까지'
    Write-Host ''
    Write-Host '수집 추가' -ForegroundColor Cyan
    Write-Host '  -Web                크롬 방문 기록도 함께 (Python 필요)'
    Write-Host ''
    Write-Host '형식 (하나 선택)' -ForegroundColor Cyan
    Write-Host '  (없음)              시간순 한 줄 목록'
    Write-Host '  -Tree               누가 무엇을 띄웠는지 트리, 실행 시간 포함'
    Write-Host '  -Raw                이벤트 원본 필드 그대로'
    Write-Host ''
    Write-Host '예시' -ForegroundColor Cyan
    Write-Host '  pclog -1 -Web               어제, 목록 프로그램 + 크롬 방문 기록'
    Write-Host '  pclog 1203 -All -Tree       12월 3일, 모든 프로그램 트리'
    Write-Host '  pclog -Raw                  오늘, 목록 프로그램의 원본 이벤트'
    Write-Host '  pclog help / ? / 도움말      이 도움말'
    Write-Host ''
    Write-Host '표시하는 프로그램' -ForegroundColor Cyan
    Write-Host ('  ' + (($Programs.Values | Select-Object -Unique) -join ', '))
    Write-Host ''
    Write-Host '참고' -ForegroundColor Cyan
    Write-Host "  스크립트 위치: $PSCommandPath"
    Write-Host '  프로그램 목록은 $Programs, 잡음 목록은 $NoiseExe 에서 수정합니다.'
    Write-Host '  프로그램 시작/종료는 감사 정책을 켠 이후부터 기록됩니다. (install.ps1 참고)'
    Write-Host '  결과 복사: pclog -Tree | Set-Clipboard   (clip 은 한글이 깨집니다)'
    Write-Host '  -Timing 을 붙이면 단계별로 걸린 시간을 보여 줍니다.'
}

# 날짜는 항상 "이 PC의 현지 시각"으로 표시해 둡니다. 표시가 없으면(Unspecified)
# ToFileTimeUtc 같은 함수가 UTC로 취급해서 크롬 기록 범위가 시차만큼 밀립니다.
function Resolve-Day([string]$t) {
    return [datetime]::SpecifyKind((Resolve-DayCore $t).Date, [DateTimeKind]::Local)
}

function Resolve-DayCore([string]$t) {
    $today = (Get-Date).Date
    if ([string]::IsNullOrWhiteSpace($t)) { return $today }
    $t = $t.Trim()
    if ($t -match '^[+-]\d{1,4}$') { return $today.AddDays([int]$t) }
    if ($t -match '^(\d{4})-?(\d{1,2})-?(\d{1,2})$' -and $t.Length -ge 8) { return [datetime]::new([int]$Matches[1],[int]$Matches[2],[int]$Matches[3]) }
    if ($t -match '^(\d{1,2})[-./](\d{1,2})$') { return [datetime]::new($today.Year,[int]$Matches[1],[int]$Matches[2]) }
    if ($t -match '^(\d{2})(\d{2})$')          { return [datetime]::new($today.Year,[int]$Matches[1],[int]$Matches[2]) }
    if ($t -match '^\d{1,2}$')                 { return [datetime]::new($today.Year,$today.Month,[int]$t) }
    return [datetime]::Parse($t)
}

function Fmt-Time($t) {
    if ($null -eq $t) { return '?' }
    if ($t.Date -eq $script:Day.Date) { '{0:HH:mm:ss}' -f $t } else { '{0:MM-dd HH:mm:ss}' -f $t }
}

function Fmt-Duration($ts) {
    if ($null -eq $ts) { return '?' }
    if ($ts.TotalHours -ge 1)   { return '{0}시간 {1}분' -f [int][math]::Floor($ts.TotalHours), $ts.Minutes }
    if ($ts.TotalMinutes -ge 1) { return '{0}분 {1}초' -f $ts.Minutes, $ts.Seconds }
    return '{0}초' -f $ts.Seconds
}

$LabelCache = @{}
function Get-ProgramLabel([string]$path) {
    if ($LabelCache.ContainsKey($path)) { return $LabelCache[$path] }
    $found = $null
    foreach ($k in $Programs.Keys) { if ($path -match $k) { $found = $Programs[$k]; break } }
    $LabelCache[$path] = $found
    return $found
}

# 이벤트 로그를 빠르게 읽기: Get-WinEvent 와 달리 이벤트마다 설명 문장을 만들지 않고,
# 시간 범위도 로그 쪽에서 걸러서 필요한 것만 읽습니다. 오래된 것부터 순서대로 돌려줍니다.
function Read-EventLog([string]$logName, [string]$condition, $start, $end, [switch]$Newest) {
    $xp = '*[System[' + $condition
    if ($start) { $xp += " and TimeCreated[@SystemTime>='" + $start.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ') + "'" }
    if ($start -and $end) { $xp += " and @SystemTime<'" + $end.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ') + "']" }
    elseif ($start) { $xp += ']' }
    $xp += ']]'
    $q = New-Object System.Diagnostics.Eventing.Reader.EventLogQuery($logName, [System.Diagnostics.Eventing.Reader.PathType]::LogName, $xp)
    if ($Newest) { $q.ReverseDirection = $true }
    $list = New-Object System.Collections.Generic.List[object]
    $reader = New-Object System.Diagnostics.Eventing.Reader.EventLogReader($q)
    try {
        while ($null -ne ($ev = $reader.ReadEvent())) { $list.Add($ev); if ($Newest) { break } }
    } finally { $reader.Dispose() }
    return ,$list
}

$Watch = [Diagnostics.Stopwatch]::StartNew()
function Mark([string]$what) { if ($Timing) { Write-Host ('  [{0,6:N2}초] {1}' -f $Watch.Elapsed.TotalSeconds, $what) -ForegroundColor DarkGray } }

function Name-Of([string]$exe) {
    if (-not $exe) { return 'Windows 커널 (부팅 과정)' }
    if ($FriendlyExe.ContainsKey($exe.ToLower())) { return $FriendlyExe[$exe.ToLower()] }
    return [IO.Path]::GetFileNameWithoutExtension($exe)
}

function Get-EventFields($ev) {
    $x = [xml]$ev.ToXml()
    $o = [ordered]@{}
    foreach ($d in @($x.Event.EventData.Data)) { if ($d -and $d.Name) { $o[$d.Name] = $d.'#text' } }
    return $o
}

# ════════════════════════════════════════════════════════════
#  1. 수집
# ════════════════════════════════════════════════════════════

# 프로세스: 시작(4688)과 종료(4689)를 짝지어 "실행 한 번" 단위로 만듭니다.
# PID 는 재사용되므로 "PID|파일이름" 키 아래에 인스턴스 목록으로 보관합니다.
# 이벤트에서 필요한 값만 꺼내는 선택기 (전체 속성을 펼치는 $e.Properties 보다 빠름)
$Sel4688 = New-Object System.Diagnostics.Eventing.Reader.EventLogPropertySelector(,[string[]]@(
    "Event/EventData/Data[@Name='NewProcessId']", "Event/EventData/Data[@Name='NewProcessName']",
    "Event/EventData/Data[@Name='ProcessId']",    "Event/EventData/Data[@Name='ParentProcessName']"))
$Sel4689 = New-Object System.Diagnostics.Eventing.Reader.EventLogPropertySelector(,[string[]]@(
    "Event/EventData/Data[@Name='ProcessId']",    "Event/EventData/Data[@Name='ProcessName']"))

function Get-ProcessData($rangeFrom, $rangeTo) {
    # 기본 범위에서 목록·원본 형식일 때는 목록에 있는 프로그램만 묶으면 되므로 나머지는 건너뜀
    $narrow = -not ($All -or $Noise -or $Tree)
    $byKey = @{}; $list = New-Object System.Collections.Generic.List[object]
    $orphans = New-Object System.Collections.Generic.List[object]   # 시작 기록 없이 종료만 있는 것
    $n = 0
    try {
        $evs = Read-EventLog 'Security' '(EventID=4688 or EventID=4689)' $rangeFrom.AddDays(-2) $rangeTo
    } catch {
        $evs = @()
        Write-Host "보안 로그를 읽지 못했습니다: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    Mark "보안 로그 $($evs.Count)건 읽음"
    foreach ($e in $evs) {
        if ($e.Id -eq 4688) {
            $v      = $e.GetPropertyValues($Sel4688)
            $path   = [string]$v[1]
            if ($LabelCache.ContainsKey($path)) { $label = $LabelCache[$path] } else { $label = Get-ProgramLabel $path }
            if ($narrow -and -not $label) { continue }
            $exe    = [IO.Path]::GetFileName($path)
            $procId = [uint64]$v[0]
            $ppath  = [string]$v[3]
            $pexe   = [IO.Path]::GetFileName($ppath)
            $key    = "$procId|$exe"
            $n++
            $p = [pscustomobject]@{
                Id = "$key#$n"; Key = $key; ProcId = $procId; Exe = $exe; Path = $path; Label = $label
                Start = $e.TimeCreated; End = $null; StartEvent = $e; EndEvent = $null
                ParentKey = "$([uint64]$v[2])|$pexe"; ParentExe = $pexe
                IsChild = [bool]($ppath -and ($pexe -ieq $exe)); Lost = $false; Orphan = $false; Handoff = $false
            }
            if (-not $byKey.ContainsKey($key)) { $byKey[$key] = New-Object System.Collections.Generic.List[object] }
            $byKey[$key].Add($p); $list.Add($p)
        } else {
            $v      = $e.GetPropertyValues($Sel4689)
            $path   = [string]$v[1]
            if ($narrow) {
                if ($LabelCache.ContainsKey($path)) { $label = $LabelCache[$path] } else { $label = Get-ProgramLabel $path }
                if (-not $label) { continue }
            }
            $exe    = [IO.Path]::GetFileName($path)
            $key    = "$([uint64]$v[0])|$exe"
            $open = $null
            if ($byKey.ContainsKey($key)) {
                $cands = $byKey[$key]
                for ($i = $cands.Count - 1; $i -ge 0; $i--) { if (-not $cands[$i].End -and $cands[$i].Start -le $e.TimeCreated) { $open = $cands[$i]; break } }
            }
            if ($open) { $open.End = $e.TimeCreated; $open.EndEvent = $e }
            elseif ($e.TimeCreated -ge $rangeFrom) {
                $orphans.Add([pscustomobject]@{
                    Id = "orphan#$($orphans.Count)"; Key = $key; Exe = $exe; Path = $path; Label = (Get-ProgramLabel $path)
                    Start = $null; End = $e.TimeCreated; StartEvent = $null; EndEvent = $e
                    IsChild = $false; Lost = $false; Orphan = $true; Handoff = $false
                })
            }
        }
    }
    # 마지막 부팅 전에 시작했는데 종료 기록이 없으면 재부팅 때 꺼진 것
    $boot = $null
    try {
        $b = Read-EventLog 'System' "Provider[@Name='Microsoft-Windows-Kernel-General'] and EventID=12" $null $null -Newest
        if ($b.Count -gt 0) { $boot = $b[0].TimeCreated }
    } catch {}
    if ($boot) { foreach ($p in $list) { if (-not $p.End -and $p.Start -lt $boot) { $p.Lost = $true } } }
    # 하위 프로세스를 띄우는 프로그램 (크롬 등)
    $multi = @{}
    foreach ($p in $list) { if ($p.IsChild) { $multi[$p.Exe.ToLower()] = $true } }
    # 넘겨주고 바로 꺼지는 실행: 크롬이 이미 켜져 있을 때 새 창을 열면 새 chrome.exe 가 잠깐 떴다가
    # 기존 크롬에 일을 넘기고 꺼집니다. 같은 프로그램 본체가 이미 실행 중일 때 2초 안에 꺼진 것은 숨깁니다.
    # (목록에 있는 프로그램만 검사해서 git 처럼 수천 번 뜨는 프로그램 때문에 느려지지 않게 함)
    $mains = @{}
    foreach ($p in $list) {
        if ($p.Label -and -not $p.IsChild) {
            $k = $p.Exe.ToLower()
            if (-not $mains.ContainsKey($k)) { $mains[$k] = New-Object System.Collections.Generic.List[object] }
            $mains[$k].Add($p)
        }
    }
    foreach ($grp in $mains.Values) {
        foreach ($p in $grp) {
            if (-not $p.End -or ($p.End - $p.Start).TotalSeconds -gt 2) { continue }
            foreach ($o in $grp) {
                if ($o -ne $p -and $o.Start -lt $p.Start -and ($null -eq $o.End -or $o.End -ge $p.End)) { $p.Handoff = $true; break }
            }
        }
    }
    return @{ ByKey = $byKey; List = $list; Orphans = $orphans; Multi = $multi }
}

function Get-SystemData($rangeFrom, $rangeTo) {
    $out = New-Object System.Collections.Generic.List[object]
    $cond = '(' + (($SystemEventDefs | ForEach-Object { "(Provider[@Name='$($_.P)'] and EventID=$($_.Id))" }) -join ' or ') + ')'
    try { $evs = Read-EventLog 'System' $cond $rangeFrom $rangeTo } catch { $evs = @() }
    foreach ($ev in $evs) {
        $def = $SystemEventDefs | Where-Object { $_.P -eq $ev.ProviderName -and $_.Id -eq $ev.Id } | Select-Object -First 1
        if ($def) { $out.Add([pscustomobject]@{ Time = $ev.TimeCreated; Text = $def.T; Event = $ev }) }
    }
    return $out
}

function Copy-LockedFile([string]$src, [string]$dst) {
    try { Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop; return $true } catch {}
    # 크롬이 켜져 있어 잠긴 경우: 볼륨 섀도 복사본에서 읽고 바로 지움
    $shadow = $null
    try {
        $drive = [IO.Path]::GetPathRoot($src)
        $r = (Get-WmiObject -List Win32_ShadowCopy).Create($drive, 'ClientAccessible')
        if ($r.ReturnValue -ne 0) { return $false }
        $shadow = Get-WmiObject Win32_ShadowCopy | Where-Object { $_.ID -eq $r.ShadowID }
        [IO.File]::Copy($shadow.DeviceObject + '\' + $src.Substring($drive.Length), $dst, $true)
        return $true
    } catch { return $false }
    finally { if ($shadow) { $shadow.Delete() } }
}

function Get-WebData($rangeFrom, $rangeTo) {
    $out = New-Object System.Collections.Generic.List[object]
    $py = $null
    foreach ($c in 'py','python','python3') {
        $cmd = Get-Command $c -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $cmd) { continue }
        & $cmd.Source -c "import sqlite3" 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { $py = $cmd.Source; break }
    }
    if (-not $py) { Write-Host '-Web: Python을 찾지 못해 크롬 방문 기록을 건너뜁니다.' -ForegroundColor Yellow; return $out }
    $userData = Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data'
    $dbs = @(Get-ChildItem -Path $userData -Filter History -Recurse -Depth 1 -File -ErrorAction SilentlyContinue | Where-Object { $_.Directory.Name -match '^(Default|Profile \d+)$' })
    if ($dbs.Count -eq 0) { Write-Host '-Web: 크롬 방문 기록 파일을 찾지 못했습니다.' -ForegroundColor Yellow; return $out }

    $pyCode = @'
import sqlite3, sys
db, lo, hi = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
con = sqlite3.connect('file:' + db + '?mode=ro&immutable=1', uri=True)
q = """SELECT v.visit_time, v.transition, u.title, u.url FROM visits v JOIN urls u ON v.url = u.id
       WHERE v.visit_time >= ? AND v.visit_time < ? ORDER BY v.visit_time"""
for t, tr, title, url in con.execute(q, (lo, hi)):
    title = (title or '').replace('\t', ' ').replace('\n', ' ')
    sys.stdout.write(f"{t}\t{tr}\t{title}\t{url}\n")
'@
    $tmpDir = Join-Path $env:TEMP 'pclog'
    New-Item -ItemType Directory -Force $tmpDir | Out-Null
    $pyFile = Join-Path $tmpDir 'chrome_history.py'
    [IO.File]::WriteAllText($pyFile, $pyCode, (New-Object Text.UTF8Encoding $false))
    $lo = [int64]($rangeFrom.ToFileTimeUtc() / 10)
    $hi = [int64]($rangeTo.ToFileTimeUtc() / 10)
    $env:PYTHONIOENCODING = 'utf-8'
    $oldEnc = [Console]::OutputEncoding
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    try {
        foreach ($db in $dbs) {
            $copy = Join-Path $tmpDir ('History_' + ($db.Directory.Name -replace ' ','_'))
            if (-not (Copy-LockedFile $db.FullName $copy)) { Write-Host "-Web: $($db.Directory.Name) 프로필 기록을 읽지 못했습니다." -ForegroundColor Yellow; continue }
            $tag = if ($db.Directory.Name -eq 'Default') { '[크롬]' } else { "[크롬:$($db.Directory.Name)]" }
            & $py $pyFile $copy $lo $hi | ForEach-Object {
                $f = $_ -split "`t", 4
                if ($f.Count -lt 4) { return }
                $u = $null
                $ok = [uri]::TryCreate($f[3], 'Absolute', [ref]$u)
                $site  = if ($ok -and $u.IsFile) { '로컬 파일' } elseif ($ok -and $u.Host) { $u.Host -replace '^www\.','' } else { $f[3] }
                $title = if ($f[2]) { $f[2] } elseif ($ok -and $u.IsFile) { [IO.Path]::GetFileName($u.LocalPath) } else { '' }
                $out.Add([pscustomobject]@{
                    Time = [datetime]::FromFileTime([int64]$f[0] * 10); VisitTime = $f[0]; Transition = [int64]$f[1]
                    Title = $f[2]; Url = $f[3]; Profile = $db.Directory.Name
                    Text = if ($title) { "$tag $title - $site" } else { "$tag $site" }
                })
            }
            Remove-Item $copy -Force -ErrorAction SilentlyContinue
        }
    } finally { [Console]::OutputEncoding = $oldEnc }
    return $out
}

# ════════════════════════════════════════════════════════════
#  2. 걸러내기
# ════════════════════════════════════════════════════════════

function Test-NoiseExe([string]$exe) { return $NoiseSet.Contains($exe) }

function Test-Included($p) {
    if ($Noise) { return $true }
    if ($p.IsChild -or $p.Handoff) { return $false }
    if ($p.Label) { return $true }
    if ($All -and -not (Test-NoiseExe $p.Exe)) { return $true }
    return $false
}

function Get-DisplayName($p) { if ($p.Label) { $p.Label } else { [IO.Path]::GetFileNameWithoutExtension($p.Exe) } }

# 시작 기록 없는 종료: 크롬처럼 여러 개를 띄우는 프로그램은 3초 안에 한꺼번에 꺼진 묶음만 본체 종료로 봄
function Select-Orphans($orphans, $multi) {
    $keep = New-Object System.Collections.Generic.List[object]
    foreach ($g in (@($orphans | Where-Object { Test-Included $_ }) | Group-Object { $_.Exe.ToLower() })) {
        $items = @($g.Group | Sort-Object End)
        if ($Noise -or -not $multi.ContainsKey($g.Name)) { foreach ($it in $items) { $keep.Add($it) }; continue }
        $i = 0
        while ($i -lt $items.Count) {
            $j = $i
            while ($j + 1 -lt $items.Count -and ($items[$j + 1].End - $items[$j].End).TotalSeconds -le 3) { $j++ }
            if ($j -gt $i) { $keep.Add($items[$j]) }
            $i = $j + 1
        }
    }
    return $keep
}

function Select-Web($visits) {
    if ($Noise) { return $visits }
    $keep = New-Object System.Collections.Generic.List[object]
    $last = ''
    foreach ($v in $visits) {
        if (($v.Transition -band 255) -in $WebHiddenTransitions) { continue }
        if ($v.Text -eq $last) { continue }   # 리디렉션 등으로 같은 줄이 이어지면 하나만
        $last = $v.Text
        $keep.Add($v)
    }
    return $keep
}

# ════════════════════════════════════════════════════════════
#  3. 보여 주기
# ════════════════════════════════════════════════════════════

function Show-List($proc, $orphans, $sys, $visits) {
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($p in $proc.List) {
        if (-not (Test-Included $p)) { continue }
        $name = Get-DisplayName $p
        if ($p.Start -ge $from -and $p.Start -lt $to) { $rows.Add([pscustomobject]@{ Time = $p.Start; Text = "$name 시작" }) }
        if ($p.End -and $p.End -ge $from -and $p.End -lt $to) { $rows.Add([pscustomobject]@{ Time = $p.End; Text = "$name 종료" }) }
    }
    foreach ($o in $orphans) { $rows.Add([pscustomobject]@{ Time = $o.End; Text = "$(Get-DisplayName $o) 종료" }) }
    foreach ($s in $sys)     { $rows.Add([pscustomobject]@{ Time = $s.Time; Text = $s.Text }) }
    foreach ($v in $visits)  { $rows.Add([pscustomobject]@{ Time = $v.Time; Text = $v.Text }) }

    Write-Host ("{0:yyyy-MM-dd} ({0:ddd}) 기록" -f $script:Day) -ForegroundColor Cyan
    if ($rows.Count -eq 0) { Write-Host '기록된 이벤트가 없습니다.'; return }
    $seen = @{}
    $rows | Sort-Object Time | ForEach-Object {
        $line = '{0:HH:mm:ss}  {1}' -f $_.Time, $_.Text
        if ($Noise -or -not $seen.ContainsKey($line)) { $seen[$line] = $true; $line }
    }
}

function Show-Tree($proc, $orphans, $sys, $visits) {
    # 부모 찾기: 같은 번호를 쓴 인스턴스 중 자식보다 먼저 시작했고, 자식이 시작할 때 살아 있던 것
    $byKey = $proc.ByKey
    function Find-Parent($c) {
        if (-not $byKey.ContainsKey($c.ParentKey)) { return $null }
        $cands = $byKey[$c.ParentKey]
        for ($i = $cands.Count - 1; $i -ge 0; $i--) {
            $q = $cands[$i]
            if ($q.Start -le $c.Start -and ($null -eq $q.End -or $q.End -ge $c.Start.AddSeconds(-1))) { return $q }
        }
        return $null
    }
    $targets = @($proc.List | Where-Object {
        (Test-Included $_) -and $_.Start -lt $to -and
        ( ($_.End -and $_.End -ge $from) -or ((-not $_.End) -and (-not $_.Lost -or $_.Start -ge $from)) )
    })
    $nodes = @{}; $kids = @{}; $linked = @{}
    function Add-Kid([string]$parentId, [string]$childId) {
        if (-not $kids.ContainsKey($parentId)) { $kids[$parentId] = New-Object System.Collections.Generic.List[string] }
        if (-not $kids[$parentId].Contains($childId)) { $kids[$parentId].Add($childId) }
        $linked[$childId] = $true
    }
    foreach ($t in $targets) {
        $nodes[$t.Id] = $t
        $cur = $t
        while (-not $linked.ContainsKey($cur.Id)) {
            $par = Find-Parent $cur
            if ($par) {
                Add-Kid $par.Id $cur.Id
                if ($nodes.ContainsKey($par.Id)) { break }
                $nodes[$par.Id] = $par
                $cur = $par
            } else { Add-Kid "root|$($cur.ParentExe)" $cur.Id; break }
        }
    }
    $shown = @{}; foreach ($t in $targets) { $shown[$t.Id] = $true }

    function Show-Node([string]$k, [string]$prefix, [bool]$isLast) {
        $nd = $nodes[$k]
        $branch = if ($isLast) { '└─ ' } else { '├─ ' }
        if ($shown.ContainsKey($k)) {
            $endText = if ($nd.End) { '→ ' + (Fmt-Time $nd.End) + ' 종료' } elseif ($nd.Lost) { '→ 재부팅 때 종료 (시각 모름)' } else { '(실행 중)' }
            $dur = if ($nd.End) { $nd.End - $nd.Start } elseif ($nd.Lost) { $null } else { (Get-Date) - $nd.Start }
            Write-Host -NoNewline ($prefix + $branch)
            Write-Host -NoNewline (Get-DisplayName $nd) -ForegroundColor White
            Write-Host "  $(Fmt-Time $nd.Start) $endText  [$(Fmt-Duration $dur)]"
        } else {
            Write-Host ($prefix + $branch + (Name-Of $nd.Exe) + '  ' + (Fmt-Time $nd.Start)) -ForegroundColor DarkGray
        }
        if ($kids.ContainsKey($k)) {
            $list = @($kids[$k] | Sort-Object { $nodes[$_].Start })
            $next = $prefix + $(if ($isLast) { '   ' } else { '│  ' })
            for ($i = 0; $i -lt $list.Count; $i++) { Show-Node $list[$i] $next ($i -eq $list.Count - 1) }
        }
    }
    function Show-Flat([string]$title, $items) {
        Write-Host $title -ForegroundColor Cyan
        for ($i = 0; $i -lt $items.Count; $i++) {
            $branch = if ($i -eq $items.Count - 1) { '└─ ' } else { '├─ ' }
            Write-Host ($branch + $items[$i])
        }
    }

    Write-Host ("{0:yyyy-MM-dd} ({0:ddd}) 프로그램 트리" -f $script:Day) -ForegroundColor Cyan
    $roots = @($kids.Keys | Where-Object { $_ -like 'root|*' } | Sort-Object)
    foreach ($r in $roots) {
        Write-Host (Name-Of ($r.Substring(5))) -ForegroundColor Cyan
        $list = @($kids[$r] | Sort-Object { $nodes[$_].Start })
        for ($i = 0; $i -lt $list.Count; $i++) { Show-Node $list[$i] '' ($i -eq $list.Count - 1) }
    }
    if ($orphans.Count -gt 0) {
        Show-Flat '(시작 기록 없음: 감사 정책을 켜기 전이나 이틀 넘게 켜져 있던 프로그램)' @($orphans | Sort-Object End | ForEach-Object { "$(Get-DisplayName $_)  ? → $(Fmt-Time $_.End) 종료" })
    }
    if ($sys.Count -gt 0)    { Show-Flat '시스템' @($sys | Sort-Object Time | ForEach-Object { "$(Fmt-Time $_.Time)  $($_.Text)" }) }
    if ($visits.Count -gt 0) { Show-Flat '웹 방문' @($visits | Sort-Object Time | ForEach-Object { "$(Fmt-Time $_.Time)  $($_.Text)" }) }
    if ($roots.Count -eq 0 -and $orphans.Count -eq 0 -and $sys.Count -eq 0 -and $visits.Count -eq 0) { Write-Host '기록된 이벤트가 없습니다.' }
}

function Show-Raw($proc, $orphans, $sys, $visits) {
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($p in $proc.List) {
        if (-not (Test-Included $p)) { continue }
        if ($p.Start -ge $from -and $p.Start -lt $to) { $items.Add([pscustomobject]@{ Time = $p.Start; Kind = 'event'; Event = $p.StartEvent }) }
        if ($p.EndEvent -and $p.End -ge $from -and $p.End -lt $to) { $items.Add([pscustomobject]@{ Time = $p.End; Kind = 'event'; Event = $p.EndEvent }) }
    }
    foreach ($o in $orphans) { $items.Add([pscustomobject]@{ Time = $o.End; Kind = 'event'; Event = $o.EndEvent }) }
    foreach ($s in $sys)     { $items.Add([pscustomobject]@{ Time = $s.Time; Kind = 'event'; Event = $s.Event }) }
    foreach ($v in $visits)  { $items.Add([pscustomobject]@{ Time = $v.Time; Kind = 'web'; Visit = $v }) }

    Write-Host ("{0:yyyy-MM-dd} ({0:ddd}) 원본 기록  {1}건" -f $script:Day, $items.Count) -ForegroundColor Cyan
    foreach ($it in ($items | Sort-Object Time)) {
        Write-Host ''
        if ($it.Kind -eq 'event') {
            $ev = $it.Event
            Write-Host ("── {0:yyyy-MM-dd HH:mm:ss.fff}  [{1}] {2}  ({3})" -f $ev.TimeCreated, $ev.Id, $ev.TaskDisplayName, $ev.LogName) -ForegroundColor Cyan
            Write-Host ("  {0,-24} {1}" -f 'ProviderName', $ev.ProviderName)
            Write-Host ("  {0,-24} {1}" -f 'RecordId', $ev.RecordId)
            $fields = Get-EventFields $ev
            foreach ($k in $fields.Keys) { Write-Host ("  {0,-24} {1}" -f $k, $fields[$k]) }
        } else {
            $v = $it.Visit
            Write-Host ("── {0:yyyy-MM-dd HH:mm:ss.fff}  [web] 크롬 방문  ({1})" -f $v.Time, $v.Profile) -ForegroundColor Cyan
            Write-Host ("  {0,-24} {1}" -f 'visit_time', $v.VisitTime)
            Write-Host ("  {0,-24} {1}  (core {2})" -f 'transition', $v.Transition, ($v.Transition -band 255))
            Write-Host ("  {0,-24} {1}" -f 'title', $v.Title)
            Write-Host ("  {0,-24} {1}" -f 'url', $v.Url)
        }
    }
}

# ════════════════════════════════════════════════════════════
#  실행
# ════════════════════════════════════════════════════════════

if ($Date -in @('help','h','?','도움말')) { Show-Help; return }
if ($Tree -and $Raw) { Write-Host '-Tree 와 -Raw 는 둘 다 "형식"이라 하나만 고를 수 있습니다.' -ForegroundColor Yellow; return }
if ($All -and $Noise) { Write-Host '참고: -Noise 가 -All 을 포함하므로 -Noise 로 봅니다.' -ForegroundColor DarkGray }

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Write-Host '관리자 권한 PowerShell에서 실행해 주세요.' -ForegroundColor Yellow; return }

try { $script:Day = Resolve-Day $Date } catch { Write-Host "날짜를 이해하지 못했습니다: $Date  (pclog help 참고)" -ForegroundColor Yellow; return }
$from = $script:Day.Date
$to   = $from.AddDays(1)

# 1. 수집
Mark '시작'
$procData = Get-ProcessData $from $to
Mark "프로세스 $($procData.List.Count)개로 묶음"
$sysData  = Get-SystemData $from $to
Mark '시스템 이벤트 읽음'
$webData  = if ($Web) { Get-WebData $from $to } else { @() }
if ($Web) { Mark '크롬 방문 기록 읽음' }

# 2. 걸러내기
$orphanSel = Select-Orphans $procData.Orphans $procData.Multi
$webSel    = if ($Web) { Select-Web $webData } else { @() }

# 3. 보여 주기
Mark '걸러냄'
if ($Tree)    { Show-Tree $procData $orphanSel $sysData $webSel }
elseif ($Raw) { Show-Raw  $procData $orphanSel $sysData $webSel }
else          { Show-List $procData $orphanSel $sysData $webSel }
Mark '출력 끝'
