# PC 상태 수집기 — 최대 개선점 프로젝트 (2026-12-17)
# 프로그램이 말없이 꺼지지 않게, 먼저 PC(하드웨어)의 상태를 정확히 안다. 어느 특정 프로그램용이 아니다.
# 읽기만 합니다. 이 도구가 만든 결과 파일 말고는 아무것도 고치거나 지우지 않습니다.
# 관리자 권한 없이 돌고, 관리자·시스템 권한이면 디스크 신뢰도·부팅 시간까지 모읍니다.
# 결과: PC상태_<날짜시각>.zip (요약.txt, summary.json, 세부 csv)
# 개인 정보는 기본으로 가립니다: PC 이름은 익명 번호로, 사용자 이름·사용자 폴더 경로는 <사용자>로, 볼륨 이름은 빼고,
# 메모리 덤프·꺼짐 보고서 원본·프로그램 기록 파일은 복사하지 않습니다(필요한 칸만 뽑음). 쓰는 사람이 보안을 몰라도 안전하게.
# 네트워크는 쓰지 않습니다. 결과를 어디로도 보내지 않고 이 PC에만 둡니다(앞으로도 앱 업데이트 말고는 네트워크를 쓰지 않음).
# 같은 폴더의 설정.json(선택): stateDir(최신 상태 폴더), watch(더 지켜볼 프로그램),
#   showPersonal(true면 가리지 않음 — 관리자 전용. 설치본의 설정.json은 관리자 권한으로만 고칠 수 있음). 설정.예시.json 참고.
param(
    [int]$Days = 90,
    [string]$OutDir = [Environment]::GetFolderPath('Desktop'),
    # Manual = 사람이 두 번 눌러 실행 / Boot = 켤 때(예약 작업, 시스템 권한, 전체 점검 + 지난 사용 시간 메모리 평균)
    # Shutdown = 끌 때(종료·다시 시작·절전 시작) / Wake = 절전에서 깰 때 — 둘 다 메모리만 몇 초 안에 남김
    # BeforeSuspend = 절전전환.ps1이 절전 명령 직전에 호출함(이벤트 지연 판정을 건너뜀)
    # Quick = 사람이 원할 때 하는 가벼운 점검(예약하지 않음: 정해진 간격으로 돌리면 PC가 무거워짐 — 마스터 2026-12-17)
    [ValidateSet('Manual', 'Boot', 'Quick', 'Shutdown', 'Wake')][string]$Mode = 'Manual',
    [switch]$BeforeSuspend,
    # 최신 상태를 두는 곳. 에이전트가 작업 전에 읽음(업무지침 4장 '시작 전 점검'). 비우면 자동.
    [string]$StateDir = ''
)
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$started = Get-Date
$stamp = $started.ToString('yyyyMMdd_HHmm')
$pc = $env:COMPUTERNAME
$cfgPath = Join-Path $PSScriptRoot '설정.json'
$cfg = $null
if (Test-Path $cfgPath) { try { $cfg = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Write-Host "설정.json을 읽지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red } }
if ($cfg -and $cfg.stateDir -and -not $StateDir) { $StateDir = $cfg.stateDir }
$watch = @(if ($cfg -and $cfg.watch) { $cfg.watch })
if (-not $StateDir) { $StateDir = Join-Path $env:ProgramData 'PCState' }
New-Item -ItemType Directory -Force $StateDir | Out-Null
if ($Mode -ne 'Manual') {
    if (-not $PSBoundParameters.ContainsKey('OutDir')) { $OutDir = Join-Path $StateDir '기록' }
    if ($Mode -eq 'Quick') { if (-not $PSBoundParameters.ContainsKey('Days')) { $Days = 1 } }
}
New-Item -ItemType Directory -Force $OutDir | Out-Null
# 시스템 권한(부팅 때)으로 돌면 사용자 폴더가 systemprofile 이 되므로, PC의 모든 사용자 폴더를 본다
$userHomes = if ($env:USERPROFILE -like '*systemprofile*') { @(Get-ChildItem 'C:\Users' -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'AppData') } | ForEach-Object FullName) } else { @($env:USERPROFILE) }

# 개인 정보 가리기 (기본 켜짐)
$showPersonal = [bool]($cfg -and $cfg.showPersonal -eq $true)
$hideWords = @(@($env:USERNAME, $env:COMPUTERNAME, $env:USERDOMAIN) + @(Get-ChildItem 'C:\Users' -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object Name) |
    Where-Object { $_ -and $_.Length -ge 3 -and $_ -notmatch '^(Public|Default|Default User|All Users|SYSTEM|WORKGROUP|defaultuser\d*)$' } | Sort-Object Length -Descending -Unique)
