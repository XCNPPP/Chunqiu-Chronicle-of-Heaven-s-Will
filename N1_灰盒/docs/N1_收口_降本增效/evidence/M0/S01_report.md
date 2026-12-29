## S01 报告

- 步骤：S01 基线固定、快测分离与回滚支点（里程碑 M0）
- 状态：**DONE**（基线冻结、快测与运行器就绪；W2 夹具哈希期望误口已修复，最终全量复测 20 脚本 / 4345 过 / 0 失败）
- 实际耗时：约 15 分钟墙钟（首轮 18:18 开工 → 18:33 报告）；后续夹具哈希修复与重测约 10 分钟（18:35–18:41）
- 提交：`S01: freeze lean baseline and fast test entry`（分支 `n1-lean`，基于 `4cce1a0`，提交 `7362e93`）；修复提交 `fix(w2): align fixture SHA-256 with canonical LF bytes`（随本报告修订一并提交；未 push、未打标签）

**修订记录（2026-12-29）**：初次提交后用户不接受 W2-04/W2-05 的 3 条夹具 SHA-256 失败，要求先查清并修复。根因：两测试的期望哈希常量误取了夹具 **CRLF 换行版**的 SHA-256，而仓库 `.gitattributes` 规定 `*.json text eol=lf`，工作区与已提交 blob 的 `w2_demo_view.json`（119089 字节）/ `w2_stress_view.json`（220650 字节）均为 LF（0 个 CR）。修复仅更新两个测试的期望常量（`tests/run_w2_04_tests.gd` 的 `EXPECTED_HASH`、`tests/run_w2_05_tests.gd` 的 `FIXTURE_HASHES`），断言原文与数量不变，夹具与业务代码未改。修复后全量基线重测见 §3–§4；修复前清单留档 `evidence/M0/S01/pre_fix_baseline_manifest.json`。

### 1. 改动文件

新增（全部为本步允许范围；未改任何业务规则、UI、数据，未改旧断言原文与数量）：
- `tests/run_lean_smoke.gd` — 快测入口（自包含 26 断言；不复制旧测试源码、不改旧断言）
- `tools/run_lean_baseline.ps1` — 基线/全量运行器（PowerShell 7；逐测试记录退出码/通过失败/耗时/摘要行；生成 manifest 与摘要）
- `docs/N1_收口_降本增效/evidence/M0/baseline_manifest.json` — 实测基线清单（schema `n1-lean-baseline-manifest-v1`；修复后复测覆盖）
- `docs/N1_收口_降本增效/evidence/M0/S01_report.md` — 本报告
- `docs/N1_收口_降本增效/evidence/M0/S01/git_status_at_start.txt` — 分支/HEAD/工作树状态摘要
- `docs/N1_收口_降本增效/evidence/M0/S01/run_*.summary.txt`（20 个）— 每个测试的摘要（修复后复测版本；修复前 manifest 另存为 `S01/pre_fix_baseline_manifest.json`）
- `docs/N1_收口_降本增效/evidence/M0/S01/pre_fix_baseline_manifest.json` — 修复前首轮基线清单（4342 过 / 3 失败），供审计对照

后续修复改动（用户指令「不接受，分析是哪里出了问题，先让子代理修复好，再进行 S02」）：
- `tests/run_w2_04_tests.gd` — 仅 `EXPECTED_HASH` 两个常量更新为 LF 规范字节 SHA-256 + 口径注释
- `tests/run_w2_05_tests.gd` — 仅 `FIXTURE_HASHES` 两个常量更新为 LF 规范字节 SHA-256 + 口径注释

文档同步（仅状态与口径，不涉及契约变更；均为仓库内文件）：`docs/N1_收口_降本增效/04_执行任务板.md` 顶部状态行、`docs/N1_收口_降本增效/README.md` 状态横幅、`docs/中期自检调整/{README.md,01_调整后开发计划.md}` 进度行、`docs/README.md` 进度行、`docs/00_本轮任务清单.md` 状态横幅、`N1_灰盒/README.md` 收口段状态、`steps/S02_统一门面与接口.md` line 21 公开 API 校准为契约口径。工作区根 `D:\AI做游戏\HANDOFF.md`、`D:\AI做游戏\TASKS.md` 同步了 S01 结果与提交 hash（在仓库外，不提交）。
未改 `.gitignore`、未改 `.gitattributes`、未动 `*.gd.uid` 与 `N1_灰盒/后续修改方向参考/`。

