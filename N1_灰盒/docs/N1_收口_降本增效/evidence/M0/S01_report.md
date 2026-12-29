## S01 报告

- 步骤：S01 基线固定、快测分离与回滚支点（里程碑 M0）
- 状态：**DONE_WITH_NOTES**（基线冻结、快测与运行器就绪；仍存在 2 个环境已知夹具失败，如实保留未改绿；无代码/业务改动）
- 实际耗时：约 15 分钟墙钟（18:18 开工 → 18:33 报告；其中全量基线 276.72s，大部分时间在等 W3-01）
- 提交：`S01: freeze lean baseline and fast test entry`（分支 `n1-lean`，基于 `4cce1a0`，未 push、未打标签）

### 1. 改动文件

新增（全部为本步允许范围；未改任何业务规则、UI、数据、旧测试）：
- `tests/run_lean_smoke.gd` — 快测入口（自包含 26 断言；不复制旧测试源码、不改旧断言）
- `tools/run_lean_baseline.ps1` — 基线/全量运行器（PowerShell 7；逐测试记录退出码/通过失败/耗时/摘要行；生成 manifest 与摘要）
- `docs/N1_收口_降本增效/evidence/M0/baseline_manifest.json` — 实测基线清单（schema `n1-lean-baseline-manifest-v1`）
- `docs/N1_收口_降本增效/evidence/M0/S01_report.md` — 本报告
- `docs/N1_收口_降本增效/evidence/M0/S01/git_status_at_start.txt` — 分支/HEAD/工作树状态摘要
- `docs/N1_收口_降本增效/evidence/M0/S01/run_*.summary.txt`（20 个）— 每个测试的摘要（不落完整日志；完整日志留在本机 `%TEMP%\n1_lean_baseline_*`，不入库）

文档同步（仅状态与口径，不涉及契约变更；均为仓库内文件）：`docs/N1_收口_降本增效/04_执行任务板.md` 顶部状态行、`docs/N1_收口_降本增效/README.md` 状态横幅、`docs/中期自检调整/{README.md,01_调整后开发计划.md}` 进度行、`docs/README.md` 进度行、`docs/00_本轮任务清单.md` 状态横幅、`N1_灰盒/README.md` 收口段状态。工作区根 `D:\AI做游戏\HANDOFF.md`、`D:\AI做游戏\TASKS.md` 同步了 S01 结果与提交 hash（在仓库外，不提交）。
未改 `.gitignore`、未改 `.gitattributes`、未动 `*.gd.uid` 与 `N1_灰盒/后续修改方向参考/`。

**新增契约字段意图**：无。S01 不改任何业务契约、数据 schema、W4-01/W1/W2/W3 断言或阈值；快测与运行器是测试基础设施。

### 2. 分支 / HEAD / 工作树状态

- 当前分支：`n1-lean`（从 `main` 的 `4cce1a0` 切出；`merge_base_main_head = 4cce1a0`）
- 基线 HEAD：`4cce1a03cd55e1ec1c5be496a0ea219a8f903342`（`docs: add mid-term adjusted plan and tidy N1 lean docs`）
- 开工时工作树：跟踪文件无修改/无暂存；仅未跟踪的 `*.gd.uid`（17 个）与 `N1_灰盒/后续修改方向参考/`（保留不动、未提交）。详见 `evidence/M0/S01/git_status_at_start.txt`。

### 3. 基线实测（全量运行器，headless）

- 环境：Godot `D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`；`--headless --path N1_灰盒 --script res://tests/<file>`
- 运行器命令（全量）：
  ```powershell
  pwsh -NoProfile -File N1_灰盒\tools\run_lean_baseline.ps1 -All `
    -ManifestPath N1_灰盒\docs\N1_收口_降本增效\evidence\M0\baseline_manifest.json `
    -SummaryDir  N1_灰盒\docs\N1_收口_降本增效\evidence\M0\S01 -TimeoutSeconds 900
  ```
  运行器总退出码 `0`；总墙钟 `276.72s`。