function Hide([string]$s) {
    if ($showPersonal -or -not $s) { return $s }
    $s = $s -replace '(?i)([A-Z]:(\\{1,2})Users\2)[^\\/"<>|\s]+', '$1<사용자>'
    foreach ($w in $hideWords) { $s = $s -replace [regex]::Escape($w), '<가림>' }
    $s -replace '\b([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b', '<MAC>'
}
if ($showPersonal) { $pcId = $pc } else {
    # 여러 PC를 비교할 수 있게 PC마다 한 번 만든 익명 번호(이름과 관계없는 임의의 값)
    $idFile = Join-Path $StateDir 'pc_id.txt'
    $pcId = if (Test-Path $idFile) { (Get-Content $idFile -Raw).Trim() } else { '' }
    if (-not $pcId) { $pcId = 'PC-' + ([guid]::NewGuid().ToString('N').Substring(0, 6)).ToUpper(); Set-Content -Path $idFile -Value $pcId -Encoding ASCII }
}
# 메모리 기록: 켤 때·끌 때·깰 때마다 한 줄. 값은 비트(가장 작은 단위 — 마스터 2026-12-17).
# '다른 프로그램'이 얼마나 쓰는지 알아야 실제 여유가 나오므로 프로그램별 개인 메모리도 남긴다.
$memLog = Join-Path $StateDir '메모리기록.csv'
function Show-Bits($b) {
    if ($b -eq $null) { return '알 수 없음' }
    $mb = [double]$b / 8388608
    $u = if ([math]::Abs($mb) -ge 1024) { '{0:N2}GB' -f ($mb / 1024) } else { '{0:N0}MB' -f $mb }
    '{0:N0}비트 ({1})' -f [int64]$b, $u
}
# 메모리 전체 값을 Windows 함수(psapi GetPerformanceInfo)에서 바로 읽는다.
# WMI의 Win32_PerfFormattedData_PerfOS_Memory는 오랜만에 부르면 성능 정보를 준비하는 데만 7초쯤 걸려,
# 절전 직전 6초 제한에 걸렸다(2026-12-30 WMI-Activity 기록으로 확인). C# 컴파일(Add-Type)도 하지 않는다.
function Get-MemTotals {
    $name = New-Object Reflection.AssemblyName 'PCStateNative'
    $module = [AppDomain]::CurrentDomain.DefineDynamicAssembly($name, [Reflection.Emit.AssemblyBuilderAccess]::Run).DefineDynamicModule('PCStateNative')
    $type = $module.DefineType('PCStateNative.Mem', 'Public,Class')
    $method = $type.DefinePInvokeMethod('GetPerformanceInfo', 'psapi.dll', 'Public,Static,PinvokeImpl', 'Standard',
        [bool], [Type[]]@([IntPtr], [uint32]), 'Winapi', 'Auto')
    $method.SetImplementationFlags('PreserveSig')
    $api = $type.CreateType()
    # PERFORMANCE_INFORMATION: 크기(DWORD, 포인터 크기로 맞춤) + SIZE_T 10개 + DWORD 3개
    $word = [IntPtr]::Size
    $size = if ($word -eq 8) { 104 } else { 56 }
    $buffer = [Runtime.InteropServices.Marshal]::AllocHGlobal($size)
    try {
        if (-not $api::GetPerformanceInfo($buffer, [uint32]$size)) { throw 'GetPerformanceInfo 실패' }
        $read = { param($i) [Runtime.InteropServices.Marshal]::ReadIntPtr($buffer, $word * $i).ToInt64() }
        $page = & $read 10
        if ($page -le 0) { throw 'GetPerformanceInfo가 쪽 크기를 주지 않음' }
        [pscustomobject]@{ TotalBytes = (& $read 4) * $page; AvailableBytes = (& $read 5) * $page; CommittedBytes = (& $read 1) * $page; CommitLimit = (& $read 2) * $page }
    } finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($buffer) }
}
# 깨어날 때 '끌 때' 작업과 '깰 때' 작업이 동시에 끝나며 같은 파일을 쓰다 한쪽 기록이 사라졌다(2026-12-31).
# 잠금 파일로 한 번에 하나씩 쓴다. 두 번 기다려도 절전 직전 제한(6초) 안에 끝나게 각각 1.5초까지만 다시 시도한다. 이름 있는 뮤텍스는 시스템 권한이 만들면 일반 사용자가 열지 못해 쓰지 않는다.
function Invoke-WithRetry([scriptblock]$body, [int]$TimeoutMs = 1500) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try { return (& $body) } catch {
            $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
            if ($e -isnot [IO.IOException] -or $clock.ElapsedMilliseconds -ge $TimeoutMs) { throw }
            Start-Sleep -Milliseconds 50
        }
    }
}
function Save-MemSnap([string]$kind, [switch]$WithoutValues) {
    $pm = $null; $byName = @()
    if (-not $WithoutValues) {
        $queryErrors = if ($Mode -in 'Shutdown', 'Wake') { 'Stop' } else { 'SilentlyContinue' }
        try { $pm = Get-MemTotals } catch {
            # 값을 지어내지 않는다: 끌 때·깰 때는 실패로 남기고, 다른 때는 전처럼 이어 간다
            if ($Mode -in 'Shutdown', 'Wake') { throw "Windows 메모리 값을 읽지 못했습니다: $($_.Exception.Message)" }
            Write-MemRecordFailure "$kind 메모리 값을 읽지 못해 빈칸으로 남김: $($_.Exception.Message)"
            $WithoutValues = $true
        }
        $procs = @(Get-Process -ErrorAction $queryErrors | Where-Object { $_.Id -ne 0 -and $_.Id -ne $PID })
        $byName = @($procs | Group-Object ProcessName | ForEach-Object { [pscustomobject]@{ n = $_.Name; b = [int64](($_.Group | Measure-Object PrivateMemorySize64 -Sum).Sum) * 8 } } | Sort-Object b -Descending)
    }
    # 절전 시작 직후 중단됐다가 깨어나 이어 실행될 수 있으므로, 값 기록 직전에 다시 확인한다.
    if ($Mode -eq 'Shutdown' -and $kind -eq '끌 때' -and -not $BeforeSuspend) {
        if ((Test-ShutdownTaskRanAfterResume) -eq $true) {
            $kind = '끄기 전 값 없음(깨어난 뒤 실행)'
            $WithoutValues = $true
        }
    }
    # 사용 시간(세션) = 켜거나 절전에서 깬 때부터 끌 때(종료·다시 시작·절전)까지.
    # 켤 때·깰 때는 새 세션을 시작하고, 끌 때·직접 실행은 지금 세션에 붙는다.
    $lock = Invoke-WithRetry { [IO.File]::Open("$memLog.lock", 'OpenOrCreate', 'ReadWrite', 'None') }
    try {
    $now = (Get-Date).ToString('s')
    $last = if (Test-Path $memLog) { @(Import-Csv $memLog -Encoding UTF8) | Select-Object -Last 1 } else { $null }
    $session = if ($kind -in '켤 때', '깰 때' -or -not $last) { $now } else { $last.Session }
    $row = [pscustomobject]@{
        Time = $now; Kind = $kind; Session = $session
        TotalBits = if ($WithoutValues) { '' } else { [int64]$pm.TotalBytes * 8 }
        AvailableBits = if ($WithoutValues) { '' } else { [int64]$pm.AvailableBytes * 8 }
        CommittedBits = if ($WithoutValues) { '' } else { [int64]$pm.CommittedBytes * 8 }
        CommitLimitBits = if ($WithoutValues) { '' } else { [int64]$pm.CommitLimit * 8 }
        ProgramsBits = if ($WithoutValues) { '' } else { [int64](($byName | Measure-Object b -Sum).Sum) }
        Top10 = if ($WithoutValues) { '' } else { (($byName | Select-Object -First 10 | ForEach-Object { "$($_.n)=$($_.b)" }) -join ';') }
    }
    $text = @($row | ConvertTo-Csv -NoTypeInformation | Select-Object -Skip $(if (Test-Path $memLog) { 1 } else { 0 }) | ForEach-Object { Hide $_ })
    Invoke-WithRetry { $text | Out-File -Append -Encoding utf8 -ErrorAction Stop $memLog }
    # 너무 길어지지 않게 최근 3000줄만
    $all = @(Get-Content $memLog -Encoding UTF8); if ($all.Count -gt 3001) { @($all[0]) + @($all | Select-Object -Last 3000) | Out-File -Encoding utf8 $memLog }
    } finally { $lock.Dispose() }
}

function Test-RecentShutdownSnapshot {
    if (-not (Test-Path $memLog)) { return $false }
    try {
        $last = @(Import-Csv $memLog -Encoding UTF8 | Select-Object -Last 1)
        if (-not $last -or $last[0].Kind -ne '끌 때') { return $false }
        $time = [datetime]::Parse($last[0].Time)
        $age = (Get-Date) - $time
        return ($age.TotalSeconds -ge 0 -and $age.TotalSeconds -le 90)
    } catch { return $false }
}

function Test-ShutdownTaskRanAfterResume {
    try {
        $now = Get-Date
        $off = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1074, 42 } -MaxEvents 20 -ErrorAction Stop |
            Where-Object { ($_.ProviderName -eq 'User32' -and $_.Id -eq 1074) -or ($_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' -and $_.Id -eq 42) } |
            Sort-Object TimeCreated -Descending | Select-Object -First 1)
        if (-not $off) { return $null }
        $trigger = $off[0]
        $age = $now - $trigger.TimeCreated
        if ($age.TotalMinutes -gt 2) { return $true }
        $resume = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Power-Troubleshooter'; Id = 1 } -MaxEvents 10 -ErrorAction Stop |
            Where-Object { $_.TimeCreated -gt $trigger.TimeCreated } |
            Select-Object -First 1)
        if ($resume) { return $true }
        if ($trigger.ProviderName -eq 'User32') {
            $boot = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-General'; Id = 12 } -MaxEvents 10 -ErrorAction Stop |
                Where-Object { $_.TimeCreated -gt $trigger.TimeCreated } |
                Select-Object -First 1)
            if ($boot) { return $true }
        }
    } catch { throw "시스템 종료·절전 이벤트를 읽지 못했습니다: $($_.Exception.Message)" }
    return $false
}