**新增契约字段意图**：无。S01 不改任何业务契约、数据 schema、W4-01/W1/W2/W3 断言原文或阈值；快测与运行器是测试基础设施；夹具哈希修复只校准测试期望常量。

### 2. 分支 / HEAD / 工作树状态

- 当前分支：`n1-lean`（从 `main` 的 `4cce1a0` 切出；`merge_base_main_head = 4cce1a0`）
- S01 基线提交：`7362e93`（`S01: freeze lean baseline and fast test entry`，`4cce1a03cd55e1ec1c5be496a0ea219a8f903342` 的后继）；修复提交：`fix(w2): align fixture SHA-256 with canonical LF bytes`（位于其后的 `n1-lean` 提交，完整 hash 记入 `D:\AI做游戏\HANDOFF.md`）
- 开工时工作树：跟踪文件无修改/无暂存；仅未跟踪的 `*.gd.uid`（17 个）与 `N1_灰盒/后续修改方向参考/`（保留不动、未提交）。详见 `evidence/M0/S01/git_status_at_start.txt`。

### 3. 基线实测（最终，修复后全量运行器，headless）

- 环境：Godot `D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`；`--headless --path N1_灰盒 --script res://tests/<file>`
- 运行器命令（全量）：
  ```powershell
  pwsh -NoProfile -File N1_灰盒\tools\run_lean_baseline.ps1 -All `
    -ManifestPath N1_灰盒\docs\N1_收口_降本增效\evidence\M0\baseline_manifest.json `
    -SummaryDir  N1_灰盒\docs\N1_收口_降本增效\evidence\M0\S01 -TimeoutSeconds 900
  ```
  运行器总退出码 `0`；总墙钟 `281.77s`。
- 汇总：**20 个测试脚本；断言 4345 通过 / 0 失败**；
  - 全绿脚本 20 个（含快测）；
  - `environment_fixture_known = 0`、代码失败 `code_or_unknown = 0`、超时 `timeout = 0`、缺摘要 `summary_missing = 0`。
- 修复前首轮（仅留档对照）：20 个脚本，4342 通过 / 3 失败（W2-04 101/1、W2-05 148/2，曾被分类为 `environment_fixture_known`；根因与修复见 §4）。

| # | 测试脚本 | 退出码 | 通过 | 失败 | 分类 | 耗时(s) |
|---|---|---|---|---:|---|---:|
| 1 | run_lean_smoke.gd | 0 | 26 | 0 | pass | 1.05 |
| 2 | run_w1_tests.gd | 0 | 223 | 0 | pass | 1.12 |
| 3 | run_w2_01_tests.gd | 0 | 60 | 0 | pass | 0.66 |
| 4 | run_w2_02_tests.gd | 0 | 99 | 0 | pass | 1.40 |
| 5 | run_w2_03_tests.gd | 0 | 103 | 0 | pass | 1.12 |
| 6 | run_w2_04_tests.gd | 0 | 102 | 0 | pass | 2.51 |
| 7 | run_w2_05_tests.gd | 0 | 150 | 0 | pass | 2.05 |
| 8 | run_w2_06_tests.gd | 0 | 64 | 0 | pass | 0.84 |
| 9 | run_w3_01_tests.gd | 0 | 352 | 0 | pass | 153.13 |
| 10 | run_w3_02_tests.gd | 0 | 613 | 0 | pass | 9.36 |
| 11 | run_w3_03_tests.gd | 0 | 449 | 0 | pass | 13.24 |
| 12 | run_w3_04_tests.gd | 0 | 334 | 0 | pass | 22.40 |
| 13 | run_w3_05_tests.gd | 0 | 106 | 0 | pass | 6.58 |
| 14 | run_w3_06_tests.gd | 0 | 126 | 0 | pass | 6.58 |
| 15 | run_w3_07_tests.gd | 0 | 209 | 0 | pass | 17.79 |
| 16 | run_w3_08_tests.gd | 0 | 257 | 0 | pass | 10.00 |
| 17 | run_w3_09_tests.gd | 0 | 84 | 0 | pass | 8.54 |
| 18 | run_w3_fix_agronomy_replay_tests.gd | 0 | 44 | 0 | pass | 2.42 |
| 19 | run_w3_v8_bridge_tests.gd | 0 | 323 | 0 | pass | 5.10 |
| 20 | run_w4_01_tests.gd | 0 | 621 | 0 | pass | 15.75 |

