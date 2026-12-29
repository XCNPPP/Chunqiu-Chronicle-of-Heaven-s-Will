# N1 中期自检调整 · 调整后的开发计划

> 状态（2026-12-29）：**本目录是 N1 收口阶段的执行版计划，已生效。** 依据用户指示，按 `../N1_收口_降本增效/` 的建议，结合仓库实况（路径、基线、已完成项）把开发计划整理为可执行版本。
>
> 执行进度（2026-12-29）：**S01 已完成**（分支 `n1-lean`，提交 `7362e93 S01: freeze lean baseline and fast test entry` + 夹具哈希修复 `fix(w2): align fixture SHA-256 with canonical LF bytes`；基线见 `../N1_收口_降本增效/evidence/M0/S01_report.md`，最终复测 20 个测试脚本 / 断言 4345 通过 / 0 失败（全部 pass，281.77s；修复前 4342/3 留档）；快测 `tests/run_lean_smoke.gd` 26/0，实测 1.05s）。**S02 已完成**（统一门面 `N1LiveSession`/`N1IntentGateway`/`N1ReadModel` + `W4MinSession` 最小 adapter；独立契约门禁 `tests/run_n1_contract_tests.gd` 89/89 通过；报告 `../N1_收口_降本增效/evidence/M0/S02_report.md`；回归 smoke 26/0、W4-01 621/0、W1 223/0、W2-02 99/0）；S03 已完成（`9ff1e53`，三页真实只读投影，UI 门禁 `tests/run_lean_m1_ui_tests.gd` 122/0，截图 22 张，报告 `../N1_收口_降本增效/evidence/M1/S03_report.md`）、S04 已完成（`0143347`，离线规则脑真实一年 + 摘要/时间线，门禁 `tests/run_n1_offline_year_tests.gd` 112/0，报告 `../N1_收口_降本增效/evidence/M1/S04_report.md`）；**M1 用户门已于 2026-12-29 通过（用户「M1验收通过，进入M2」，标签 n1-lean-m1→890bba4，记录 evidence/M1/user_acceptance.md）；M2 批 S05–S08 已全部完成并通过 M2 用户门验收（2026-12-30，记录 ../N1_收口_降本增效/evidence/M2/user_acceptance.md，标签 n1-lean-m2 已打）：S05（0952de9，最小官员+执行力效果，tests/run_n1_officials_tests.gd 83/0，模块宿主契约 tests/run_n1_module_host_tests.gd 41/0）、S08（0458aec，最小预算+欠项+预备费，tests/run_n1_budget_tests.gd 88/0）、S06（aeacce9，最小 AI 国君+回执/纪要/离线兜底，tests/run_n1_ai_tests.gd 79/0，mock/脚本化；2026-12-30 返修：多轮工具回灌+payload 字段契约+漏填 client_key 自动补齐，tests/run_n1_ai_tests.gd 112/0，真实 LM Studio 12/12）、S07（a0b0e5b，最小天意闭环+因果时间线，tests/run_n1_destiny_tests.gd 142/0）；M2 全量接线门禁 tests/run_n1_m2_full_wiring_tests.gd 40/0、M2 集成门禁 tests/run_n1_m2_integration_tests.gd 79/0（证据 evidence/M2/integration_m2_full.md、evidence/M2/S07_report.md）；真实 LM Studio 2026-12-30 返修后实测通过 12/12（`qwen3vl-4b-instruct`，证据 `../N1_收口_降本增效/evidence/M2/live_lmstudio_2026-12-30.md`）；**M2 用户门于 2026-12-30 验收通过（记录 `../N1_收口_降本增效/evidence/M2/user_acceptance.md`，标签 `n1-lean-m2` 已打），用户确定先做 M3（S09 ∥ S10 → S11）**。

## 执行权威顺序（冲突时从高到低）

1. 本目录 `01_调整后开发计划.md`、`02_文档秩序与路径规范.md`；
2. `../N1_收口_降本增效/`（详细步骤卡、契约全文 `02_统一接口契约.md`、W4 裁剪 `03_W4最小范围变更单.md`、任务板 `04_执行任务板.md`）；
3. `../W4_经济核心B_财政工料工程市场/`（完整版设计，仅 N2/N3 backlog）；
4. 历史验收报告与证据（只读，不改写）。

## 先看哪篇

| 文档 | 用途 |
|---|---|
| [`00_中期自检结论与调整清单.md`](00_中期自检结论与调整清单.md) | 自检事实基线、发现的问题与处理结果、调整决策 D1–D7、不变项 |
| [`01_调整后开发计划.md`](01_调整后开发计划.md) | 调整后的里程碑/批次/步骤/门禁/开工前检查表/停条件 |
| [`02_文档秩序与路径规范.md`](02_文档秩序与路径规范.md) | docs 目录地图、命名/状态/权威/归档规则、实际路径白名单、链接检查方法 |

## 与 `N1_收口_降本增效/` 的关系

- 方向、范围、步骤数、时间盒量级、用户门（M1/M2/M3）**不变**；收口目录的 11 张步骤卡与 4 份契约/流程文档继续作为执行细则使用。
- 已对收口目录做的机械校正（路径、链接、过时 API 名、提交主题、契约数字口径）已原地落盘，见 `00` 的表格。
- 执行证据目录仍统一为 `docs/N1_收口_降本增效/evidence/`（`M0`–`M3`，每步 `Sxx_report.md`），不迁址以免断链。
- 本目录只登记**调整点**，不重复全文。

## 下一步

M1（2026-12-29）、M2（2026-12-30）用户门均已通过；M2 批 S05、S08、S06、S07 已全部提交，M2 全量接线与集成门禁通过（40/0、79/0，证据 `../N1_收口_降本增效/evidence/M2/integration_m2_full.md`），真实 LM Studio 2026-12-30 返修后实测通过 12/12（`qwen3vl-4b-instruct`，证据 `../N1_收口_降本增效/evidence/M2/live_lmstudio_2026-12-30.md`）。**下一步先做 M3**：S09（最小仓廪工程）∥ S10（最小粮价与官市）→ S11（三年集成与收口）；M3 通过前不做玩家入口与打包。