function Write-MemRecordFailure([string]$message) {
    $path = Join-Path $StateDir '메모리기록오류.txt'
    $line = Hide "$(Get-Date -Format s) 메모리 기록 실패: $message"
    try { Add-Content -LiteralPath $path -Value $line -Encoding UTF8 -ErrorAction Stop }
    catch { Write-Error "메모리 기록 실패 로그도 저장하지 못했습니다: $($_.Exception.Message)" }
}
# 바로 전 사용 시간(지금 세션 바로 앞 세션)에 잰 값들의 평균을 쉬운 말 줄로 돌려준다
function Get-MemAverage {
    $rows = @(if (Test-Path $memLog) { Import-Csv $memLog -Encoding UTF8 })
    if (-not $rows) { return $null }
    $cur = $rows[-1].Session
    $prev = @($rows | Where-Object { $_.Session -lt $cur } | Group-Object Session | Sort-Object Name | Select-Object -Last 1)
    if (-not $prev) { return $null }
    $g = @($prev[0].Group)
    # '끄기 전 값 없음' 줄은 빈칸이라 0으로 섞이면 평균이 낮아진다 - 잰 줄만 쓴다
    $measured = @($g | Where-Object { $_.TotalBits })
    if (-not $measured) { return $null }
    $avg = { param($col) [int64](($measured | ForEach-Object { [double]$_.$col } | Measure-Object -Average).Average) }
    $kinds = ($g | Group-Object Kind | ForEach-Object { "$($_.Name) $($_.Count)번" }) -join ', '
    $m = [ordered]@{ session = $prev[0].Name; until = $g[-1].Time; samples = $measured.Count; kinds = $kinds; totalBits = & $avg 'TotalBits'; availableBits = & $avg 'AvailableBits'; committedBits = & $avg 'CommittedBits'; programsBits = & $avg 'ProgramsBits' }
    $text = @(
        "== 지난 사용 시간의 메모리 평균 ($($m.session.Replace('T',' ')) ~ $($m.until.Replace('T',' ')), $($measured.Count)번 잰 값: $kinds)"
        "  전체: $(Show-Bits $m.totalBits)"
        "  쓸 수 있던 메모리(OS 기준): $(Show-Bits $m.availableBits)"
        "  프로그램들이 쓰던 개인 메모리 합: $(Show-Bits $m.programsBits)"
        "  약속된 메모리(커밋): $(Show-Bits $m.committedBits)"
    )
    if (-not ($g | Where-Object { $_.Kind -eq '끌 때' })) { $text += "  (끌 때 값이 없습니다 — 지난번 끌 때 기록이 남지 않았습니다. 전원을 갑자기 끄면 이렇게 됩니다.)" }
    [pscustomobject]@{ data = $m; text = $text }
}
if ($Mode -in 'Shutdown', 'Wake') {
    # 끌 때는 시간이 몇 초뿐이라 메모리만 남기고 바로 끝낸다
    try {
        if ($Mode -eq 'Shutdown') {
            if (Test-RecentShutdownSnapshot) {
                # 절전전환.ps1이나 이벤트 작업이 이미 같은 전환의 끌 때 값을 남겼다.
            } elseif ($BeforeSuspend) {
                Save-MemSnap '끌 때'
            } else {
                $afterResume = Test-ShutdownTaskRanAfterResume
                if ($afterResume -eq $true) {
                    Save-MemSnap '끄기 전 값 없음(깨어난 뒤 실행)' -WithoutValues
                } elseif ($null -eq $afterResume) {
                    Save-MemSnap '끄기 전 값 없음(이벤트 확인 불가)' -WithoutValues
                    Write-MemRecordFailure 'Shutdown 모드에서 종료·절전 이벤트가 없어 끄기 전 값은 확인할 수 없습니다.'
                } else { Save-MemSnap '끌 때' }
            }
        } else { Save-MemSnap '깰 때' }
    } catch {
        Write-MemRecordFailure $_.Exception.Message
        exit 1
    }
    if ($Mode -eq 'Wake') {
        # 깰 때는 전체 점검 없이 지난 사용 시간 평균만 따로 적는다(가벼움)
        $a = Get-MemAverage
        if ($a) { (@("[깰 때] 갱신 $((Get-Date).ToString('yyyy-MM-dd HH:mm'))", '') + $a.text) | ForEach-Object { Hide $_ } | Out-File -Encoding utf8 (Join-Path $StateDir '메모리평균.txt') }
    }
    exit 0
}

$name = "PC상태_${pcId}_$stamp" + $(if ($Mode -eq 'Boot') { '_부팅' } else { '' })
$dir = Join-Path $env:TEMP $name
New-Item -ItemType Directory -Force $dir | Out-Null
$since = $started.AddDays(-$Days)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$lines = New-Object System.Collections.Generic.List[string]
$signals = New-Object System.Collections.Generic.List[string]
$Sum = [ordered]@{ pc = $pcId; collectedAt = $started.ToString('s'); days = $Days; admin = $isAdmin; personalHidden = (-not $showPersonal); version = '2026-12-18' }

function Say([string]$s) { $s = Hide $s; $lines.Add($s); Write-Host $s }
$flags = New-Object System.Collections.Generic.List[object]

# 켤 때: 지금 값을 남기고, 지난 사용 시간(바로 전 켬~끔 사이)에 잰 값들의 평균을 쉬운 말로 적는다
if ($Mode -in 'Boot', 'Manual') {
    Save-MemSnap $(if ($Mode -eq 'Boot') { '켤 때' } else { '직접 실행' })
    $a = Get-MemAverage
    if ($a) {
        $Sum['memorySession'] = $a.data
        foreach ($t in $a.text) { Say $t }
        Say ''
        $a.text | ForEach-Object { Hide $_ } | Out-File -Encoding utf8 (Join-Path $StateDir '메모리평균.txt')
    }
}
# 쉬운 말 신호: level 2 = 점검 필요, 1 = 주의, 0 = 참고. plain = 누구나 알아듣는 말, action = 사용자가 할 수 있는 일, detail = 전문가용
function Flag([int]$level, [string]$plain, [string]$action, [string]$detail) { $flags.Add([pscustomobject]@{ level = $level; plain = $plain; action = $action; detail = $detail }); $signals.Add($detail) }
# 파일로 쓰는 모든 내용은 Hide 를 거친다 (JSON 안의 C:\\Users\\이름 도 Hide 가 알아봄)
function Save-Json($obj, [string]$file) { Hide ($obj | ConvertTo-Json -Depth 6) | Out-File -Encoding utf8 (Join-Path $dir $file) }
function Save-Csv($rows, [string]$file) { if ($rows) { $rows | ConvertTo-Csv -NoTypeInformation | ForEach-Object { Hide $_ } | Out-File -Encoding utf8 (Join-Path $dir $file) } }
function Step([string]$title, [scriptblock]$body) {
    Write-Host ""
    Write-Host "== $title" -ForegroundColor Cyan
    $lines.Add(""); $lines.Add("== $title")
    try { & $body } catch { Say "  (이 항목은 모으지 못했습니다: $($_.Exception.Message))" }
}
function GB($bytes) { if ($bytes -eq $null) { return $null }; [math]::Round([double]$bytes / 1GB, 1) }
function Get-Events([string]$log, [hashtable]$filter) {
    $f = @{ LogName = $log; StartTime = $since } + $filter
    try { @(Get-WinEvent -FilterHashtable $f -ErrorAction Stop) } catch { @() }
}
function Event-Rows($events) {
    $events | ForEach-Object {
        $msg = ($_.Message -replace '\s+', ' ')
        if ($msg.Length -gt 600) { $msg = $msg.Substring(0, 600) }
        [pscustomobject]@{ Time = $_.TimeCreated.ToString('s'); Log = $_.LogName; Provider = $_.ProviderName; Id = $_.Id; Level = $_.LevelDisplayName; Message = $msg }
    }
}

Write-Host "PC 상태 확인 — 최근 ${Days}일. 읽기만 합니다. 1~3분 걸립니다." -ForegroundColor Green
Say "PC 번호: $pcId$(if ($showPersonal) { '' } else { ' (개인 정보는 가립니다)' }) / 모은 시각: $($started.ToString('yyyy-MM-dd HH:mm')) / 관리자 권한: $(if ($isAdmin) {'예'} else {'아니오(디스크 신뢰도 정보는 빠짐)'})"

