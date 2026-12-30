# N1 收口 · 降本增效执行计划

> 状态：**2026-12-29 用户已批准方向；S01 已完成（`n1-lean` 分支，最终基线 20 脚本 / 断言 4345 过 / 0 失败 / 全部 pass，证据 `evidence/M0/S01_report.md`），S02 已完成（统一门面 + 最小 adapter；独立契约门禁 `tests/run_n1_contract_tests.gd` 89/0；报告 `evidence/M0/S02_report.md`），**S03 已完成**（`9ff1e53`：粮仓/财政/总览三页接真实只读投影；UI 门禁 `tests/run_lean_m1_ui_tests.gd` 122/0；真实页面截图 22 张；报告 `evidence/M1/S03_report.md`），**S04 已完成**（`0143347`：离线规则脑跑完真实一年 + 年度摘要/时间线；门禁 `tests/run_n1_offline_year_tests.gd` 112/0；报告 `evidence/M1/S04_report.md`）；**M1 用户门已于 2026-12-29 通过（用户「M1验收通过，进入M2」，标签 n1-lean-m1→890bba4，记录 evidence/M1/user_acceptance.md）；M2 批 S05–S08 已全部完成并通过 M2 用户门验收（2026-12-30，记录 evidence/M2/user_acceptance.md，标签 n1-lean-m2 已打）：S05（0952de9，最小官员+执行力效果，tests/run_n1_officials_tests.gd 83/0，模块宿主契约 tests/run_n1_module_host_tests.gd 41/0）、S08（0458aec，最小预算+欠项+预备费，tests/run_n1_budget_tests.gd 88/0）、S06（aeacce9，最小 AI 国君+回执/纪要/离线兜底，tests/run_n1_ai_tests.gd 79/0，mock/脚本化；2026-12-30 返修：多轮工具回灌+payload 字段契约+漏填 client_key 自动补齐，tests/run_n1_ai_tests.gd 112/0，真实 LM Studio 12/12）、S07（a0b0e5b，最小天意闭环+因果时间线，tests/run_n1_destiny_tests.gd 142/0）；M2 全量接线门禁 tests/run_n1_m2_full_wiring_tests.gd 40/0、M2 集成门禁 tests/run_n1_m2_integration_tests.gd 79/0（证据 evidence/M2/integration_m2_full.md、evidence/M2/S07_report.md）；真实 LM Studio 2026-12-30 返修后实测通过 12/12（`qwen3vl-4b-instruct`，证据 `../N1_收口_降本增效/evidence/M2/live_lmstudio_2026-12-30.md`）；M2 用户门于 2026-12-30 验收通过（记录 evidence/M2/user_acceptance.md，标签 n1-lean-m2 已打），用户确定先做 M3（S09 ∥ S10 → S11）**。** 本目录是原始建议与步骤细则/契约全文；**执行版计划已整理到 `../中期自检调整/`（`README` + `00`–`02`），冲突时以该目录为准**（`../中期自检调整/README.md`）。
> **状态/下一步（2026-12-30）：M3（S09→S10→S11）开发与测试已完成，已验收并发布（commit `6900663`，标签 `n1-lean-m3`，合并 `main` 并推送 origin）；S11 三年门禁 `passed=180 failed=0 total=180`（exit 0，墙钟约 1186s）；用户裁决接受现状不优化、真实 LM Studio 12/12**——未达项与披露见文末「M3 收口状态」。设计文档包见 [M3/](M3/00_M3范围与任务板.md)（`M3/00_M3范围与任务板.md` 范围与任务板、`M3/01` S09 仓廪工程接口、`M3/02` S10 粮价官市接口、`M3/03` 接线与只读投影变更、`M3/04` 测试矩阵与验收清单；任务板 `D:\AI做游戏\TASKS.md`）。
> 批准要点：先做窄竖切；W4-03/W4-06 延后；W5/W6/W7 只做最小闭环；复用 v0.2 的模型适配、托梦与离线规则脑经验。
> 本目录是 **N1 收口阶段的执行权威**。它与既有 W2/W3/W4 完整版设计冲突时，**在执行范围内以本目录的 N1-min 边界为准**；完整版设计保留为 N2/N3 backlog，不删除。