- 汇总：**20 个测试脚本；断言 4342 通过 / 3 失败**；
  - 全绿脚本 18 个（含快测）；
  - 环境已知夹具失败脚本 2 个（`run_w2_04_tests.gd`、`run_w2_05_tests.gd`），失败断言 3 条；
  - 代码失败 `code_or_unknown = 0`、超时 `timeout = 0`、缺摘要 `summary_missing = 0`。

| # | 测试脚本 | 退出码 | 通过 | 失败 | 分类 | 耗时(s) |
|---|---|---|---:|---:|---|---:|
| 1 | run_lean_smoke.gd | 0 | 26 | 0 | pass | 1.15 |
| 2 | run_w1_tests.gd | 0 | 223 | 0 | pass | 1.22 |
| 3 | run_w2_01_tests.gd | 0 | 60 | 0 | pass | 0.67 |
| 4 | run_w2_02_tests.gd | 0 | 99 | 0 | pass | 1.31 |
| 5 | run_w2_03_tests.gd | 0 | 103 | 0 | pass | 1.13 |
| 6 | run_w2_04_tests.gd | 1 | 101 | 1 | environment_fixture_known | 2.51 |
| 7 | run_w2_05_tests.gd | 1 | 148 | 2 | environment_fixture_known | 2.04 |
| 8 | run_w2_06_tests.gd | 0 | 64 | 0 | pass | 0.84 |
| 9 | run_w3_01_tests.gd | 0 | 352 | 0 | pass | 148.34 |
| 10 | run_w3_02_tests.gd | 0 | 613 | 0 | pass | 9.37 |
| 11 | run_w3_03_tests.gd | 0 | 449 | 0 | pass | 13.33 |
| 12 | run_w3_04_tests.gd | 0 | 334 | 0 | pass | 22.30 |
| 13 | run_w3_05_tests.gd | 0 | 106 | 0 | pass | 6.58 |
| 14 | run_w3_06_tests.gd | 0 | 126 | 0 | pass | 6.76 |
| 15 | run_w3_07_tests.gd | 0 | 209 | 0 | pass | 17.78 |
| 16 | run_w3_08_tests.gd | 0 | 257 | 0 | pass | 9.92 |
| 17 | run_w3_09_tests.gd | 0 | 84 | 0 | pass | 8.34 |
| 18 | run_w3_fix_agronomy_replay_tests.gd | 0 | 44 | 0 | pass |2.42 |
| 19 | run_w3_v8_bridge_tests.gd | 0 | 323 | 0 | pass | 5.02 |
| 20 | run_w4_01_tests.gd | 0 | 621 | 0 | pass | 15.56 |

每条测试的命令均为：
`& $godot --headless --path N1_灰盒 --script res://tests/<上表脚本>`；完整命令/退出码/耗时/摘要行以 `evidence/M0/baseline_manifest.json` 与 `evidence/M0/S01/<脚本>.summary.txt` 为准；W1/W2 亦有等价命令 `& $godot --headless --path N1_灰盒 --script res://tests/run_w2_02_tests.gd` 等。

说明（与步骤卡/旧文档口径的差异，以实跑为准）：
- 步骤卡里举例的 `run_w3_economy_tests.gd` 不存在；实际 W3 为拆分的 `run_w3_01..09`、`run_w3_fix_agronomy_replay_tests.gd`、`run_w3_v8_bridge_tests.gd` 共 11 个脚本（合计 2806 通过 0 失败），全部纳入基线。
- 步骤卡/旧文档写 `run_w2_02_tests.gd 97/0`，实测 **99/0**（w2_02 任务卡早先已从 97 扩到 99；以本次实测 99 冻结）。
- 仓库里没有旧 `run_tests_all.ps1`；本步新增的 `tools/run_lean_baseline.ps1 -All` 即全量入口。