Step '1. 사양' {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $cpu = @(Get-CimInstance Win32_Processor)
    $board = Get-CimInstance Win32_BaseBoard
    $bios = Get-CimInstance Win32_BIOS
    $ram = @(Get-CimInstance Win32_PhysicalMemory | Select-Object BankLabel, DeviceLocator, @{n='GB';e={GB $_.Capacity}}, Speed, ConfiguredClockSpeed, Manufacturer, PartNumber)
    $gpu = @(Get-CimInstance Win32_VideoController | Select-Object Name, DriverVersion, @{n='DriverDate';e={ if ($_.DriverDate) { ([datetime]$_.DriverDate).ToString('yyyy-MM-dd') } }}, CurrentHorizontalResolution, CurrentVerticalResolution, Status)
    $pf = @(Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize, CurrentUsage, PeakUsage)
    $totalGB = GB $cs.TotalPhysicalMemory
    $freeGB = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $uptime = (Get-Date) - $os.LastBootUpTime
    Say "  Windows: $($os.Caption) $($os.Version) (빌드 $($os.BuildNumber)), 켜진 지 $([int]$uptime.TotalHours)시간"
    Say "  CPU: $(($cpu | ForEach-Object { $_.Name.Trim() }) -join ', ') ($($cpu[0].NumberOfCores)코어/$($cpu[0].NumberOfLogicalProcessors)스레드)"
    Say "  메인보드: $($board.Manufacturer) $($board.Product) / BIOS $($bios.SMBIOSBIOSVersion) ($(if ($bios.ReleaseDate) { ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd') }))"
    Say "  램: 전체 ${totalGB}GB, 지금 사용 가능 ${freeGB}GB, 모듈 $($ram.Count)개"
    foreach ($m in $ram) { Say "    - $($m.DeviceLocator): $($m.GB)GB, 정격 $($m.Speed)MHz / 실제 $($m.ConfiguredClockSpeed)MHz, $($m.Manufacturer) $(($m.PartNumber -as [string]).Trim())" }
    $speeds = @($ram | ForEach-Object { $_.ConfiguredClockSpeed } | Sort-Object -Unique)
    $parts = @($ram | ForEach-Object { ($_.PartNumber -as [string]).Trim() } | Sort-Object -Unique)
    if ($ram.Count -gt 1 -and ($speeds.Count -gt 1 -or $parts.Count -gt 1)) { Flag 1 "서로 다른 램이 섞여 꽂혀 있습니다. 가끔 프로그램이 꺼지는 원인이 될 수 있습니다." "자주 꺼진다면 수리점에 이 결과를 보여 주고 램을 같은 제품으로 맞춰 달라고 하세요." "램 모듈의 제품·속도가 서로 다름" }
    foreach ($g in $gpu) { Say "  그래픽: $($g.Name), 드라이버 $($g.DriverVersion) ($($g.DriverDate)), 상태 $($g.Status)" }
    foreach ($p in $pf) { Say "  페이지 파일: $($p.Name) 할당 $($p.AllocatedBaseSize)MB, 지금 $($p.CurrentUsage)MB, 최고 $($p.PeakUsage)MB" }
    if (-not $pf) { Say "  페이지 파일: 없음"; Flag 1 "메모리가 모자랄 때 쓰는 예비 공간(페이지 파일)이 꺼져 있습니다. 큰 작업 중에 프로그램이 바로 꺼질 수 있습니다." "큰 작업 전에는 다른 프로그램을 닫아 주세요. 수리점에 페이지 파일을 켜 달라고 하세요." "페이지 파일 없음" }
    $mem = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
    Say "  커밋(약속된 메모리): $(GB $mem.CommittedBytes)GB / 한도 $(GB $mem.CommitLimit)GB"
    $Sum['os'] = [ordered]@{ caption = $os.Caption; version = $os.Version; build = $os.BuildNumber; uptimeHours = [int]$uptime.TotalHours }
    $Sum['cpu'] = ($cpu | ForEach-Object { $_.Name.Trim() }) -join ', '
    $Sum['board'] = "$($board.Manufacturer) $($board.Product)"; $Sum['bios'] = $bios.SMBIOSBIOSVersion
    $Sum['ram'] = [ordered]@{ totalGB = $totalGB; availableGB = $freeGB; modules = $ram; commitGB = (GB $mem.CommittedBytes); commitLimitGB = (GB $mem.CommitLimit) }
    $Sum['gpu'] = $gpu; $Sum['pagefile'] = $pf
}

Step '2. 디스크' {
    $pd = @(Get-PhysicalDisk | Select-Object DeviceId, FriendlyName, MediaType, BusType, @{n='GB';e={GB $_.Size}}, HealthStatus, OperationalStatus)
    foreach ($d in $pd) {
        Say "  $($d.FriendlyName) ($($d.MediaType), $($d.BusType), $($d.GB)GB): 건강 $($d.HealthStatus), 상태 $($d.OperationalStatus)"
        if ($d.HealthStatus -ne 'Healthy') { Flag 2 "저장장치 '$($d.FriendlyName)'의 건강 상태가 좋지 않습니다." "중요한 파일을 지금 다른 곳에 복사해 두고, 수리점에 이 결과를 보여 주세요." "디스크 '$($d.FriendlyName)' HealthStatus=$($d.HealthStatus)" }
    }
    $dd = @(Get-CimInstance Win32_DiskDrive | Select-Object Model, Status)
    foreach ($d in $dd) { if ($d.Status -and $d.Status -ne 'OK') { Flag 2 "저장장치 '$($d.Model)'가 스스로 고장 경고를 내고 있습니다." "중요한 파일을 지금 다른 곳에 복사해 두고, 저장장치 교체를 알아보세요." "디스크 '$($d.Model)' SMART Status=$($d.Status)"; Say "  SMART 경고: $($d.Model) = $($d.Status)" } }
    # 볼륨 이름(사용자가 붙인 이름)은 개인 정보일 수 있어 가릴 때는 뺀다
    $vol = @(Get-Volume | Where-Object DriveLetter | Select-Object DriveLetter, @{n='Label';e={ if ($showPersonal) { $_.FileSystemLabel } else { '' } }}, FileSystem, @{n='GB';e={GB $_.Size}}, @{n='FreeGB';e={GB $_.SizeRemaining}})
    foreach ($v in $vol) {
        $pct = if ($v.GB) { [math]::Round(100 * $v.FreeGB / $v.GB) } else { 0 }
        Say "  $($v.DriveLetter): $($v.Label) 여유 $($v.FreeGB)GB / $($v.GB)GB ($pct%)"
        if ($v.GB -gt 20 -and $pct -lt 10) { Flag 1 "$($v.DriveLetter) 드라이브 빈 공간이 $pct%뿐입니다. 공간이 모자라면 저장·내보내기 중에 실패할 수 있습니다." "필요 없는 파일을 지우거나 다른 곳으로 옮겨 주세요." "$($v.DriveLetter): 여유 $pct%" }
    }
    $rel = @()
    if ($isAdmin) {
        $rel = @(Get-PhysicalDisk | ForEach-Object { $d = $_; try { $c = $d | Get-StorageReliabilityCounter -ErrorAction Stop; [pscustomobject]@{ Disk = $d.FriendlyName; TemperatureC = $(if ($c.Temperature) { $c.Temperature } else { $null }); TemperatureMaxC = $(if ($c.TemperatureMax) { $c.TemperatureMax } else { $null }); Wear = $c.Wear; ReadErrors = $c.ReadErrorsTotal; WriteErrors = $c.WriteErrorsTotal; PowerOnHours = $c.PowerOnHours } } catch {} })
        foreach ($r in $rel) {
            $q = { param($v) if ($v -eq $null -or "$v" -eq "") { "알 수 없음" } else { $v } }; Say "  신뢰도: $($r.Disk) 온도 $(& $q $r.TemperatureC)C, 마모 $(& $q $r.Wear)%, 읽기 오류 $(& $q $r.ReadErrors), 쓰기 오류 $(& $q $r.WriteErrors), 사용 $(& $q $r.PowerOnHours)시간"
            # 온도·마모는 Windows가 장치에서 받아 준 값(한계 온도 TemperatureMax, 마모 %)으로만 판정한다
            if ($r.TemperatureC -and $r.TemperatureMaxC -and $r.TemperatureC -ge $r.TemperatureMaxC) { Flag 2 "저장장치 '$($r.Disk)'가 너무 뜨겁습니다($($r.TemperatureC)도, 한계 $($r.TemperatureMaxC)도). 뜨거우면 느려지거나 고장 날 수 있습니다." "컴퓨터 주변을 시원하게 하고 먼지를 털어 주세요. 계속되면 수리점에 보여 주세요." "디스크 '$($r.Disk)' 온도 $($r.TemperatureC)C ≥ 한계 $($r.TemperatureMaxC)C" }
            elseif ($r.TemperatureC -and $r.TemperatureMaxC -and $r.TemperatureC -ge $r.TemperatureMaxC - 10) { Flag 1 "저장장치 '$($r.Disk)'가 한계 온도에 가깝습니다($($r.TemperatureC)도, 한계 $($r.TemperatureMaxC)도)." "컴퓨터 주변을 시원하게 하고 먼지를 털어 주세요." "디스크 '$($r.Disk)' 온도 $($r.TemperatureC)C, 한계 $($r.TemperatureMaxC)C" }
            if (($r.Wear -as [int]) -ge 90) { Flag 2 "저장장치 '$($r.Disk)'가 수명을 거의 다 썼습니다(마모 $($r.Wear)%)." "중요한 파일을 지금 다른 곳에 복사해 두고, 저장장치 교체를 알아보세요." "디스크 '$($r.Disk)' Wear=$($r.Wear)%" }
            elseif (($r.Wear -as [int]) -ge 70) { Flag 1 "저장장치 '$($r.Disk)'가 많이 닳았습니다(마모 $($r.Wear)%)." "중요한 파일은 다른 곳에도 복사해 두세요." "디스크 '$($r.Disk)' Wear=$($r.Wear)%" }
            if (($r.ReadErrors -as [int]) -gt 0 -or ($r.WriteErrors -as [int]) -gt 0) { Flag 2 "저장장치 '$($r.Disk)'에서 읽기·쓰기 오류가 났던 기록이 있습니다." "중요한 파일을 지금 다른 곳에 복사해 두고, 수리점에 이 결과를 보여 주세요." "디스크 '$($r.Disk)' 읽기 오류 $($r.ReadErrors), 쓰기 오류 $($r.WriteErrors)" }
        }
    }
    $Sum['disks'] = $pd; $Sum['volumes'] = $vol; $Sum['diskReliability'] = $rel
}

