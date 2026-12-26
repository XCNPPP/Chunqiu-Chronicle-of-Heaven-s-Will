param(
    [string]$GodotExe = '',
    [switch]$WithPerf,
    [string]$SummaryPath = ''
)

# W2-06-05 全量回归 runner：顺序跑 W1 + W2-01..06 headless，汇总通过数/失败数/退出码。
# 可选 -WithPerf：额外跑真实窗口 60s 性能压测（tests/tools/run_w2_perf.ps1），本脚本不重复跑。
$ErrorActionPreference = 'Stop'
$n1Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if ([string]::IsNullOrWhiteSpace($GodotExe)) {
    $candidates = @(
        'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe',
        'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe'
    )
    foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { $GodotExe = $c; break } }
    if ([string]::IsNullOrWhiteSpace($GodotExe)) {
        $cmd = Get-Command godot -ErrorAction SilentlyContinue
        if ($cmd) { $GodotExe = $cmd.Source }
    }
}
if ([string]::IsNullOrWhiteSpace($GodotExe) -or -not (Test-Path -LiteralPath $GodotExe)) {
    Write-Error "找不到 Godot 可执行文件；请用 -GodotExe 指定。"
    exit 2
}
$logDir = Join-Path $env:TEMP 'n1_w2_06_tests'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
if ([string]::IsNullOrWhiteSpace($SummaryPath)) { $SummaryPath = Join-Path $logDir 'summary.md' }
$suites = @(
    @{ Name = 'W1'; Script = 'res://tests/run_w1_tests.gd' },
    @{ Name = 'W2-01'; Script = 'res://tests/run_w2_01_tests.gd' },
    @{ Name = 'W2-02'; Script = 'res://tests/run_w2_02_tests.gd' },
    @{ Name = 'W2-03'; Script = 'res://tests/run_w2_03_tests.gd' },
    @{ Name = 'W2-04'; Script = 'res://tests/run_w2_04_tests.gd' },
    @{ Name = 'W2-05'; Script = 'res://tests/run_w2_05_tests.gd' },
    @{ Name = 'W2-06'; Script = 'res://tests/run_w2_06_tests.gd' }
)
$rows = @()
$allOk = $true
foreach ($s in $suites) {
    $outLog = Join-Path $logDir ("{0}.stdout.log" -f $s.Name)
    $errLog = Join-Path $logDir ("{0}.stderr.log" -f $s.Name)
    Remove-Item -LiteralPath $outLog, $errLog -ErrorAction SilentlyContinue
    Write-Host ("[tests] 运行 {0} ..." -f $s.Name)
    $p = Start-Process -FilePath $GodotExe -ArgumentList @('--headless', '--path', $n1Root, '--script', $s.Script) -PassThru -RedirectStandardOutput $outLog -RedirectStandardError $errLog
    $finished = $p.WaitForExit(180000)
    if (-not $finished) { try { $p.Kill($true) } catch {}; $p.WaitForExit(5000) | Out-Null }
    $code = if ($finished) { $p.ExitCode } else { 124 }
    $text = (Get-Content -LiteralPath $outLog -Raw -Encoding utf8 -ErrorAction SilentlyContinue) + "`n" + (Get-Content -LiteralPath $errLog -Raw -Encoding utf8 -ErrorAction SilentlyContinue)
    $totalMatch = [regex]::Match($text, '合计：(\d+) 通过，(\d+) 失败')
    $passed = if ($totalMatch.Success) { [int]$totalMatch.Groups[1].Value } else { 0 }
    $failed = if ($totalMatch.Success) { [int]$totalMatch.Groups[2].Value } else { -1 }
    $scan = @(($text -split "`r?`n") | Where-Object { $_ -match 'SCRIPT ERROR|Parse Error|ERROR:' })
    $ok = ($finished -and $code -eq 0 -and $failed -eq 0 -and $scan.Count -eq 0 -and $totalMatch.Success)
    if (-not $ok) { $allOk = $false }
    $rows += [ordered]@{ name = $s.Name; script = $s.Script; passed = $passed; failed = $failed; exit_code = $code; error_lines = $scan.Count; ok = $ok; stdout_log = $outLog; stderr_log = $errLog }
    Write-Host ("[tests] {0}: passed={1} failed={2} exit={3} errors={4} ok={5}" -f $s.Name, $passed, $failed, $code, $scan.Count, $ok)
}
if ($WithPerf) {
    Write-Host '[tests] -WithPerf：运行真实窗口 60s 性能压测（约 65s）...'
    $perfOut = Join-Path $logDir 'perf_summary.log'
    & (Join-Path $PSScriptRoot 'run_w2_perf.ps1') -GodotExe $GodotExe *> $perfOut
    $perfExit = $LASTEXITCODE
    Get-Content -LiteralPath $perfOut -Encoding utf8 | Where-Object { $_ -match '^\[perf\]|^PERF |^--- ' } | ForEach-Object { Write-Host $_ }
    $rows += [ordered]@{ name = 'W2-06-perf'; script = 'res://tests/capture_w2_perf.gd'; passed = if ($perfExit -eq 0) { 1 } else { 0 }; failed = if ($perfExit -eq 0) { 0 } else { 1 }; exit_code = $perfExit; error_lines = 0; ok = ($perfExit -eq 0); stdout_log = $perfOut; stderr_log = '' }
    if ($perfExit -ne 0) { $allOk = $false }
}
$md = @()
$md += "# N1 W2 全量回归（自动摘要 · $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))"
$md += ''
$md += "- Godot: ``$GodotExe``"
$md += "- 调用: ``tests/tools/run_w2_all.ps1``" + $(if ($WithPerf) { ' ``-WithPerf``' } else { '' })
$md += ''
$md += '| 套件 | 通过 | 失败 | 退出码 | ERROR 行数 | 结论 |'
$md += '|---|---:|---:|---:|---:|---|'
foreach ($r in $rows) { $md += ("| {0} | {1} | {2} | {3} | {6} | {4} |" -f $r.name, $r.passed, $r.failed, $r.exit_code, $(if ($r.ok) { 'PASS' } else { 'FAIL' }), $r.ok, $r.error_lines) }
$md += ''
$md += "- 总判定: **$(if ($allOk) { 'PASS' } else { 'FAIL' })**"
$md += "- 原始 stdout/stderr 仅存 ``%TEMP%\n1_w2_06_tests\``（不提交长日志）。"
$md | Set-Content -LiteralPath $SummaryPath -Encoding utf8
Write-Host "[tests] 总判定: $(if ($allOk) { 'PASS' } else { 'FAIL' })；摘要: $SummaryPath"
if ($allOk) { exit 0 } else { exit 1 }