每条测试的命令均为：
`& $godot --headless --path N1_灰盒 --script res://tests/<上表脚本>`；完整命令/退出码/耗时/摘要行以 `evidence/M0/baseline_manifest.json` 与 `evidence/M0/S01/<脚本>.summary.txt` 为准；W1/W2 亦有等价命令 `& $godot --headless --path N1_灰盒 --script res://tests/run_w2_02_tests.gd` 等。

说明（与步骤卡/旧文档口径的差异，以实跑为准）：
- 步骤卡里举例的 `run_w3_economy_tests.gd` 不存在；实际 W3 为拆分的 `run_w3_01..09`、`run_w3_fix_agronomy_replay_tests.gd`、`run_w3_v8_bridge_tests.gd` 共 11 个脚本（合计 2806 通过 0 失败），全部纳入基线。
- 步骤卡/旧文档写 `run_w2_02_tests.gd 97/0`，实测 **99/0**（w2_02 任务卡早先已从 97 扩到 99；以本次实测 99 冻结）。
- 仓库里没有旧 `run_tests_all.ps1`；本步新增的 `tools/run_lean_baseline.ps1 -All` 即全量入口。运行器用 `-Only` 挑选子集时仍须同时传 `-All`（否则打印用法并退出 2）。

### 4. 夹具 SHA-256 校验失败：定位、修复与复测

| 脚本 | 失败断言（修复前） | 根因 | 修复（commit `fix(w2): align fixture SHA-256 with canonical LF bytes`） | 修复后实测 |
|---|---|---|---|---|
| run_w2_04_tests.gd | `FAIL  normal/stress 夹具 SHA-256 未变` | `EXPECTED_HASH` 两个常量误取 CRLF 字节哈希（4e3bf97d… / 18fc5d76…） | 常量改为 LF 规范字节 SHA-256：`w2_demo_view.json` = c1c9b8f2…d0f7、`w2_stress_view.json` = 21243596…d4f7；加口径注释；断言原文与数量不变 | **102 通过 / 0 失败**，exit 0；`PASS normal/stress 夹具 SHA-256 未变` |
| run_w2_05_tests.gd | `FAIL 真实夹具 SHA-256 符合预期：w2_demo_view.json / w2_stress_view.json`（2 条） | `FIXTURE_HASHES` 两个常量误取 CRLF 字节哈希 | 同上（两个常量改为 LF 规范哈希；`FileAccess.get_sha256` / `Guard.sha256_file` 实测逻辑未改） | **150 通过 / 0 失败**，exit 0；两条夹具断言均 PASS |

- 证据（定位）：两夹具仅有一次提交 `a7fc6c3`，HEAD blob 与 `a7fc6c3` blob 相同；`w2_demo_view.json` 119089 字节、`w2_stress_view.json` 220650 字节，工作区与 `git show` 的 LF 数分别 4121/7615、CR 均为 0，实测 SHA-256 即上述新值；把同一内容转成 CRLF 后的 SHA-256 逐字等于测试旧常量。仓库 `.gitattributes` 规定 `*.json text eol=lf`；仓库 `.git/config` 的 `core.autocrlf=false`；夹具文件本身未改。
- 全仓 grep 旧哈希 `4e3bf97d` / `18fc5d76` 仅见于历史 W2 证据与 QA 记录（`W2-05 evidence/w2_readonly.md`、`W2-04 evidence/README.md`、`W2-03 evidence/README.md`、`W2-03 06_QA与验收记录.md`、`W2-04 06_QA与验收记录.md`、`W2-06 evidence/w2_qa.md`），均为历史记录、未改；没有其它测试/工具/当前有效文档把这些旧值写成现行期望。`W4 08_W3v8受控桥接口卡` 中“W2-04/05 夹具 SHA-256 漂移 3 项”为旧基线文字描述，保持历史原状。
- 分类修正：S01 首轮把这两处归为“环境已知夹具失败”是错误归类；实际是**测试期望常量的换行符口径错误**（代码/测试侧问题），与受限环境或夹具本体无关。运行器保留的 `environment_fixture_known` 分类规则仅为兼容旧 manifest，不改变「全部通过才算绿」的判据。
- 修复后主控复核：lead 复跑两测试（102/0、150/0，exit 0），再跑全量基线得 §3 的 20/20 pass、4345/0、运行器 exit 0。

### 5. 快测入口

- 路径：`tests/run_lean_smoke.gd`（自包含 `extends SceneTree`；退出码 0=通过，1=失败；末行 `LEAN-SMOKE RESULT passed=26 failed=0 total=26`）
- 命令：`& $godot --headless --path N1_灰盒 --script res://tests/run_lean_smoke.gd`
- 实测：**26 通过 / 0 失败，退出码 0**；最终全量中进程墙钟 **1.05s**（首轮 1.15s，脚本内部 elapsed_ms=270），远低于 60s 目标。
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