# 시스템 기록: 하드웨어 쪽 신호
$systemChecks = @(
    # 이름, 로그, 필터, 단계, 쉬운 말, 할 일
    @('하드웨어 오류(WHEA)', 'System', @{ ProviderName = 'Microsoft-Windows-WHEA-Logger' }, 2, 'PC 부품(CPU·램·메인보드)이 오류를 냈던 기록이 있습니다. 프로그램이 이유 없이 꺼지는 흔한 원인입니다.', '수리점에 이 결과를 보여 주고 부품 점검을 받으세요.'),
    @('비정상 전원 꺼짐(Kernel-Power 41)', 'System', @{ ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 }, 1, '컴퓨터가 정상적으로 꺼지지 않고 갑자기 꺼진 적이 있습니다(정전·멈춤·전원 문제).', '전원 버튼을 길게 눌러 끈 적이 없다면 전원 장치나 과열을 점검받으세요.'),
    @('블루스크린(BugCheck)', 'System', @{ ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 }, 2, '파란 화면(블루스크린)으로 멈춘 적이 있습니다.', '수리점에 이 결과를 보여 주세요. 드라이버나 부품 문제일 수 있습니다.'),
    @('메모리 부족 경고', 'System', @{ ProviderName = 'Microsoft-Windows-Resource-Exhaustion-Detector'; Id = 2004 }, 1, 'Windows가 메모리가 모자라다고 경고한 적이 있습니다. 큰 작업 중에 프로그램이 꺼질 수 있습니다.', '큰 작업 전에는 다른 프로그램을 닫아 주세요. 자주 그러면 램 추가를 고려하세요.'),
    @('디스크 오류', 'System', @{ ProviderName = 'disk'; Id = 7, 11, 51, 153 }, 1, '저장장치를 읽거나 쓰다가 문제가 생긴 기록이 있습니다(외장 디스크를 그냥 뽑아도 생깁니다).', '외장 디스크는 「안전하게 제거」 후 뽑으세요. 내장 디스크라면 중요한 파일을 복사해 두세요.'),
    @('저장장치 컨트롤러 시간 초과', 'System', @{ ProviderName = 'stornvme', 'storahci'; Id = 129 }, 1, '저장장치가 응답하지 않아 기다린 기록이 있습니다. 잠깐씩 멈추는 원인일 수 있습니다.', '계속되면 수리점에 이 결과를 보여 주세요.'),
    @('그래픽 드라이버 멈춤 후 복구(TDR)', 'System', @{ ProviderName = 'Display'; Id = 4101 }, 1, '그래픽 카드가 잠깐 멈췄다가 다시 살아난 기록이 있습니다. 영상·게임 프로그램이 꺼질 수 있습니다.', '그래픽 드라이버를 최신으로 업데이트하세요. 계속되면 그래픽 카드 점검을 받으세요.'),
    @('메모리 진단 결과', 'System', @{ ProviderName = 'Microsoft-Windows-MemoryDiagnostics-Results' }, -1, $null, $null)
)
Step '3. 하드웨어·시스템 기록 (시스템 로그)' {
    $all = @(); $counts = [ordered]@{}
    foreach ($c in $systemChecks) {
        $ev = Get-Events $c[1] $c[2]
        $counts[$c[0]] = $ev.Count
        $last = if ($ev.Count) { $ev[0].TimeCreated.ToString('yyyy-MM-dd HH:mm') } else { '-' }
        Say ("  {0}: {1}건 (마지막 {2})" -f $c[0], $ev.Count, $last)
        $lvl = $c[3]; $extra = ''
        if ($c[0] -eq '디스크 오류' -and $ev.Count) {
            # 지금 연결된 디스크의 오류만 '주의'. 뽑혀 있는 외장 디스크 것뿐이면 '참고'
            $connected = @(Get-PhysicalDisk | ForEach-Object { [string]$_.DeviceId })
            $onConnected = @($ev | Where-Object { $_.Message -match 'Harddisk(\d+)' -and $connected -contains $matches[1] })
            if (-not $onConnected.Count) { $lvl = 0; $extra = ' 지금은 연결되어 있지 않은 디스크의 기록입니다.' }
        }
        if ($ev.Count -and $lvl -ge 0) { Flag $lvl "$($c[4])$extra (최근 ${Days}일 $($ev.Count)번, 마지막 $last)" $c[5] "$($c[0]) $($ev.Count)건, 마지막 $last" }
        if ($c[0] -eq '메모리 진단 결과') { foreach ($e in $ev | Select-Object -First 3) { Say "    - $($e.TimeCreated.ToString('yyyy-MM-dd')): $(($e.Message -replace '\s+',' '))" } }
        $all += $ev
    }
    # 디스크 오류가 어느 디스크인지: 메시지의 HarddiskN 을 실제 디스크 이름으로
    $diskEv = @($all | Where-Object { $_.ProviderName -eq 'disk' })
    if ($diskEv.Count) {
        $pdMap = @{}; Get-PhysicalDisk | ForEach-Object { $pdMap[[string]$_.DeviceId] = "$($_.FriendlyName) ($($_.BusType))" }
        $diskEv | ForEach-Object { if ($_.Message -match 'Harddisk(\d+)') { $matches[1] } else { '?' } } | Group-Object | ForEach-Object {
            $nm = if ($pdMap.ContainsKey($_.Name)) { $pdMap[$_.Name] } else { '지금 연결 안 됨(외장·뽑힌 디스크일 수 있음)' }
            Say "    - 디스크 $($_.Name) = ${nm}: $($_.Count)건"
        }
    }
    if (($counts['메모리 진단 결과'] -as [int]) -eq 0) {
        Say "  (Windows 메모리 진단을 돌린 기록이 없습니다. 램을 제대로 검사하려면 재부팅이 필요한 'Windows 메모리 진단'을 따로 돌려야 합니다.)"
        Flag 0 "램(메모리)을 검사한 기록이 없습니다. 프로그램이 이유 없이 꺼진다면 램을 한 번 검사해 보는 것이 좋습니다." "시작 메뉴에서 「Windows 메모리 진단」을 열고 「지금 다시 시작하여 문제 확인」을 누르세요(10~20분, 작업을 저장한 뒤에). 결과는 다음 확인 때 여기에 나옵니다." "메모리 진단 기록 없음"
    } else {
        $md = @($all | Where-Object { $_.ProviderName -eq 'Microsoft-Windows-MemoryDiagnostics-Results' } | Select-Object -First 1)
        if ($md.Count -and $md[0].Id -ne 1201) { Flag 2 "Windows 메모리 진단에서 램 오류가 발견됐습니다." "수리점에 이 결과를 보여 주고 램 교체를 상의하세요." "MemoryDiagnostics-Results Id=$($md[0].Id)" }
    }
    Save-Csv (Event-Rows ($all | Sort-Object TimeCreated -Descending)) 'system_hardware_events.csv'
    $Sum['systemEvents'] = $counts
}

