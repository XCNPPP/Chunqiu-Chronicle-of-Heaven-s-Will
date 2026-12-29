<#
.SYNOPSIS
  N1 降本收口：基线/全量运行器（tools/run_lean_baseline.ps1 -All）。
.DESCRIPTION
  运行 N1_灰盒/tests 下全部 run_*.gd（含 run_lean_smoke.gd），逐个记录退出码、通过/失败计数、
  耗时、计数摘要行与进程末行；不改任何测试/业务文件。

  -ManifestPath <file>   额外写一份机器可读 JSON 清单（schema=n1-lean-baseline-manifest-v1）。
  -SummaryDir <dir>      为每个测试写一份只含摘要的 .summary.txt（不落完整日志）。
  -Only <names>          只跑指定测试文件（如 -Only run_lean_smoke.gd,run_w4_01_tests.gd）。
  -TimeoutSeconds <n>    单个测试超时秒数（默认 900）；超时记 category=timeout 并计为非通过。
  -Godot <exe>           覆盖 Godot 控制台可执行文件路径。

  计数解析：同时识别 `passed=N failed=M`（W3/W4 风格）与 `N 通过，M 失败`（W1/W2 风格），
  从日志末尾向前取最后一条计数行，避免被 Godot 退出时的引擎告警行干扰。

  已知环境夹具失败（HANDOFF.md：run_w2_04_tests / run_w2_05_tests 的夹具 SHA-256 校验项）
  照常计入 failed 字段，category 标记为 environment_fixture_known；不隐藏、不改绿。
  退出码：0 = 没有 code_or_unknown / timeout / summary_missing；1 = 存在上述任一。
#>
[CmdletBinding()]
param(
    [switch]$All,
    [string]$Godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe',
    [int]$TimeoutSeconds = 900,
    [string]$ManifestPath = '',
    [string]$SummaryDir = '',
    [string[]]$Only = @()
)

$ErrorActionPreference = 'Stop'

if (-not $All) {
    Write-Host '用法: pwsh -File tools/run_lean_baseline.ps1 -All [-ManifestPath <file>] [-SummaryDir <dir>] [-Only <names>] [-TimeoutSeconds 900] [-Godot <exe>]'
    exit 2
}

$n1   = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $n1
if (-not (Test-Path -LiteralPath $Godot)) {
    Write-Host "Godot 可执行文件不存在: $Godot"
    exit 1
}
if (-not (Test-Path -LiteralPath (Join-Path $n1 'tests'))) {
    Write-Host "tests 目录不存在: $n1\tests"
    exit 1
}

function New-Dir([string]$p) {
    if ($p -and -not (Test-Path -LiteralPath $p)) {
        New-Item -ItemType Directory -Path $p -Force | Out-Null
    }
}

$stamp   = Get-Date -Format 'yyyyMMdd_HHmmss'
$logDir  = Join-Path $env:TEMP ("n1_lean_baseline_" + $stamp)
New-Dir $logDir
if ($SummaryDir) { New-Dir $SummaryDir }
if ($ManifestPath) { New-Dir (Split-Path -Parent $ManifestPath) }

$files = @(Get-ChildItem -LiteralPath (Join-Path $n1 'tests') -Filter 'run_*.gd' | Sort-Object Name)
if ($Only.Count -gt 0) {
    $OnlySet = @($Only | ForEach-Object { ($_ -split ',') | ForEach-Object { $_.Trim() } } | Where-Object { $_ -ne '' })
    $files = @($files | Where-Object { ($OnlySet -contains $_.Name) -or ($OnlySet -contains $_.BaseName) })
}
if ($files.Count -eq 0) {
    Write-Host '没有匹配的 run_*.gd 测试文件'
    exit 1
}

$knownEnv = @('run_w2_04_tests.gd', 'run_w2_05_tests.gd')