### 4. 基线与已知环境失败（冻结清单）

| 脚本 | 失败断言原文摘要 | 分类 | 处理 |
|---|---|---|---|
| run_w2_04_tests.gd | `FAIL  normal/stress 夹具 SHA-256 未变` | 环境已知夹具失败（旧夹具在受限/本机构建中哈希变化，与 N1 代码无关） | 保留失败，不改绿；不计入代码通过率 |
| run_w2_05_tests.gd | `FAIL  真实夹具 SHA-256 符合预期：w2_demo_view.json — c1c9b8f2…`；`FAIL  真实夹具 SHA-256 符合预期：w2_stress_view.json — 21243596…` | 环境已知夹具失败（同上，两个真实夹具文件） | 保留失败，不改绿；不计入代码通过率 |

- 环境失败：2 个脚本 / 3 条断言；代码失败：0；超时：0。
- 与 `HANDOFF.md` 旧口径（受限环境 29 项：w1 10、w2_02 16、w2_04 1、w2_05 2）对照：本机放开环境实测只余 W2-04/05 的 3 条，其余（W1 10、w2_02 16）本机已全绿，**以本次实测为准**。
- 未超过 29 条上限、无核心断言失败、无超时 → 不触发「停手回报」条件；但这些失败按"不隐藏、不 no-op 改绿"处理，故本步状态为 DONE_WITH_NOTES。

### 5. 快测入口

- 路径：`tests/run_lean_smoke.gd`（自包含 `extends SceneTree`；退出码 0=通过，1=失败；末行 `LEAN-SMOKE RESULT passed=26 failed=0 total=26`）
- 命令：`& $godot --headless --path N1_灰盒 --script res://tests/run_lean_smoke.gd`
- 实测：**26 通过 / 0 失败，退出码 0**；进程墙钟 **1.15s**（脚本内部 `elapsed_ms=270`），远低于 60s 目标。
- 覆盖内容（不复制旧测试源码）：
  1. W4-01 主要 tax intent：`tax_policy_set` 1 个正向（household_qian=6 + client_key → ok/OK/kind/policy 字段 + 快照变化）；1 个拒绝（同 client_key 改 payload → `W4_DUPLICATE_REQUEST` 零副作用）；另附幂等重放、未知 kind → `W4_INVALID_KIND`、缺 client_key → `W4_INVALID_PAYLOAD`。
  2. W1 核心：`RulesCore.create` 快照；`TickEngine.run_years(1)` 过夜空年 360 日（时钟 -769-01-01、days_elapsed=360、无副作用）；核心快照往返 1 例（`RulesCore.from_snapshot` 成功且 canonical 快照逐字一致、`restore_checkpoint` 成功）。
  3. W2-01 摄像机：创建/初始中心、平移、重置、缩放、2× 平移、屏幕↔世界换算。
  4. W2-02 provider：普通/压力夹具加载、`legend.layers` 11 层层序、普通夹具 116 实体。
- **明确声明：快测通过 ≠ 全量 W4-01 门禁**。快测只是每步的秒级自检，任何一个 Sxx 仍必须跑相关全量（见下节），W4-01 的 621 条门禁在改动 W4 相关文件时必须完整通过。

### 6. 后续每一步固定要跑的三条命令（主控照抄）

```powershell
$godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
$n1    = 'D:\AI做游戏\春秋战略游戏\N1_灰盒'

# ① 快测（秒级自检；通过 ≠ 门禁）
& $godot --headless --path $n1 --script res://tests/run_lean_smoke.gd

# ② 本步相关全量（按 Sxx 卡片替换脚本清单；也可用运行器只跑指定文件）
& $godot --headless --path $n1 --script res://tests/run_w4_01_tests.gd      # 例：W4 相关
pwsh -NoProfile -File "$n1\tools\run_lean_baseline.ps1" -Only run_n1_contract_tests.gd,run_w4_01_tests.gd

# ③ 最终 W1–W4 全量回归（里程碑收口或目录改动时；生成新的 manifest 与摘要）
pwsh -NoProfile -File "$n1\tools\run_lean_baseline.ps1" -All `
  -ManifestPath "$n1\docs\N1_收口_降本增效\evidence\M0\baseline_manifest.json" `
  -SummaryDir  "$n1\docs\N1_收口_降本增效\evidence\M0\S01" -TimeoutSeconds 900
```