Step '3-1. 부팅 시간' {
    # 부팅이 느려지는 것 자체가 상태 신호. Windows 부팅 성능 기록(관리자·시스템 권한으로 읽힘)
    $bt = @(try { Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 20 -ErrorAction Stop } catch { })
    $rows = @(foreach ($e in $bt) {
        $x = [xml]$e.ToXml(); $d = @{}
        foreach ($n in $x.Event.EventData.Data) { $d[$n.Name] = $n.'#text' }
        [pscustomobject]@{ Time = $e.TimeCreated.ToString('s'); BootSec = [math]::Round([double]$d['BootTime'] / 1000, 1); MainPathSec = [math]::Round([double]$d['MainPathBootTime'] / 1000, 1); PostBootSec = [math]::Round([double]$d['BootPostBootTime'] / 1000, 1) }
    })
    if ($rows.Count) {
        $avg = [math]::Round(($rows | Measure-Object BootSec -Average).Average, 1)
        Say "  최근 부팅: $($rows[0].BootSec)초 (로그인 화면까지 $($rows[0].MainPathSec)초 + 그 뒤 $($rows[0].PostBootSec)초) — $($rows[0].Time)"
        Say "  최근 $($rows.Count)번 평균 ${avg}초"
        if ($rows.Count -ge 3 -and $rows[0].BootSec -gt 1.5 * $avg) { Flag 1 "이번에 컴퓨터가 켜지는 데 평소보다 오래 걸렸습니다($($rows[0].BootSec)초, 평소 ${avg}초)." "계속 느리면 시작 프로그램이 너무 많거나 저장장치 문제일 수 있습니다. 수리점에 이 결과를 보여 주세요." "부팅 $($rows[0].BootSec)s, 평균 ${avg}s" }
        Save-Csv $rows 'boot_times.csv'
    } else { Say "  부팅 시간 기록을 읽지 못했습니다(관리자·시스템 권한이 있어야 읽힘)." }
    $Sum['bootTimes'] = $rows
}

if ($Mode -ne 'Quick') {
Step '4. 프로그램 꺼짐 기록 (앱 로그, 모든 프로그램)' {
    $crash = Get-Events 'Application' @{ ProviderName = 'Application Error'; Id = 1000 }
    $hang = Get-Events 'Application' @{ ProviderName = 'Application Hang'; Id = 1002 }
    $rows = foreach ($e in $crash) {
        $p = $e.Properties
        [pscustomobject]@{ Time = $e.TimeCreated.ToString('s'); App = $p[0].Value; AppVersion = $p[1].Value; Module = $p[3].Value; ModuleVersion = $p[4].Value; Exception = ([string]$p[6].Value); Offset = ([string]$p[7].Value); ProcessId = $p[8].Value; AppPath = $p[10].Value; ReportId = $p[12].Value }
    }
    $rows = @($rows)
    Save-Csv $rows 'app_crashes.csv'
    Save-Csv (Event-Rows $hang) 'app_hangs.csv'
    # 같은 프로세스가 두 번 보고되는 경우(0xc0000005 다음 0xc000041d)는 한 번으로 센다
    $unique = @($rows | Group-Object { "$($_.App)|$($_.ProcessId)" } | ForEach-Object { $_.Group[0] })
    $byApp = @($unique | Group-Object App | Sort-Object Count -Descending)
    Say "  꺼짐 $($unique.Count)번 (프로그램 $($byApp.Count)개), 응답 없음 $($hang.Count)번 — 최근 ${Days}일"
    foreach ($g in $byApp | Select-Object -First 12) {
        $mods = ($g.Group | Group-Object Module | Sort-Object Count -Descending | Select-Object -First 3 | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', '
        $codes = ($g.Group | Group-Object Exception | ForEach-Object { $_.Name }) -join ', '
        Say "    - $($g.Name): $($g.Count)번 (모듈: $mods / 예외: $codes, 마지막 $($g.Group[0].Time))"
    }
    if ($byApp.Count -ge 3) { Flag 0 "최근 ${Days}일 동안 프로그램 $($byApp.Count)개가 갑자기 꺼진 적이 있습니다." "한두 번은 흔한 일입니다. 여러 프로그램이 자주 꺼지면 PC 자체 문제일 수 있으니 수리점에 이 결과를 보여 주세요." "꺼진 프로그램 $($byApp.Count)개, 꺼짐 $($unique.Count)번" }
    $sysMods = @($unique | Where-Object { $_.Module -match '^(ntdll|KERNELBASE|ucrtbase|msvcrt)\.dll$' -and $_.Exception -match 'c0000005' })
    $sysApps = @($sysMods | Group-Object App)
    if ($sysApps.Count -ge 3) { Flag 1 "서로 다른 프로그램 $($sysApps.Count)개가 비슷한 방식(메모리 오류)으로 꺼졌습니다. 램 이상일 수 있습니다." "Windows 메모리 진단(시작 메뉴에서 「Windows 메모리 진단」)을 한 번 돌리거나, 수리점에 램 검사를 맡기세요." "c0000005 in ntdll/KERNELBASE/ucrtbase: 프로그램 $($sysApps.Count)개" }
    $Sum['appCrashes'] = [ordered]@{ total = $unique.Count; apps = @($byApp | ForEach-Object { [ordered]@{ app = $_.Name; count = $_.Count } }); hangs = $hang.Count }
    $Sum['crashList'] = @($unique | Select-Object -First 100 Time, App, AppVersion, Module, Exception, Offset, AppPath, ReportId)
    $Sum['watchedCrashes'] = @($unique | Where-Object { $a = $_.App; @($watch | Where-Object { $a -like $_.exe }).Count } | Select-Object Time, App, AppVersion, Module, Exception, Offset, AppPath, ReportId)
}

Step '5. Windows 꺼짐 보고서 (모든 프로그램, 원본은 복사하지 않음)' {
    # 덤프·보고서 원본에는 문서 내용 같은 개인 자료가 들 수 있다. 원본은 그 자리에 두고, Windows가 적어 둔 요약 칸(Sig)만 읽는다.
    $roots = @("$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue")
    foreach ($h in $userHomes) { $roots += @("$h\AppData\Local\Microsoft\Windows\WER\ReportArchive", "$h\AppData\Local\Microsoft\Windows\WER\ReportQueue", "$h\AppData\Local\CrashDumps") }
    $reports = @(); $locked = 0
    foreach ($r in $roots) {
        if (-not (Test-Path $r)) { continue }
        foreach ($it in @(Get-ChildItem $r -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $since })) {
            if ($it.PSIsContainer) {
                $sig = [ordered]@{}; $etype = ''
                $wer = Join-Path $it.FullName 'Report.wer'
                # ProgramData 쪽 보고서는 관리자·시스템 권한(부팅 점검)에서만 읽힌다. 일반 권한이면 개수만 센다.
                $werLines = try { @(Get-Content -LiteralPath $wer -Encoding Unicode -ErrorAction Stop) } catch { if ($_.Exception -is [UnauthorizedAccessException] -or $_.FullyQualifiedErrorId -match 'Unauthorized') { $locked++ }; @() }
                if ($werLines.Count) {
                    foreach ($ln in $werLines) {
                        if ($ln -match '^EventType=(.*)$') { $etype = $matches[1] }
                        elseif ($ln -match '^Sig\[(\d+)\]\.Name=(.*)$') { $sig[$matches[1]] = @{ n = $matches[2] } }
                        elseif ($ln -match '^Sig\[(\d+)\]\.Value=(.*)$' -and $sig.Contains($matches[1])) { $sig[$matches[1]].v = $matches[2] }
                    }
                }
                $dumps = @(Get-ChildItem $it.FullName -File -ErrorAction SilentlyContinue | Where-Object Extension -match '\.(dmp|mdmp|hdmp)$')
                $reports += [pscustomobject]@{ Time = $it.LastWriteTime.ToString('s'); Kind = 'WER'; EventType = $etype
                    Signature = (($sig.Values | ForEach-Object { "$($_.n)=$($_.v)" }) -join '; '); DumpMB = [int](($dumps | Measure-Object Length -Sum).Sum / 1MB) }
            } elseif ($it.Extension -match '\.(dmp|mdmp|hdmp)$') {
                $reports += [pscustomobject]@{ Time = $it.LastWriteTime.ToString('s'); Kind = '덤프'; EventType = ''; Signature = "App=$($it.Name -replace '\.\d+\.dmp$', '')"; DumpMB = [int]($it.Length / 1MB) }
            }
        }
    }
    $reports = @($reports | Sort-Object Time -Descending)
    Save-Csv $reports 'wer_reports.csv'
    Say "  꺼짐 보고서 $($reports.Count)개, 그중 덤프가 있는 것 $(@($reports | Where-Object DumpMB -gt 0).Count)개 (원본은 이 PC에만 있음)"
    if ($locked) { Say "  그중 ${locked}개는 관리자 권한이 있어야 내용이 읽힙니다(컴퓨터를 켤 때 하는 점검에서 읽음). 꺼진 프로그램·예외 코드는 4단계에 있습니다." }
    foreach ($x in $reports | Where-Object Signature | Select-Object -First 8) { Say "    - $($x.Time) $($x.Kind) $($x.EventType): $($x.Signature)" }
    $Sum['werReports'] = @($reports | Select-Object -First 100)
}

Step '6. 지켜볼 프로그램의 설치본·기록 (설정.json)' {
    # 설정.json 의 watch 목록: { name, exe(이름 패턴), places(설치 위치), logs(기록 폴더) }. {home} = 각 사용자 폴더, %ENV% 확장.
    if (-not $watch.Count) { Say "  (설정.json에 지켜볼 프로그램이 없습니다. 설정.예시.json을 보고 적으면 그 프로그램의 설치본·기록도 모읍니다.)" }
    $installs = @(); $wfiles = @()
    foreach ($w in $watch) {
        $expand = { param($p) $o = @(); foreach ($h in $userHomes) { $o += [Environment]::ExpandEnvironmentVariables(($p -replace '\{home\}', $h)) }; $o | Sort-Object -Unique }
        $places = @(foreach ($p in @($w.places)) { & $expand $p })
        $exes = foreach ($p in $places) { if (Test-Path $p) { Get-ChildItem $p -Recurse -Depth 3 -Filter $w.exe -File -ErrorAction SilentlyContinue } }
        $exes = @($exes | Sort-Object FullName -Unique | Select-Object @{n='Program';e={$w.name}}, FullName, @{n='MB';e={[int]($_.Length/1MB)}}, @{n='Modified';e={$_.LastWriteTime.ToString('yyyy-MM-dd HH:mm')}}, @{n='Version';e={$_.VersionInfo.FileVersion}})
        foreach ($e in $exes) { Say "  $($w.name) 설치본: $($e.FullName) ($($e.MB)MB, $($e.Modified), 버전 $($e.Version))" }
        $installs += $exes
        # 프로그램 기록 파일에는 작업 내용(파일 이름, 받아쓴 글 등)이 들 수 있다. 가릴 때는 개수와 꺼짐 기록 이름만 적고, showPersonal 일 때만 복사한다.
        $dest = Join-Path $dir ("logs_" + ($w.name -replace '[^\w가-힣-]', '_'))
        if ($showPersonal) { New-Item -ItemType Directory -Force $dest | Out-Null }
        $logFiles = @(foreach ($l in @(foreach ($p in @($w.logs)) { & $expand $p })) {
            if (Test-Path $l) { Get-ChildItem $l -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '\.(log|txt)$|^crash_' -and $_.LastWriteTime -ge $since -and $_.Length -lt 50MB } }
        })
        if ($showPersonal) { $logFiles | ForEach-Object { Copy-Item $_.FullName $dest -ErrorAction SilentlyContinue } }
        $crashTxt = @($logFiles | Where-Object Name -like 'crash_*')
        Say "  $($w.name) 기록 $($logFiles.Count)개 $(if ($showPersonal) { '복사' } else { '확인(내용은 복사하지 않음)' }), 프로그램 자체 꺼짐 기록 crash_* $($crashTxt.Count)개"
        $wfiles += @($crashTxt | ForEach-Object { "$($w.name)/$($_.Name) ($($_.LastWriteTime.ToString('yyyy-MM-dd HH:mm')))" })
    }
    $Sum['watchedInstalls'] = $installs; $Sum['watchedCrashFiles'] = $wfiles
}
}  # Quick 이 아닐 때만 4~6

