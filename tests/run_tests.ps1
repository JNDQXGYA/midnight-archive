#  run_tests.ps1 -- 一条命令跑完所有集成测试。负责人：丙。
#
#  用法（任意目录都行）：
#      powershell -ExecutionPolicy Bypass -File tests\run_tests.ps1
#
#  如果 swipl 不在 PATH 上，先设环境变量：
#      $env:SWIPL = 'C:\Program Files\swipl\bin\swipl.exe'
#
#  退出码：0 全部通过；1 有测试失败；2 环境没配好（找不到 swipl 或 pyperplan）。
#  环境没配好时不会静默跳过任何一套，而是把话说清楚让人去装。

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$swipl = if ($env:SWIPL) { $env:SWIPL } else { 'swipl' }

if (-not (Get-Command $swipl -ErrorAction SilentlyContinue)) {
    Write-Host "ENV ERROR: swipl not found" -ForegroundColor Yellow
    Write-Host "  install SWI-Prolog, or set `$env:SWIPL to swipl.exe"
    exit 2
}

$suites = @('t_bridge', 't_runner', 't_execution', 't_domain', 't_game', 't_playthrough', 't_v2', 't_i18n')
$failed = @()
$envErrors = @()

foreach ($s in $suites) {
    $file = Join-Path $root "tests\integration\$s.pl"
    Write-Host ""
    Write-Host ("=" * 60) -ForegroundColor DarkGray
    Write-Host " $s" -ForegroundColor Cyan
    Write-Host ("=" * 60) -ForegroundColor DarkGray
    # t_playthrough / t_v2 / t_i18n 是 PLUnit 用例，入口是 run_tests；其余套件自带 main/0。
    $goal = if ($s -in @('t_playthrough', 't_v2', 't_i18n')) { 'run_tests, halt' } else { 'main, halt' }
    & $swipl -q -g $goal $file
    $code = $LASTEXITCODE
    if ($code -eq 2) { $envErrors += $s }
    elseif ($code -ne 0) { $failed += $s }
}

Write-Host ""
if ($failed.Count -eq 0 -and $envErrors.Count -eq 0) {
    Write-Host "ALL PASS ($($suites.Count) suites)" -ForegroundColor Green
    exit 0
}

if ($failed.Count -eq 0) {
    Write-Host "ENV ERROR: $($envErrors -join ', ') did not run" -ForegroundColor Yellow
    Write-Host "  pyperplan is not configured, so these suites bailed out instead of testing."
    Write-Host "  Fix: set `$env:PYPERPLAN_EXE to the pyperplan executable,"
    Write-Host "       or copy config.local.example.pl to config.local.pl and edit the path."
    exit 2
}

Write-Host "FAILED: $($failed -join ', ')" -ForegroundColor Red
if ($envErrors.Count -gt 0) {
    Write-Host "ENV ERROR: $($envErrors -join ', ')" -ForegroundColor Yellow
}
exit 1