## 先看哪篇

| 文档 | 用途 | 谁先读 |
|---|---|---|
| [`00_批准范围与总原则.md`](00_批准范围与总原则.md) | 已批准什么、不做什么、验收之门、硬红线 | 所有人 |
| [`01_执行流程_版本控制与测试基线.md`](01_执行流程_版本控制与测试基线.md) | 分支/提交/测试协议/停止条件/交付报告 | 所有人 |
| [`02_统一接口契约.md`](02_统一接口契约.md) | `N1LiveSession`、`N1IntentGateway`、回执、只读投影、快照 | S02、S03、S04、S05、S06、S07、S08–S11 |
| [`03_W4最小范围变更单.md`](03_W4最小范围变更单.md) | W4-02/04/05 的 N1-min 边界；W4-03/06 延后 | S08、S09、S10、S11；S06 的预算/工程/市场意图 |
| [`04_执行任务板.md`](04_执行任务板.md) | 角色、文件所有权、波次/并行、门禁、派单模板 | 主控与各子代理 |
| [`steps/`](steps/) | S01–S11 每个工作包一份独立任务卡 | 对应负责人 |
| [`M3/00_M3范围与任务板.md`](M3/00_M3范围与任务板.md) | M3（S09–S11）设计文档包：范围/任务板、S09/S10 可执行接口契约、接线与只读投影变更、测试矩阵与验收清单（配套 `D:\AI做游戏\TASKS.md`） | W1/W2/T1/T2/T3/D0 与主控 |
| [`evidence/M3/S11_report.md`](evidence/M3/S11_report.md) | M3 验收报告（S09/S10 见同目录 `S09_report.md`、`S10_report.md`）；机器结果汇编见 [`evidence/M3/S11/RESULTS.md`](evidence/M3/S11/RESULTS.md) | 主控、用户验收 |
| [`backlog_after_lean.md`](backlog_after_lean.md) | 收口后候选事项清单（性能、UI 截图/人工目视、真实 LM Studio、W4 后续、W5/W6/W7 等；候选、待用户裁决/排期） | 主控、用户 |

## 工作包与门

| 阶段 | 步骤 | 产出 | 预计工作日 | 门 |
|---|---|---|---|---|
| 准备 | [S01](steps/S01_基线固定与快测.md) | 分支、基线测试脚本、基线证据 | 0.5 | M0 基线 |
| 第 1 批（M1 窄竖切） | [S02](steps/S02_统一门面与接口.md) → [S04](steps/S04_离线一年闭环.md) → [S03](steps/S03_真实投影三页.md) | 统一门面/只读投影；离线脑跑真规则一年；粮仓/财政/地图/总览实况 + “看下一年”按钮 | 3–5 | **M1 用户试玩** |
| 第 2 批（M2 最小闭环） | [S05](steps/S05_最小官员系统.md)（可与第1批并行） + [S08](steps/S08_最小预算.md) → [S06](steps/S06_最小AI国君.md) + [S07](steps/S07_最小天意闭环.md) | 6–8 官/5 职任免与月报；最小预算；LM Studio 国君季度议政；占卜/托梦/封存/批注/纪要与回执 | 4–6 | **M2 用户试玩** |
| 第 3 批（M3 收口） | [S09](steps/S09_最小仓廪工程.md) → [S10](steps/S10_最小粮价与官市.md) → [S11](steps/S11_三年集成与收口.md) | 仓廪工程；粮价+官买/平粜；三年三脑回归；页面/证据/收口 | 4–6 | **M3 用户验收** |

预计合计 **12–18 个工作日**（不含等待外部反馈）；若按用户前一轮时间盒，先看 M1：3–5 个工作日必须能让用户看到真实规则的一年竖切并给反馈。

## 立即给执行者的最短指令

1. 主控先读 `00`、`01`、`04`，执行 S01（[任务卡](steps/S01_基线固定与快测.md)）。
2. S01 后启动 S02；S02 完成后启动 S04，S04 完成后做 S03；S05 可在 S02 后另开不重叠子代理并行。
3. S03/S04 与独立 QA 完成后，**停在 M1 等用户试玩**；用户未说“继续”前不进入 S06–S10。
4. 每个包只做本任务卡范围；发现必须新增依赖/改契约，先停，写入 `evidence/<门>/blockers.md` 报主控。

