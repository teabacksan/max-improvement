# PC 상태 확인 — 한 번 눌러 설치 (최대 개선점 프로젝트, 2026-12-17)
# 하는 일: 이 폴더의 수집기를 C:\ProgramData\PCState\bin 에 복사하고, 예약 작업 두 개를 등록합니다.
#   1) PC상태확인_부팅   : 컴퓨터를 켤 때마다(시스템 권한) 전체 확인
#   2) PC상태확인_매시간 : 1시간마다 가벼운 확인(메모리·디스크·온도·새 오류)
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
$names = @('PC상태확인_부팅', 'PC상태확인_매시간')

if ($Uninstall) {
    foreach ($n in $names) { Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue }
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
$hourly = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(10) -RepetitionInterval (New-TimeSpan -Hours 1)
Register-ScheduledTask -TaskName $names[1] -Action (New-Action 'Quick') -Trigger $hourly -Principal $principal -Settings $settings -Description '1시간마다 PC 상태를 가볍게 확인합니다(읽기만 함). 최대 개선점 프로젝트.' -Force | Out-Null

foreach ($n in $names) {
    $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
    if (-not $t) { Write-Host "등록 실패: $n" -ForegroundColor Red; exit 1 }
}
Write-Host "설치했습니다. 지금 한 번 확인을 시작합니다(1~3분, 화면에는 안 보입니다)." -ForegroundColor Green
Start-ScheduledTask -TaskName $names[0]
Write-Host "결과는 $root 에 생깁니다(최신상태.txt). 맨 위에 쉬운 말 요약이 있습니다. PC 이름·사용자 이름 같은 개인 정보는 가려서 적습니다."
exit 0