$branch = 'unknown'
$head   = 'unknown'
$base   = 'unknown'
try { $branch = (@(& git -C $repo rev-parse --abbrev-ref HEAD 2>$null) | Select-Object -First 1) } catch { }
try { $head   = (@(& git -C $repo rev-parse HEAD 2>$null) | Select-Object -First 1) } catch { }
try { $base   = (@(& git -C $repo merge-base main HEAD 2>$null) | Select-Object -First 1) } catch { }

$results = @()
$idx = 0
$swTotal = [System.Diagnostics.Stopwatch]::StartNew()

foreach ($f in $files) {
    $idx++
    $name     = $f.Name
    $baseName = $f.BaseName
    $outFile  = Join-Path $logDir ($baseName + '.out.log')
    $errFile  = Join-Path $logDir ($baseName + '.err.log')
    $argLine  = '--headless --path "{0}" --script "res://tests/{1}"' -f $n1, $name
    $commandText = "`"$Godot`" $argLine"

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $Godot -ArgumentList $argLine -PassThru -WindowStyle Hidden -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $timedOut = $false
    if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
        $timedOut = $true
        try { $p.Kill($true) } catch { try { $p.Kill() } catch { } }
        try { $p.WaitForExit(5000) | Out-Null } catch { }
    }
    $sw.Stop()
    $exitCode = $null
    if (-not $timedOut) {
        try { $p.Refresh(); $exitCode = $p.ExitCode } catch { $exitCode = $null }
    }

    $sb = New-Object System.Text.StringBuilder
    foreach ($lf in @($outFile, $errFile)) {
        if (Test-Path -LiteralPath $lf) {
            [void]$sb.Append([System.IO.File]::ReadAllText($lf, [System.Text.Encoding]::UTF8))
            [void]$sb.Append("`n")
        }
    }
    $rawLines = @($sb.ToString() -split "`r?`n")
    $lines = @($rawLines | Where-Object { $_.Trim() -ne '' })

    $summaryLine = ''
    $passed = $null
    $failedCount = $null
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $l = [string]$lines[$i]
        if ($l -match 'passed=(\d+)\s+failed=(\d+)') {
            $passed = [int]$Matches[1]; $failedCount = [int]$Matches[2]; $summaryLine = $l.Trim(); break
        }
        if ($l -match '(\d+)\s*通过[，,]\s*(\d+)\s*失败') {
            $passed = [int]$Matches[1]; $failedCount = [int]$Matches[2]; $summaryLine = $l.Trim(); break
        }
    }
    $lastLine = ''
    if ($lines.Count -gt 0) { $lastLine = ([string]$lines[$lines.Count - 1]).Trim() }
    $failureLines = @($lines | Where-Object { $_ -match '^\s*(FAIL\b|\[FAIL\])' } | Select-Object -First 8 | ForEach-Object { $_.Trim() })
    $hasFailSha = (@($failureLines | Where-Object { $_ -match 'SHA-256' }).Count -gt 0)

    $category = 'pass'
    if ($timedOut) {
        $category = 'timeout'
    } elseif ($passed -eq $null -or $failedCount -eq $null) {
        $category = 'summary_missing'
    } elseif ($exitCode -ne 0 -or $failedCount -gt 0) {
        if (($knownEnv -contains $name) -and $hasFailSha) { $category = 'environment_fixture_known' }
        else { $category = 'code_or_unknown' }
    }

    $row = [ordered]@{
        test           = $name
        script         = "res://tests/$name"
        command        = $commandText
        exit_code      = $exitCode
        timed_out      = $timedOut
        duration_s     = [math]::Round($sw.Elapsed.TotalSeconds, 2)
        passed         = $passed
        failed         = $failedCount
        summary_line   = $summaryLine
        last_line      = $lastLine
        category       = $category
        failure_lines  = $failureLines
    }
    $results += $row

    if ($SummaryDir) {
        $txt = @()
        $txt += "test: $name"
        $txt += "command: $commandText"
        $txt += "exit_code: $exitCode"
        $txt += "timed_out: $timedOut"
        $txt += "duration_s: $([math]::Round($sw.Elapsed.TotalSeconds, 2))"
        $txt += "passed: $passed"
        $txt += "failed: $failedCount"
        $txt += "category: $category"
        $txt += "summary_line: $summaryLine"
        if ($failureLines.Count -gt 0) {
            $txt += 'failure_lines:'
            foreach ($fl in $failureLines) { $txt += "  $fl" }
        }
        $txt += "log_dir: $logDir"
        $txt | Set-Content -LiteralPath (Join-Path $SummaryDir ($baseName + '.summary.txt')) -Encoding UTF8
    }

    Write-Host ("[{0}/{1}] {2}  exit={3} passed={4} failed={5} cat={6} {7}s" -f $idx, $files.Count, $name, $exitCode, $passed, $failedCount, $category, $row.duration_s)
}