## M3 收口状态（2026-12-30，已验收并发布：commit `6900663`，标签 `n1-lean-m3`，合并 `main` 并推送 origin）

- **任务状态**：S09 仓廪工程（D0→W1→T1→F1→A1）完成，`tests/run_n1_works_tests.gd` **429/0**；S10 粮价官市（W2→T2→F2→A2）完成，`tests/run_n1_market_tests.gd` **495/0**；S11 三年集成与收口（T3→F3→T4→D2→A3）技术门禁全过：`N1-THREE-YEAR RESULT passed=180 failed=0 total=180`、`N1-S11 RESULT passed=180 failed=0 total=180`，exit 0，wall_ms=1185500（约 1186s，A3 复核运行）。**A3 总验收（lead）已完成**：独立复跑三年门禁 + `run_lean_smoke` 26/0、`run_w4_01_tests` 621/0、`run_n1_works_tests` 429/0、`run_n1_market_tests` 495/0 全 exit 0，diff 无越界，`S11_report.md` 定稿；M3 用户门已于 2026-12-30 通过（接受现状不优化、真实 LM Studio 12/12），已提交 `6900663`、轻量标签 `n1-lean-m3`→`6900663`、合并 `main`、推送 origin。
- **证据入口**：[`evidence/M3/S11_report.md`](evidence/M3/S11_report.md)（报告）、[`evidence/M3/S11/RESULTS.md`](evidence/M3/S11/RESULTS.md)（机器结果）、[`evidence/M3/S11/three_year.log`](evidence/M3/S11/three_year.log)（180 条 PASS 全文）、[`evidence/M3/S11/perf.txt`](evidence/M3/S11/perf.txt)（性能）、[`evidence/M3/S11/hash.txt`](evidence/M3/S11/hash.txt)（快照哈希）、[`evidence/M3/S11/F3_fix_summary.md`](evidence/M3/S11/F3_fix_summary.md)（F3 修复）、[`evidence/M3/S09_report.md`](evidence/M3/S09_report.md)、[`evidence/M3/S10_report.md`](evidence/M3/S10_report.md)。
- **F3 修复**：`godot/scripts/economy/w4_session.gd`（`create_w4` L115–122）与 `godot/scripts/w5/w5_min_session.gd` 归一化 Godot JSON float 数值整数；`tables_hash` 变化属预期。快照 sha256：seed42 `b30aa90c0b502d06f134ab86212241094ba421c86c852901d4d574efc26440fb`、seed7 `4905559220112d282e876a2741b95c55e0a8d8f2c1d4f3da98ceead9186e6815`、seed2025 `ffeca2f1549086101a855ba8d48715a6fdcbb8dbcd5b1842062fdae7c0396d04`。
- **未达项（用户已裁决接受现状、不做性能优化）**：性能未达 S11 卡建议目标 30s——实测 `run_day` 累计 194811ms（avg 180.38ms/日，max 6274ms @-768/12/29），两条性能断言经 lead 按 S11 卡 §6 口径裁定为记录项（断言计数 180 不变），用户已裁决接受现状、不进行性能优化（BL-01/BL-02 留 backlog）；总墙钟约 1186s 仅记录。
- **披露项**：初始夹具两处 `initial_treasury_grain_he=3000`（合法夹具，不改 data）；回归矩阵 32/33（`run_n1_offline_year_tests` 在采集器内超时 exit -1，单独重跑 112/0/112、exit 0、约 57s）；读档续跑切点 720 日（建议 540）；headless 环境无页面截图（≥6 页 1280×720）与人工目视；真实 LM Studio 已于 M3 用户门时点验证 12/12（`qwen3vl-4b-instruct`，elapsed_ms=4833，日志 `evidence/M3/live_lmstudio_2026-12-30.log`；三年主链仍走离线/mock）；范围外未做：W2-03/W4-03/W4-06、完整 W5/W6/W7、地图新层、正式美术、生产链、外交/军事/礼制深度。
- **后续候选**：[`backlog_after_lean.md`](backlog_after_lean.md)。
