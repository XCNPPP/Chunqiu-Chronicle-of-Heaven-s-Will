# M1 / S04 证据目录说明（离线规则脑跑完一个真实年）

本目录保存 S04（离线规则脑 · 年度推进 · 年末摘要 · 时间线 · 确定性/读档续跑）的实测证据。
所有数字来自真实规则层（W4-01 财政 + W3 粮仓/人口账本）与 `gateway.submit` 回执；无 LLM、无网络、无随机数、无墙钟。

## 1. 目录内容

| 文件 | 说明 |
| --- | --- |
| `year_seed42.log` | CLI 跑 seed=42 的完整输出（含 RESULT 行） |
| `year_seed42.json` | seed=42 年末摘要 JSON（`run_lean_m1_year.gd --json-out` 写出） |
| `year_seed7.log` / `year_seed7.json` | seed=7 的输出与年末摘要 |
| `year_seed2026.log` / `year_seed2026.json` | seed=2026 的输出与年末摘要（含 1 条真实规则拒绝） |
| `year_default_seed42.log` | 不带任何参数运行（验证默认 seed=42） |
| `run_n1_offline_year_tests.log` | `run_n1_offline_year_tests.gd` 全量断言日志（112/0） |
| `regression_*.log` | 4 个旧回归的原始输出（w4_01 / w1 / lean_smoke / n1_contract） |

## 2. CLI 用法（`tests/run_lean_m1_year.gd`）

```powershell
$godot = "D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
$n1    = "D:\AI做游戏\春秋战略游戏\N1_灰盒"

# 默认：seed=42，打印全部回执事件 + 最近 12 条系统账本事件
& $godot --headless --path $n1 --script res://tests/run_lean_m1_year.gd

# 指定种子 + 时间线系统事件打印条数 + 输出年末摘要 JSON
& $godot --headless --path $n1 --script res://tests/run_lean_m1_year.gd -- --seed=7 --timeline=8 --json-out=<绝对路径>\year_seed7.json
& $godot --headless --path $n1 --script res://tests/run_lean_m1_year.gd -- --seed=2026 --json-out=<绝对路径>\year_seed2026.json
```

参数（`-- --key=value` 优先，环境变量回退；`OS.get_cmdline_user_args()` 解析）：

| 参数 | 环境变量回退 | 默认 | 含义 |
| --- | --- | --- | --- |
| `--seed=N` | `N1_YEAR_SEED` | `42` | 传给 `N1SessionFactory.build_wired_default(seed)` 的真实世界种子 |
| `--timeline=N` | `N1_YEAR_TIMELINE` | `12` | 时间线里打印的「最近 N 条系统账本事件」条数；回执事件始终全部打印；`N<=0` 打印全部系统事件 |
| `--json-out=PATH` | `N1_YEAR_JSON_OUT` | 空（不写） | 把年末摘要 JSON（indent=2、sort_keys）写到 PATH；不写仓库内默认文件 |

退出码：成功（`days_run=360` 且摘要生成）为 `0`，工厂构建失败为 `1`。
Godot 退出时的 `ObjectDB instances leaked` / `resources still in use` 属引擎 headless 退出清理噪声，不影响 RESULT 行与退出码。

输出段落：`LEAN_M1_YEAR` 头行（seed/nation/days_run/brain_submitted/decision_days）、`clock` 起止、`ending_state`（国库现金、民间现金合计、国库粮、粮仓总库存/总仓容、欠税、现金费用沉没）、`policy` / `distress`、`intents` 计数、按 kind 计数、`REJECTED` 行、`key_changes`、`causes`、`timeline` 摘要与逐条事件、`json-out`、末行 `LEAN_M1_YEAR RESULT ok=true seed=N days_run=360 accepted=A rejected=R`。

## 3. 复现命令

```powershell
# S04 新测试（112 断言）
& $godot --headless --path $n1 --script res://tests/run_n1_offline_year_tests.gd

# 旧回归（必须全绿）
& $godot --headless --path $n1 --script res://tests/run_w4_01_tests.gd
& $godot --headless --path $n1 --script res://tests/run_w1_tests.gd
& $godot --headless --path $n1 --script res://tests/run_lean_smoke.gd
& $godot --headless --path $n1 --script res://tests/run_n1_contract_tests.gd
```

实测结果见 `../S04_report.md` 的 §4。
