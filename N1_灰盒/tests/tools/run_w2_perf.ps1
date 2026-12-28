param(
    [string]$GodotExe = ''
)

# W2-06-01 非 headless 性能压测包装：
# 1) 启动真实窗口 Godot 跑 capture_w2_perf.gd（预热 2s + 采样 60s）
# 2) 原样保留 stdout/stderr 到 %TEMP%\n1_w2_06_perf\
# 3) 扫描 ERROR: / SCRIPT ERROR / Parse Error 并把真实退出码回填 w2_perf_stress.json
$ErrorActionPreference = 'Stop'
$n1Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$evidenceJson = Join-Path $n1Root 'docs\W2_2D灰盒地图与只读界面\steps\W2-06_性能可读性与验收证据\evidence\w2_perf_stress.json'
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
$logDir = Join-Path $env:TEMP 'n1_w2_06_perf'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$stdoutLog = Join-Path $logDir 'perf_stdout.log'
$stderrLog = Join-Path $logDir 'perf_stderr.log'
Remove-Item -LiteralPath $stdoutLog, $stderrLog -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath $evidenceJson) { Remove-Item -LiteralPath $evidenceJson -Force }

Write-Host "[perf] Godot: $GodotExe"
Write-Host '[perf] 真实窗口预热 2s + 采样 60s，约 65 秒；原始日志仅写 %TEMP%...'
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$p = Start-Process -FilePath $GodotExe -ArgumentList @('--path', $n1Root, '--script', 'res://tests/capture_w2_perf.gd') -PassThru -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog
$finished = $p.WaitForExit(180000)
if (-not $finished) {
    Write-Host '[perf] 超时 180s，终止压测进程'
    try { $p.Kill($true) } catch { try { $p.Kill() } catch {} }
    $p.WaitForExit(5000) | Out-Null
}
$sw.Stop()
$exitCode = if ($finished) { $p.ExitCode } else { 124 }
$stdoutText = if (Test-Path -LiteralPath $stdoutLog) { Get-Content -LiteralPath $stdoutLog -Raw -Encoding utf8 } else { '' }
$stderrText = if (Test-Path -LiteralPath $stderrLog) { Get-Content -LiteralPath $stderrLog -Raw -Encoding utf8 } else { '' }
Write-Host '--- perf stdout (filtered) ---'
($stdoutText -split "`r?`n") | Where-Object { $_ -match 'PERF |^== |Godot Engine|OpenGL|Vulkan|D3D12' } | ForEach-Object { Write-Host $_ }
if (-not [string]::IsNullOrWhiteSpace($stderrText)) {
    Write-Host '--- perf stderr (tail 20) ---'
    ($stderrText -split "`r?`n") | Select-Object -Last 20 | ForEach-Object { Write-Host $_ }
}

$allText = $stdoutText + "`n" + $stderrText
$scanLines = ($allText -split "`r?`n") | Where-Object { $_ -match 'SCRIPT ERROR|Parse Error|ERROR:' }
$errorMatches = @($scanLines | Where-Object { $_ -match 'SCRIPT ERROR|Parse Error|ERROR:' })
$warnCount = @(($allText -split "`r?`n") | Where-Object { $_ -match 'WARNING:' }).Count
if (-not (Test-Path -LiteralPath $evidenceJson)) {
    Write-Host "[perf] FAIL：压测未产出 $evidenceJson（exit=$exitCode）"
    exit 3
}
$json = Get-Content -LiteralPath $evidenceJson -Raw -Encoding utf8 | ConvertFrom-Json
$json | Add-Member -NotePropertyName 'script_error_count' -NotePropertyValue $errorMatches.Count -Force
$json | Add-Member -NotePropertyName 'wrapper_process_exit_code' -NotePropertyValue $exitCode -Force
$json | Add-Member -NotePropertyName 'wrapper_elapsed_seconds' -NotePropertyValue ([math]::Round($sw.Elapsed.TotalSeconds, 2)) -Force
$json | Add-Member -NotePropertyName 'wrapper_pattern_scan' -NotePropertyValue ([ordered]@{
    status = 'DONE'
    patterns = @('ERROR:', 'SCRIPT ERROR', 'Parse Error')
    stdout_log = $stdoutLog
    stderr_log = $stderrLog
    matched_count = $errorMatches.Count
    warning_count = $warnCount
    matched_lines = @($errorMatches | Select-Object -First 20)
    note = 'ERROR/WARNING 原文仅保存在 %TEMP% 原始日志；JSON 记录扫描计数与摘录。'
}) -Force
$json.gates | Add-Member -NotePropertyName 'wrapper_exit_zero' -NotePropertyValue ($exitCode -eq 0) -Force
$json.gates.script_errors_zero = ($errorMatches.Count -eq 0 -and $exitCode -eq 0)
$json.gates.overall_ok = [bool]$json.gates.runtime_metrics_ok -and [bool]$json.gates.fixture_reference_visibility_ok -and [bool]$json.gates.actions_ok -and [bool]$json.gates.script_errors_zero -and ($exitCode -eq 0)
$json | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $evidenceJson -Encoding utf8
Write-Host "[perf] exit=$exitCode errors=$($errorMatches.Count) warnings=$warnCount elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1))s overall_ok=$($json.gates.overall_ok)"
Write-Host "[perf] JSON: $evidenceJson"
if ([bool]$json.gates.overall_ok) { exit 0 } else { exit 1 }