Step '6-1. Windows가 이미 재고 있는 것 (신뢰성 모니터·장치 관리자·보안 센터)' {
    # 새로 판단하지 않고 Windows 기본 기능의 값을 그대로 읽어 쉬운 말로 옮긴다. 모두 관리자 권한 없이 읽힘(2026-12-17 집 PC 확인).
    $st = @(Get-CimInstance Win32_ReliabilityStabilityMetrics -ErrorAction SilentlyContinue | Sort-Object TimeGenerated -Descending | Select-Object -First 1)
    if ($st.Count) {
        $idx = [math]::Round($st[0].SystemStabilityIndex, 1)
        Say "  안정성 지수(신뢰성 모니터): $idx / 10 ($($st[0].TimeGenerated.ToString('yyyy-MM-dd HH:mm')))"
        if ($idx -lt 5) { Flag 1 "Windows가 매기는 이 PC의 안정성 점수가 낮습니다($idx/10). 최근 프로그램이나 Windows 오류가 잦았다는 뜻입니다." "시작 메뉴에서 「안정성 기록 보기」를 열면 날짜별로 무엇이 잘못됐는지 볼 수 있습니다. 수리점에 이 결과와 함께 보여 주세요." "SystemStabilityIndex=$idx" }
        $Sum['stabilityIndex'] = $idx
    } else { Say "  안정성 지수: 읽지 못했습니다(신뢰성 모니터가 꺼져 있을 수 있음)." }
    $rr = @(Get-CimInstance Win32_ReliabilityRecords -ErrorAction SilentlyContinue | Where-Object { $_.TimeGenerated -ge $since -and $_.SourceName -notmatch 'WindowsUpdateClient|MsiInstaller' } | Group-Object SourceName | Sort-Object Count -Descending)
    foreach ($g in $rr | Select-Object -First 6) { Say "    - 신뢰성 기록 $($g.Name): $($g.Count)건" }
    $Sum['reliabilityRecords'] = @($rr | ForEach-Object { [ordered]@{ source = $_.Name; count = $_.Count } })
    # 장치 관리자에서 느낌표가 뜨는 장치 (InstanceId에는 일련번호가 들 수 있어 이름·종류·문제 코드만). 사용자가 '사용 안 함'으로 꺼 둔 장치는 뺀다.
    $bad = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -in 'Error', 'Degraded' -and [string]$_.Problem -ne 'CM_PROB_DISABLED' } | Select-Object Class, FriendlyName, Status, @{n='Problem';e={ [string]$_.Problem }})
    foreach ($b in $bad) { Say "  문제 있는 장치: $($b.FriendlyName) ($($b.Class), $($b.Status), $($b.Problem))" }
    if ($bad.Count) { Flag 1 "장치 관리자에 제대로 동작하지 않는 장치가 $($bad.Count)개 있습니다: $(($bad | Select-Object -First 3 | ForEach-Object FriendlyName) -join ', ')" "쓰지 않는 장치라면 괜찮습니다. 쓰는 장치라면 다시 꽂거나 드라이버를 다시 설치해 보세요." "PnP 오류 장치 $($bad.Count)개" }
    if (-not $bad.Count) { Say "  문제 있는 장치: 없음" }
    $Sum['problemDevices'] = $bad
    # 보안 센터에 등록된 백신 (productState 의 12~15비트가 1이면 켜짐)
    $av = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue | Select-Object displayName, @{n='On';e={ (([int]$_.productState -shr 12) -band 0xF) -eq 1 }})
    foreach ($a in $av) { Say "  백신: $($a.displayName) — $(if ($a.On) { '켜짐' } else { '꺼짐' })" }
    if ($av.Count -and -not @($av | Where-Object On).Count) { Flag 1 "켜져 있는 백신이 없습니다." "Windows 보안(시작 메뉴 「Windows 보안」)을 열어 「바이러스 및 위협 방지」를 켜 주세요." "백신 모두 꺼짐" }
    $Sum['antivirus'] = $av
}

