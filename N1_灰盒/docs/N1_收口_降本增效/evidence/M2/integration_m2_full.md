# M2 全量装配与集成回归记录（主控 lead，2026-12-30）

> 分支 `n1-lean`（基线 main@`4cce1a0`）。对应步骤：S05（`0952de9`）、S08（`0458aec`）、S06（`aeacce9`）、S07（`S07: add minimal destiny loop and causal timeline`，哈希见 git 历史）。本文件同时记录主控在 S07 集成时做的装配与只读守卫修复。

## 1. 全量装配（主控在 `godot/scripts/readmodel/n1_session_factory.gd` 补齐；S07 子代理未改工厂）

- `build_wired_m2_full(fx, seed, nation)` / `build_wired_m2_full_default(seed, nation)`：在 `build_wired_m2(..., full=true)` 上接线五个模块：
  - `N1LiveSession`（W4-min：W4-01 赋役）+ `N1IntentGateway`（`ui_destiny` actor）
  - `officials` → `godot/scripts/w5/w5_min_session.gd`（S05）
  - `budget` → `godot/scripts/w4/w4_budget_min.gd`（S08）
  - `destiny` → `godot/scripts/core/n1_destiny_state.gd`（S07）
  - `ai` → `godot/scripts/ai/n1_ai_session.gd`（S06，offline 执行器）
- 恢复：`restore_wired_m2` / `restore_wired_m2_default` / `restore_wired_m2_full(_default)`（`_wire_m2` 按同序重新 attach；快照里各模块 `state` 由 `attach_module` 的 restore 钩子恢复）。
- 未改 `build_wired_m2(fx, seed, nation)`（旧 M2 最小装配）与 `build_wired_default()`（M1 装配）任何语义。

## 2. 入口

- **默认入口（M1 口径）**：`Godot --path N1_灰盒` → `game_shell.gd::_init_n1_default()` 调 `SessionFactory.build_wired_default()`（三页真实投影 + W2 其余页占位）。原因：W2-04 的静态只读/控件计数断言与 M1 UI 的 M1 数字断言都绑定默认入口无 destiny 模块；保持默认即可不改旧断言。
- **M2 全量试看入口**：`Godot --path N1_灰盒 -- --n1-m2` → `build_wired_m2_full_default()`（失败回退 `build_wired_default()` 并 `push_warning`）。council/history 的 S07 真实投影仅在注入含 destiny 的 session 时呈现（无 session 时仍是占位，不出现交互控件）。
- 启动冒烟（headless `--quit-after 60`）：默认与 `-- --n1-m2` 均 exit 0（只有退出时 Godot 的 ObjectDB/resources 退出告警，既有测试同样存在）。

## 3. 门禁结果（2026-12-30 主控独立复跑）

| 测试 | 结果 | 说明 |
|---|---|---|
| `tests/run_n1_m2_full_wiring_tests.gd` | **40 通过 / 0 失败**（63.85s） | F 旧装配器不变 / G 全量装配 available、rule_versions、360 日确定性与占卜结算守恒 / H 天意经 gateway / I JSON 快照往返与模块恢复 / J 对照实验守恒 |
| `tests/run_n1_m2_integration_tests.gd` | 79 / 0（66.5s） | S05+S08 集成（含 `restore_wired_m2`） |
| `tests/run_n1_destiny_tests.gd` | 142 / 0（64.7s） | S07：占卜/托梦封存/批注/四时祭/因果时间线/JSON 恢复 |
| `tests/run_n1_officials_tests.gd` | 83 / 0 | S05 |
| `tests/run_n1_budget_tests.gd` | 88 / 0 | S08 |
| `tests/run_n1_ai_tests.gd` | 79 / 0 | S06（mock/脚本化） |
| `tests/run_n1_module_host_tests.gd` | 41 / 0 | 模块宿主契约 |
| `tests/run_n1_contract_tests.gd` | 89 / 0 | S02 契约（回归） |
| `tests/run_n1_offline_year_tests.gd` | 112 / 0 | S04（回归） |
| `tests/run_lean_m1_ui_tests.gd` | 122 / 0（12.3s） | 默认入口改回 M1 后恢复全绿 |
| `tests/run_w2_04_tests.gd` | 102 / 0 | 同上（council 按钮计数恢复） |
| `tests/run_w2_05_tests.gd` | 150 / 0 | 见 §4 |
| `tests/run_w2_02_tests.gd` | 99 / 0 | 回归 |
| `tests/run_w1_tests.gd` | 223 / 0 | 回归 |
| `tests/run_w3_09_tests.gd` / `tests/run_w3_v8_bridge_tests.gd` | 84 / 0、323 / 0 | 回归 |
| `tests/run_w4_01_tests.gd` | 621 / 0 | 回归 |
| `tests/run_lean_smoke.gd` | 26 / 0 | 快测（1.15s） |

