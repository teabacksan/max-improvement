# PC 상태 확인 — 한 번 눌러 설치 (최대 개선점 프로젝트, 2026-12-17)
# 하는 일: 이 폴더의 수집기를 C:\ProgramData\PCState\bin 에 복사하고, 예약 작업 세 개를 등록합니다.
#   1) PC상태확인_부팅 : 컴퓨터를 켤 때마다(시스템 권한) 전체 확인 + 지난 사용 시간의 메모리 평균
#   2) PC상태확인_끌때 : 끌 때(종료·다시 시작·절전 시작) 메모리만 몇 초 안에 기록
#   3) PC상태확인_깰때 : 절전에서 깰 때 메모리만 기록
# 정해진 간격(1시간 등)으로는 돌리지 않습니다 — 프로그램이 무거워지기 때문(마스터 2026-12-17). 예전 'PC상태확인_매시간'은 지웁니다.
# 지우기: uninstall.cmd
param([switch]$Uninstall)
$ErrorActionPreference = 'Stop'
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "관리자 권한이 필요합니다. 잠시 뒤 뜨는 창에서 '예'를 눌러 주세요."
    $args2 = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($Uninstall) { $args2 += '-Uninstall' }
    $p = Start-Process powershell -Verb RunAs -Wait -PassThru -ArgumentList $args2
    exit $p.ExitCode
}
$root = Join-Path $env:ProgramData 'PCState'
$bin = Join-Path $root 'bin'
$names = @('PC상태확인_부팅', 'PC상태확인_끌때', 'PC상태확인_깰때')
$old = @('PC상태확인_매시간')

if ($Uninstall) {
    foreach ($n in $names + $old) { Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue }
    if (Test-Path $bin) { Remove-Item -Recurse -Force $bin }
    Write-Host "지웠습니다. (지금까지의 결과는 $root 에 남겨 두었습니다. 필요 없으면 그 폴더를 지우셔도 됩니다.)" -ForegroundColor Green
    exit 0
}

New-Item -ItemType Directory -Force $bin | Out-Null
foreach ($f in @('pc_collect.ps1', '설정.json', '설정.예시.json', '읽어보기.txt')) {
    $src = Join-Path $PSScriptRoot $f
    if (Test-Path $src) { Copy-Item $src $bin -Force }
}
$script = Join-Path $bin 'pc_collect.ps1'
function New-Action([string]$mode) {
    New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -Mode $mode"
}
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName $names[0] -Action (New-Action 'Boot') -Trigger (New-ScheduledTaskTrigger -AtStartup) -Principal $principal -Settings $settings -Description '컴퓨터를 켤 때마다 PC 상태를 확인합니다(읽기만 함). 최대 개선점 프로젝트.' -Force | Out-Null
foreach ($n in $old) { Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue }
# Windows 이벤트로 시작: 끌 때 = User32 1074(종료·다시 시작 요청) 또는 Kernel-Power 42(절전 시작),
# 깰 때 = Power-Troubleshooter 1(절전에서 돌아옴). 끌 때는 시간이 짧아 메모리만 남긴다.
function New-EventTrigger([string]$xpath) {
    $cls = Get-CimClass -ClassName MSFT_TaskEventTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
    $t = New-CimInstance -CimClass $cls -ClientOnly
    $t.Enabled = $true
    $t.Subscription = "<QueryList><Query Id='0' Path='System'><Select Path='System'>$xpath</Select></Query></QueryList>"
    $t
}
$offXPath = "*[System[Provider[@Name='User32'] and EventID=1074]] or *[System[Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=42]]"
$wakeXPath = "*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]"
$quick = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $names[1] -Action (New-Action 'Shutdown') -Trigger (New-EventTrigger $offXPath) -Principal $principal -Settings $quick -Description '끌 때(종료·다시 시작·절전 시작) 메모리를 몇 초 안에 기록합니다(읽기만 함). 최대 개선점 프로젝트.' -Force | Out-Null
Register-ScheduledTask -TaskName $names[2] -Action (New-Action 'Wake') -Trigger (New-EventTrigger $wakeXPath) -Principal $principal -Settings $quick -Description '절전에서 깰 때 메모리를 기록합니다(읽기만 함). 최대 개선점 프로젝트.' -Force | Out-Null

foreach ($n in $names) {
    $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
    if (-not $t) { Write-Host "등록 실패: $n" -ForegroundColor Red; exit 1 }
}
Write-Host "설치했습니다. 지금 한 번 확인을 시작합니다(1~3분, 화면에는 안 보입니다)." -ForegroundColor Green
Start-ScheduledTask -TaskName $names[0]
Write-Host "결과는 $root 에 생깁니다(최신상태.txt). 맨 위에 쉬운 말 요약이 있습니다. PC 이름·사용자 이름 같은 개인 정보는 가려서 적습니다."
exit 0