if ($isAdmin -and $Mode -ne 'Quick') {
Step '6-2. Windows 시스템 파일 상태 (DISM 상태 확인·sfc 기록, 고치지 않음)' {
    # DISM /CheckHealth: Windows가 이미 '손상됨' 표시를 해 두었는지만 본다(몇 초, 고치지 않음)
    $img = try { Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop } catch { $null }
    if ($img) {
        $hs = [string]$img.ImageHealthState
        Say "  Windows 이미지 상태(DISM): $hs"
        if ($hs -eq 'Repairable') { Flag 2 "Windows 시스템 파일 일부가 손상되어 있습니다. 프로그램이 이상하게 꺼지는 원인이 될 수 있습니다." "수리점에 「Windows 시스템 파일 복구(DISM·sfc)」를 맡기세요. 이 결과를 보여 주면 됩니다." "DISM ImageHealthState=Repairable" }
        elseif ($hs -eq 'NonRepairable') { Flag 2 "Windows 시스템 파일이 고칠 수 없을 만큼 손상되어 있습니다." "중요한 파일을 복사해 두고, 수리점에 Windows 다시 설치를 상의하세요." "DISM ImageHealthState=NonRepairable" }
        $Sum['imageHealth'] = $hs
    } else { Say "  Windows 이미지 상태(DISM): 읽지 못했습니다." }
    # sfc: 직접 돌리지 않고, 마지막으로 돌린 결과를 CBS.log 에서 읽는다
    $cbs = "$env:windir\Logs\CBS\CBS.log"
    $sr = @(try { Select-String -LiteralPath $cbs -Pattern '\[SR\]' -ErrorAction Stop } catch { })
    if ($sr.Count) {
        $lastStart = ($sr | Where-Object { $_.Line -match 'Beginning (Verify and Repair|Verify) transaction' } | Select-Object -Last 1)
        $tail = if ($lastStart) { @($sr | Where-Object LineNumber -ge $lastStart.LineNumber) } else { $sr }
        $when = if ($lastStart -and $lastStart.Line -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2})') { $matches[1] } else { '알 수 없음' }
        $bad = @($tail | Where-Object { $_.Line -match 'Cannot repair member file|Could not reproject corrupted file' }).Count
        $fixed = @($tail | Where-Object { $_.Line -match 'Repairing corrupted file|Repaired file' }).Count
        Say "  sfc 마지막 검사: $when, 고치지 못한 파일 $bad개, 고친 파일 $fixed개"
        if ($bad) { Flag 2 "Windows 시스템 파일 검사(sfc)에서 고치지 못한 파일이 $bad개 있었습니다." "수리점에 「Windows 시스템 파일 복구(DISM·sfc)」를 맡기세요." "sfc Cannot repair $bad ($when)" }
        $Sum['sfc'] = [ordered]@{ last = $when; cannotRepair = $bad; repaired = $fixed }
    } else { Say "  sfc 검사 기록: 없음(최근에 돌린 적이 없거나 기록이 정리됨)" }
}
}

Step '7. 지금 메모리를 많이 쓰는 프로그램' {
    $top = @(Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 Name, Id, @{n='MB';e={[int]($_.WorkingSet64/1MB)}})
    foreach ($t in $top) { Say "  $($t.Name) ($($t.Id)): $($t.MB)MB" }
    $Sum['topProcesses'] = $top
}

Write-Host ""
$worst = ($flags | Measure-Object level -Maximum).Maximum
$light = if ($worst -ge 2) { '빨강 — 점검이 필요합니다' } elseif ($worst -ge 1) { '노랑 — 주의할 점이 있습니다' } else { '초록 — 좋습니다' }
$easy = New-Object System.Collections.Generic.List[string]
$easy.Add("■ 이 PC의 상태: $light")
$easy.Add("  (PC 번호 $pcId, $($started.ToString('yyyy-MM-dd HH:mm')) 확인)")
$easy.Add("")
foreach ($f in ($flags | Sort-Object level -Descending)) {
    $tag = @{ 2 = '[점검 필요]'; 1 = '[주의]'; 0 = '[참고]' }[[int]$f.level]
    $easy.Add("$tag $($f.plain)")
    if ($f.action) { $easy.Add("    → $($f.action)") }
}
if (-not $flags.Count) { $easy.Add("특별히 걱정할 기록이 없습니다.") }
$easy.Add("")
$easy.Add("이 파일을 수리점이나 잘 아는 분께 보여 주면 아래 '전문가용' 자료로 원인을 더 빨리 찾을 수 있습니다.")
$easy.Add("")
$easy.Add("────────── 전문가용 ──────────")
$lines.InsertRange(0, $easy)
$Sum['light'] = $light; $Sum['flags'] = $flags
$lines.Add("")
$lines.Add("== 의심 신호 ($($signals.Count)개)")
if ($signals.Count) { foreach ($s in $signals) { $lines.Add("  - $s") } } else { $lines.Add("  (없음)") }
$lines.Add(""); $lines.Add("※ 의심 신호는 단서일 뿐입니다. 프로그램이 꺼지는 결함 자체는 그 프로그램에서 고쳐야 합니다.")
$Sum['signals'] = $signals
$Sum['seconds'] = [int]((Get-Date) - $started).TotalSeconds
$lines = @($lines | ForEach-Object { Hide $_ })
$lines | Out-File -Encoding utf8 (Join-Path $dir '요약.txt')
Save-Json $Sum 'summary.json'

# 에이전트가 작업 전에 읽는 최신 상태 (Boot·Manual = 전체, Quick = 가벼운 점검)
$head = @("[$Mode] 갱신 $($started.ToString('yyyy-MM-dd HH:mm')) — PC 상태 확인", '')
$stateName = if ($Mode -eq 'Quick') { '최신점검' } else { '최신상태' }
($head + $lines) | Out-File -Encoding utf8 (Join-Path $StateDir "$stateName.txt")
Copy-Item (Join-Path $dir 'summary.json') (Join-Path $StateDir "$stateName.json") -Force
if ($Mode -eq 'Quick') {
    # 원할 때 한 줄: 추세(메모리가 줄어드는지, 디스크 온도가 오르는지)를 보려고
    $temps = @($Sum['diskReliability'] | ForEach-Object { $_.TemperatureC } | Where-Object { $_ -gt 0 })
    $cfree = @($Sum['volumes'] | Where-Object { $_.DriveLetter -eq 'C' } | ForEach-Object { $_.FreeGB })
    [pscustomobject]@{ Time = $started.ToString('s'); AvailableGB = $Sum['ram'].availableGB; CommitGB = $Sum['ram'].commitGB; CommitLimitGB = $Sum['ram'].commitLimitGB;
        CFreeGB = ($cfree | Select-Object -First 1); MaxDiskTempC = ($temps | Measure-Object -Maximum).Maximum; Signals = $signals.Count; SignalText = ($signals -join ' / ') } |
        Export-Csv -Append -NoTypeInformation -Encoding UTF8 (Join-Path $StateDir '점검기록.csv')
    Remove-Item -Recurse -Force $dir
    Write-Host "가벼운 점검 끝: $(Join-Path $StateDir "$stateName.txt")" -ForegroundColor Green
    exit 0
}

$zip = Join-Path $OutDir "$name.zip"
Compress-Archive -Path (Join-Path $dir '*') -DestinationPath $zip -Force
Remove-Item -Recurse -Force $dir
if ($Mode -eq 'Boot') { Get-ChildItem $OutDir -Filter "PC상태_${pcId}_*_부팅.zip" | Sort-Object LastWriteTime -Descending | Select-Object -Skip 30 | Remove-Item -Force }
Write-Host "== 의심 신호 $($signals.Count)개" -ForegroundColor Yellow
foreach ($s in $signals) { Write-Host "  - $s" -ForegroundColor Yellow }
Write-Host ""
Write-Host "결과: $zip ($([int]((Get-Item $zip).Length/1KB))KB) — 이 PC에만 있습니다. 어디로도 보내지 않았습니다." -ForegroundColor Green