- 运行器退出码 0 当且仅当没有 `code_or_unknown` / `timeout` / `summary_missing`；环境已知夹具失败照常计入 failed 字段并在 manifest 中按脚本标记 `environment_fixture_known`，不隐藏。
- 新测试命名沿用 `tests/run_n1_<name>_tests.gd`；改名/新增测试脚本时需在 S02 及以后同步 manifest 基线预期（当前冻结 20 个脚本；S02 新增 `run_n1_contract_tests.gd` 不计入本基线的"旧断言数不变"约束，但旧 19 个脚本的断言数必须保持：W1 223、W2-01 60、W2-02 99、W2-04 101+1、W2-05 148+2、W3 各如上表、W4-01 621）。

### 7. 验收清单（DoD）

- [x] 报告含基线 HEAD、分支、每条测试命令/退出码/通过失败/耗时、环境失败分类、快测入口路径、快测命令与耗时（见 §2–§5 及 manifest）。
- [x] 快测入口在干净环境退出码 0（实测 26/0，1.15s；不含本机已知环境失败用例，全量失败如实保留在基线表中）。
- [x] 旧测试文件断言数不变（本步未改任何旧测试文件；`git diff --stat` 仅限本步允许文件）。
- [x] 主控提交为 `S01: freeze lean baseline and fast test entry` 并写 `S01_report.md`。

### 8. 已知限制 / 未做

- 未改 `.gitignore`（运行器只写 `%TEMP%` 日志，无仓库内临时产物，无需忽略项）；未改 `.gitattributes`。
- 完整 Godot 日志留在本机 `%TEMP%\n1_lean_baseline_*`，不进仓库；仓库内只提交 manifest 与逐测试摘要（摘要含命令、退出码、耗时、计数行、失败行原文，不含无关隐私路径）。
- 未新增业务逻辑/门面/投影/UI/AI，未触碰 W4-02～06 实现内容，未改 W4-01/W1/W2/W3 任何断言或阈值，未删除任何失败测试。
- 部分 W3/W4 测试退出时会打印 Godot 引擎 `ERROR: N resources still in use at exit` 告警，但退出码为 0 且计数全绿；这是引擎退出提示，不代表用例失败（运行器以退出码+计数行为准）。
- W2-04/05 的 3 条夹具 SHA-256 失败仍未修（按 S01 约束不处理旧夹具哈希断言）。
- 快测非门禁：省略了 W4-01 621 门禁的绝大多数断言、W1 完整年度、W3 全部回归；仅作秒级冒烟。

### 9. 需要主控或用户决定的问题

1. 是否接受 `run_w2_04_tests.gd`（1）与 `run_w2_05_tests.gd`（2）这 2 个脚本 / 3 条断言的环境已知夹具失败作为 **M0 冻结基线**（不阻断 S02；若要求这 3 条也必须绿，需要另行立项处理夹具哈希，不在 S01 允许范围内）。
2. `run_w2_02_tests.gd` 旧文档 97 与实测 99 的口径差已在报告中按实测 99 冻结；是否需要在 W2-02 任务卡或 HANDOFF 里同步改旧数字（本步未改历史文档正文，仅在本报告与 HANDOFF 注明）。
3. 提交后 `n1-lean` 指向 S01 提交；是否继续派发 S02（`N1LiveSession`/`N1IntentGateway`/`N1ReadModel` 门面）——按计划由主控在用户确认后继续，M1 用户门未过不进下一批、不打 `n1-lean-m1`、不 push。