$swTotal.Stop()

$rowsPass = @($results | Where-Object { $_.category -eq 'pass' })
$rowsEnv  = @($results | Where-Object { $_.category -eq 'environment_fixture_known' })
$rowsBad  = @($results | Where-Object { $_.category -eq 'code_or_unknown' })
$rowsTo   = @($results | Where-Object { $_.category -eq 'timeout' })
$rowsMiss = @($results | Where-Object { $_.category -eq 'summary_missing' })
$sumPassed = 0; $sumFailed = 0
foreach ($r in $results) {
    if ($r.passed -ne $null) { $sumPassed += [int]$r.passed }
    if ($r.failed -ne $null) { $sumFailed += [int]$r.failed }
}

$manifest = [ordered]@{
    schema                    = 'n1-lean-baseline-manifest-v1'
    generated_at              = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    branch                    = $branch
    head                      = $head
    merge_base_main_head      = $base
    godot_exe                 = $Godot
    n1_path                   = $n1
    runner                    = 'tools/run_lean_baseline.ps1 -All'
    timeout_seconds           = $TimeoutSeconds
    totals                    = [ordered]@{
        tests                     = $results.Count
        pass                      = $rowsPass.Count
        environment_fixture_known = $rowsEnv.Count
        code_or_unknown           = $rowsBad.Count
        timeout                   = $rowsTo.Count
        summary_missing           = $rowsMiss.Count
        assertions_passed         = $sumPassed
        assertions_failed         = $sumFailed
        wall_duration_s           = [math]::Round($swTotal.Elapsed.TotalSeconds, 2)
    }
    known_environment_failures = @($rowsEnv | ForEach-Object { $_.test })
    tests                     = $results
}
$manifestJson = $manifest | ConvertTo-Json -Depth 8
$defaultManifest = Join-Path $logDir 'baseline_manifest.json'
[System.IO.File]::WriteAllText($defaultManifest, $manifestJson, (New-Object System.Text.UTF8Encoding($false)))
if ($ManifestPath) {
    [System.IO.File]::WriteAllText($ManifestPath, $manifestJson, (New-Object System.Text.UTF8Encoding($false)))
}

Write-Host ''
Write-Host '================ N1 lean baseline summary ================'
$results | ForEach-Object {
    [pscustomobject]@{
        test     = $_.test
        exit     = $_.exit_code
        passed   = $_.passed
        failed   = $_.failed
        category = $_.category
        seconds  = $_.duration_s
    }
} | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
Write-Host ("TOTALS tests={0} pass={1} environment_fixture_known={2} code_or_unknown={3} timeout={4} summary_missing={5} assertions_passed={6} assertions_failed={7} wall={8}s" -f $results.Count, $rowsPass.Count, $rowsEnv.Count, $rowsBad.Count, $rowsTo.Count, $rowsMiss.Count, $sumPassed, $sumFailed, [math]::Round($swTotal.Elapsed.TotalSeconds, 2))
Write-Host "manifest: $defaultManifest"
if ($ManifestPath) { Write-Host "manifest copy: $ManifestPath" }
if ($rowsEnv.Count -gt 0) { Write-Host ("known environment fixture failures (not hidden): " + (($rowsEnv | ForEach-Object { $_.test }) -join ', ')) }

if (($rowsBad.Count + $rowsTo.Count + $rowsMiss.Count) -gt 0) { exit 1 } else { exit 0 }