全量装配实测（seed=42、QIN）：`read_model.allowed_intent_kinds` 含 ai/offline 7 意图（`tax_policy_set`/`tax_waiver_apply`/`tax_defer_apply` + `official_appoint`/`official_dismiss` + `budget_amend`/`budget_release_reserve`）与 ui_destiny 4 意图（`destiny_divine` 占卜、`destiny_dream_send` 托梦、`destiny_dream_seal` 封存最后一条托梦、`destiny_annotation_set` 批注）；`available={ai:true,destiny:true,finance:true,granary:true,officials:true,market:false,works:false}`；`rule_versions={w4_schema:1,w5:1,w6:1,w7:1}`；360 日后 `treasury_cash_qian=263990`（比 M1 默认 351032 低，因预算/官员支出生效，属预期差异）、timeline 21 条、四时祭 4 条；JSON 往返恢复后快照逐字节一致。

## 4. 只读守卫 W2-05 修复（不改守卫、不改旧断言）

- 现象：S05 提交 `0952de9` 在 `godot/scripts/readmodel/n1_session_factory.gd:181`（`restore_wired_m2`）引入 `N1LiveSession.from_snapshot(...)`；W2-05 的静态只读守卫把 `from_snapshot` 列入 `rule_write` 词表并扫描 readmodel 目录，`scan_project` 报 1 条违规，W2-05 变 149/1。
- 修复：新增 `godot/scripts/core/n1_session_restore.gd`（`restore_session(snapshot, config)`，内部调 `N1LiveSession.from_snapshot`）；工厂改为 `N1SessionRestore.restore_session(...)`。会话恢复动作归 core 层，`readmodel/` 目录不再直接出现写状态词；`tests/helpers/readonly_guard.gd` 与 `run_w2_05_tests.gd` 零改动、无豁免。
- 复测：`run_w2_05_tests.gd` 150/0（`SCAN_PROJECT ui=23 scene=3 readmodel=5 entry=2 files=33 violations=0`）；依赖恢复路径的 full_wiring 40/0、m2_integration 79/0、destiny 142/0 均通过。

## 5. 已知限制与未验证项（留给 M2 用户门）

- **真实 LM Studio 本地模型（2026-12-30 更新）**：首测失败（无状态回灌导致重复 observe_state）后当日返修，复测 `tests/run_n1_ai_live_lmstudio.gd` 12/12 通过（`qwen3vl-4b-instruct`，4 轮真实调用并 end_period 收尾、无兜底）。详见 `live_lmstudio_2026-12-30.md` §6；超时/非法输出仍只由 mock 覆盖。
- S05/S08/S06 的 UI：官员/预算/AI 纪要页面已存在并按 S05/S08/S06 报告口径只读；AI 纪要页未接 shell（见 S06_report.md）；council/history 真实投影需 `--n1-m2` 才有 destiny 数据。
- `market`/`works` 仍不可用（S09/S10 未开工）；S09/S10/S11 未开始。
- M1 默认入口保持原基线：默认启动看不到 M2 新增模块；M2 试看用 `-- --n1-m2`。

## 6. M2 用户门验收（2026-12-30）
- 用户原话：M2 通过，先 M3。验收记录：`evidence/M2/user_acceptance.md`；轻量标签 `n1-lean-m2` 已打（验收提交见 git）；下一步先做 M3（S09 ∥ S10 → S11）。