# ② 本步相关全量（按 Sxx 卡片替换脚本清单；也可用运行器只跑指定文件；-Only 必须与 -All 同用）
& $godot --headless --path $n1 --script res://tests/run_w4_01_tests.gd      # 例：W4 相关
pwsh -NoProfile -File "$n1\tools\run_lean_baseline.ps1" -All -Only run_n1_contract_tests.gd,run_w4_01_tests.gd

# ③ 最终 W1–W4 全量回归（里程碑收口或目录改动时；生成新的 manifest 与摘要）
pwsh -NoProfile -File "$n1\tools\run_lean_baseline.ps1" -All `
  -ManifestPath "$n1\docs\N1_收口_降本增效\evidence\M0\baseline_manifest.json" `
  -SummaryDir  "$n1\docs\N1_收口_降本增效\evidence\M0\S01" -TimeoutSeconds 900
```

- 运行器退出码 0 当且仅当没有 `code_or_unknown` / `timeout` / `summary_missing`；`environment_fixture_known` 分类虽有兼容规则，但本基线已无该类失败，预期全绿。
- 新测试命名沿用 `tests/run_n1_<name>_tests.gd`；改名/新增测试脚本时需在后续步骤同步基线预期（当前 S01 冻结 20 个脚本 / 4345 断言；S02 新增 `run_n1_contract_tests.gd` 不计入本基线的"旧断言数不变"约束，但旧 19 个脚本的断言数必须保持：W1 223、W2-01 60、W2-02 99、W2-03 103、W2-04 102、W2-05 150、W2-06 64、W3 各如上表、W4-01 621）。

### 7. 验收清单（DoD）

- [x] 报告含基线 HEAD、分支、每条测试命令/退出码/通过失败/耗时、失败分类、快测入口路径、快测命令与耗时（见 §2–§5 及 manifest）。
- [x] 快测入口在干净环境退出码 0（实测 26/0，最终全量中 1.05s）。
- [x] 全量基线修复后 20 个脚本全部通过、断言 4345/0、运行器 exit 0；旧测试断言原文与数量不变（仅按用户要求校准 W2-04/05 两个期望哈希常量）。
- [x] 主控提交为 `S01: freeze lean baseline and fast test entry` 并写 `S01_report.md`；缺陷修复单独提交 `fix(w2): align fixture SHA-256 with canonical LF bytes`。

### 8. 已知限制 / 未做

- 未改 `.gitignore`（运行器只写 `%TEMP%` 日志，无仓库内临时产物，无需忽略项）；未改 `.gitattributes`。
- 完整 Godot 日志留在本机 `%TEMP%\n1_lean_baseline_*`，不进仓库；仓库内只提交 manifest 与逐测试摘要（摘要含命令、退出码、耗时、计数行、失败行原文，不含无关隐私路径）。
- 未新增业务逻辑/门面/投影/UI/AI，未触碰 W4-02～06 实现内容，未改 W4-01/W1/W2/W3 任何断言或公式，未删除任何失败测试。
- 部分 W3/W4 测试退出时会打印 Godot 引擎 `ERROR: N resources still in use at exit` 告警，但退出码为 0 且计数全绿；这是引擎退出提示，不代表用例失败（运行器以退出码+计数行为准）。
- 快测非门禁：省略了 W4-01 621 门禁的绝大多数断言、W1 完整年度、W3 全部回归；仅作秒级冒烟。
- 修复前首轮 manifest 仅作审计留档（`S01/pre_fix_baseline_manifest.json`），不再作为基线依据。

### 9. 需要主控或用户决定的问题

1. ~~是否接受 W2-04/05 的 3 条环境和已知夹具失败作为 M0 冻结基线~~ → 用户明确不接受；已完成根因修复与全量复测（0 失败），问题关闭。
2. `run_w2_02_tests.gd` 旧文档 97 与实测 99 的口径差已在报告中按实测 99 冻结；本步未改 W2-02 历史任务卡正文，仅在报告与 HANDOFF 注明。
3. 用户已要求「修复好再进行 S02」；S02（`N1LiveSession`/`N1IntentGateway`/`N1ReadModel` 门面）已派发开发子代理执行；M1 用户门未过不进下一批、不打 `n1-lean-m1`、不 push。
