# S07 最小天意闭环 — 交付报告

- 执行者：dev-s07（子代理；按要求未执行任何 git 命令；未提交）
- 分支/基线：`n1-lean` @ `aeacce9`（S06 已提交）
- 权威卡：`docs/N1_收口_降本增效/steps/S07_最小天意闭环.md`
- 截图与日志目录：`docs/N1_收口_降本增效/evidence/M2/S07/`（`logs/` 为各回归测试的 stdout/stderr 落盘）
- 日期采样：2026-12-30（Asia/Shanghai）

---

## 1. 目标

按 S07 卡交付 W7「天意闭环」的最小实现：

1. 天意状态/规则模块 `n1_destiny_state.gd`：年度占卜（四方向 1..5 档、总点数 ≤15、本年一次、加成 0/5/10/15/20%）、托梦密谈（≤200 字，不改钱粮、不当命令）、封存最后一条天意密谈（带入 S06 国君事实简报）、批注（target_kind ∈ {quarter_minutes, receipt, divine_forecast}、mood ∈ {-1,0,+1}、comment ≤140 字）、确定性 `system/rule` 四时祭祀（季末一次、幂等、0 成本）、岁末成长修正（真实影响规则且守恒留痕）。
2. UI：`council`（国策与议政）页承接天意交互面板，`history`（国史/秘录）页承接因果时间线 / 预测对账 / 四祭纪要 / 批注账本 / 纪要引用；所有写入只经 Gateway（actor 固定 `ui_destiny`）；提交代码放在独立控制器，`game_shell.gd` 源码不含 `gateway.submit` / `w4_request(`。
3. 测试 `run_n1_destiny_tests.gd`、截图 `capture_lean_s07.gd`、本报告；所有既有回归保持绿。

---

## 2. 文件清单（真实行数，`(Get-Content path).Count`）

### 新增
| 文件 | 行数 | 说明 |
|---|---|---|
| `godot/scripts/core/n1_destiny_state.gd` | 1277 | 天意模块：意图 handlers/specs、托梦状态机、批注、四祭、岁末结算、快照/恢复、ReadModel 片段、时间线/头条片段 |
| `godot/scripts/w4/w4_destiny_effect.gd` | 148 | W4 扩展 `destiny.growth_apply`：征收损耗池 → 国库/民户守恒划转入口（经 `W4Session.w4_ext` 写 journal，可重演） |
| `godot/scripts/ui/pages/destiny_page.gd` | 439 | 天意页面（`council` 页的真实实现）：占卜 / 托梦密谈 / 批注 / 四祭 / 纪要引用；未挂模块时为 W2-04 占位结构 |
| `godot/scripts/ui/pages/chronicle_page.gd` | 195 | 国史/秘录页面（`history` 页的真实实现）：因果时间线、占卜预测 vs 岁末实际、四祭纪要、批注账本、纪要引用 |
| `godot/scripts/ui/destiny_ui_controller.gd` | 94 | 天意 UI → Gateway 的唯一提交入口（独立于 shell） |
| `tests/run_n1_destiny_tests.gd` | 907 | S07 测试：142 断言 |
| `tests/capture_lean_s07.gd` | 232 | S07 截图脚本（windowed 1280×720） |
| `docs/N1_收口_降本增效/evidence/M2/S07/*.png` | 14 张 | 见 §5 |

### 修改（最小接线）
| 文件 | 行数（改后） | 改动 |
|---|---|---|
| `godot/scripts/readmodel/n1_read_model.gd` | 261（原 208） | 合并模块 `timeline_extra` 并按 `days_elapsed` 非递减稳定排序；按 `request_id` 回填成功回执的 `receipt_id`；合并 `headline_extra`；保留 `rule_versions.w7 = 1`（当 destiny 模块 available）与 `modules.destiny` |
| `godot/scripts/ai/n1_ai_prompt.gd` | 177（原 146） | `build_state_text(rm)`：当 `rm.destiny.available` 追加「本年天意加成 / 封存天意末句（只动心不增数）/ 近期天意批注」；未接入时输出不变 |
| `godot/scripts/ai/n1_ai_brain.gd` | 334 | `READ_SECTIONS` 增加 `"destiny"`（S06 季度决策请求带天意段；未挂 destiny 时无影响） |
| `godot/scripts/economy/w4_session.gd` | 614（原 613） | `W4_EXT_MODULES` 增加 `"destiny": "res://godot/scripts/w4/w4_destiny_effect.gd"`（不改既有 W4 公式/税种请求） |
| `godot/scripts/core/n1_intent_gateway.gd` | 295 | 核对：`ACTORS` 已含 `ui_destiny`；仅文案/极小改动（完整差异以 `git diff` 为准） |
| `godot/scripts/ui/pages/council_page.gd` | 4（原 34） | 薄子类：`extends "res://godot/scripts/ui/pages/destiny_page.gd"`，保留 W2-04 占位钩子（继承） |
| `godot/scripts/ui/pages/history_page.gd` | 4（原 34） | 薄子类：`extends "res://godot/scripts/ui/pages/chronicle_page.gd"` |
| `godot/scripts/ui/shell/game_shell.gd` | 896（原 844） | 只读接线：`_probe_destiny_available()`（`read_model(["destiny"])` 探测）+ `_apply_n1_to_pages` 在 `_n1_destiny_ok` 时调 `council/history` 的 `set_n1_runtime(session)` 并覆盖 `DESTINY_PAGE_SUMMARIES` 摘要。无 `gateway.submit` / `w4_request(`；默认装配仍 `SessionFactory.build_wired_default()`（未改） |
| `tests/mock_openai.py` | 212 | 新增 `dream` 场景（国君托梦回应固定文本 `MOCK_DREAM_REPLY`）；`error500` 场景复用于回退测试 |

未改：`n1_session_factory.gd`、`n1_live_session.gd`、`n1_ai_session.gd`、`n1_llm_protocol.gd`、`n1_offline_brain.gd`、任何 W3/W4 冻结公式文件、任何旧测试文件与断言。

---

## 3. 设计

### 3.1 模块契约与装配
- `n1_destiny_state.gd` 模块挂名 `"destiny"`：`create(session) -> {ok, module}`；实现 `handlers() / intent_specs() / snapshot_state() / restore_state(state) -> {ok, message} / on_day(session) -> {ok} / read_model_fragment(sections) -> {"destiny": {...}, "timeline_extra": [...], "headline_extra": {...}}`。
- 写入只走 `handlers()`（经 Gateway `gateway.submit(actor, {request_id, kind, payload})`，schema 校验 + 幂等）；系统事件只走 `session.record_rule_receipt(...)`。handler 内不写 W3/W4/W5/W6/W7 等其他模块状态（见 §3.5 的唯一 W4 出口）。
- 装配顺序（测试/截图脚本自装）：`session.attach_module("destiny", mod)` → `session.attach_handlers(mod.handlers(), mod.intent_specs())` → `N1IntentGateway.create(session)`。factory 未改（待 lead 接线，见 §8）。

### 3.2 意图清单与校验（只挂 actor `ui_destiny`；spec 的 actor 数组仅 `["ui_destiny"]`；`additionalProperties:false`）

| kind | payload | 语义校验与拒绝码 |
|---|---|---|
| `destiny_divine` | `{year:int, military, diplomacy, economy, education}`（各 1..5） | `year` 必须等于当前年度（`DIVINE_YEAR_MISMATCH`）；本年已占卜 `ALREADY_DIVINED`；非整数/越界档位 `DIVINE_TIER_INVALID`；总点数 <1 `DIVINE_POINTS_INVALID`；>15 `DIVINE_POINTS_EXCEEDED`。触发时机：**本年内尚未占卜的任何一天**（年份必须等于当前年度；跨年后为下一年度重新占卜，不可补占上一年）。15 点不必用完、不结转。档位→加成：凶=1(0%)、不吉=2(+5%)、小吉=3(+10%)、中吉=4(+15%)、大吉=5(+20%)；存 `modifiers`（bp）与 `total_bonus_bp`；生成 `forecast_id = "divine:<year>"`；凶=无加持非诅咒 |
| `destiny_dream_send` | 仅 `{text}` | 非字符串 `DREAM_TEXT_INVALID`；去空白后为空 `DREAM_TEXT_EMPTY`；>200 字 `DREAM_TEXT_TOO_LONG`；前/后财政摘要不等 `DREAM_CHANGED_FISCAL`（防御性）。只记 transcript/ledger/回执，不改钱粮、不当命令 |
| `destiny_dream_seal` | `{year, text}` | 无天意发言 `SEAL_NO_DESTINY_MESSAGE`；年份≠当前年度 `SEAL_YEAR_MISMATCH`；最后一条天意发言已封存 `ALREADY_SEALED`；`text` ≠ 当前最后一条天意密谈原文 `SEAL_NOT_LAST_MESSAGE` |
| `destiny_annotation_set` | `{target_kind, target_id, mood, comment}` | `target_kind` ∉ {quarter_minutes, receipt, divine_forecast} `ANNOTATION_TARGET_KIND_INVALID`；`target_id` 空/过长 `ANNOTATION_TARGET_ID_EMPTY`/`TOO_LONG`；`mood` ∉ {-1,0,+1} `ANNOTATION_MOOD_INVALID`（-1 不悦 / 0 平 / +1 嘉许）；comment >140 字 `ANNOTATION_COMMENT_TOO_LONG`；目标不存在 `ANNOTATION_TARGET_NOT_FOUND`（目标来自真实纪要 `qm:<year>-<month>`、真实回执 `rcpt-*`、真实占卜预测 `divine:<year>`） |

其他拒绝码：`ACTOR_FORBIDDEN`（非 `ui_destiny` 提交天意意图，handler 层再校验一次；gateway 层其他 actor 因 catalog 无 spec 被拒）、gateway 的 `INVALID_PAYLOAD`。`mood` 文档化：`-1=不悦 / 0=平 / +1=嘉许`（标签见 `rules.mood_labels`）。一切成功/拒绝写入均留 gateway 回执（`receipts_view()` / ReadModel.timeline）。

### 3.3 托梦状态机与国君回应
- `destiny_dream_send`：若 transcript 为空先由规则补一条 `king` 开场句；随后追加 `destiny`（玩家文本，`source="destiny_message"`）；再由规则状态机生成一条 `king` 回应。可反复发送，直到封存；封存后再次发送会开启新一段天意发言（可再次封存）。
- 国君回应实现：模块提供 `set_reply_protocol(proto, tag)` / `reply_mode()`。已注入协议时经 **S06 的 `N1LLMProtocol`**（`request(messages, tools=[])`）调用，来源标 `llm:<tag>`（mock 测试为 `llm:mock`），`llm_calls` 计数；未注入协议 → 确定性规则占位（`rule_fallback`，从 `KING_FALLBACK_REPLIES` 按 seed/回合/文本长度确定性选取，不随机、不联网），来源标 `rule_fallback`，`llm_calls=0`（不假装 LLM）。协议报错（mock `error500`）→ 回退 `rule_fallback`，如实记录 `fallback_replies` 与 `last_llm_error`。
- transcript 每条含 `seq/speaker(king|destiny)/text/year/month/day/tick/source/request_id/llm_calls`；投影 `destiny.dreams.turns` 带 `speaker_label`（国君/天意）、`source_label`、`can_seal`、`sealed`、`sealed_active`、`last_destiny_text`、`llm_calls`、`fallback_replies`、`last_llm_source`、`last_llm_error`。

### 3.4 四时祭祀（确定性 `system/rule`）
- 模块 `on_day(session)` 在季末（`day==30` 且 month ∈ {3,6,9,12}；M1 历法每月 30 天）生成祭辞/纪要：春祈/夏雩/秋尝/冬烝；同 `(year, month)` 不重入（`_has_rite`，快照含 `rites`，读档/重放不重复）。
- 文本：`【春祈】-770 年 3 月季末，司祭祷于社稷：「…」本年占卜已记：加成合计 50%（岁末结算，不在此扣资源）。不扣资源（0 成本风味事件，不动 W4/W3 数值）`（未占卜年份显示「本年未占卜：祭辞只记时令，无加成。」）。
- 记录：天意账本 `kind="four_rites"`；系统回执 `kind="destiny_four_rites"`（`actor=system`、`source=rule`、`effect {values_changed:false, cost_qian:0, cost_grain_he:0}`）；**成本恒 0（不扣资源）**，未采用 W4 费用口径。

### 3.5 岁末成长修正（真实影响规则）与留痕
- 触发：跨年日 `on_day`（clock = `(Y+1,1,1)`）结算刚结束的年份 `Y = year-1`；仅当 `Y` 有占卜记录且 `Y ∉ _applied_years`（`_applied_years` 入快照，读档不重复结算）。
- 口径：`destiny_growth_v1` — 岁末将 W4 已实扣的「本年累计征收损耗池 `cash_fee_sink_qian`」按四方向加成守恒划转回补：`military/diplomacy/economy → treasury_cash_qian`，`education → private_cash_qian_by_region`（按 region_id 升序均分，余数给靠前区域）。
- 出口：**唯一** W4 写入走 `session.w4_ext("destiny", "growth_apply", {year, parts:[{direction, bp, recipient}]})` → `W4Session.w4_ext` 记 journal（`op=w4_ext`，`from_snapshot_w4` 逐条重演，天然幂等）→ `w4_destiny_effect.apply_ext`：`requested_i = floor(sink_before * bp_i / 10000)`（`sink_before` 为调用开始时的池额）、`amt_i = min(requested_i, remaining)`、`sink -= total`，写 W4 财政账本条目 `kind="destiny_growth_apply"`（含 year/sink_before/sink_after/total_qian/parts 明细）；`w4_ext` 末尾用 `FiscalV1.validate_container` 校验不变量并在失败时回滚 checkpoint。不改 W3 公式、不改 W4 既有税种请求，天意 handler 不直接写 W3/W4 状态。
- 模块留痕：天意账本 `kind="year_settlement"`；系统回执 `kind="destiny_year_settlement"`（`actor=system`、`source=rule`、`effect {values_changed:true, total_bonus_bp, growth_qian, conserving:true}`、`before/after = 财政摘要`、`result.review = {year, forecast_id, total_bonus_bp, growth, ledger_seq}`）。
- 守恒式：`treasury_delta + private_delta == total_qian == sink_before - sink_after`（实测 1944 + 216 = 2160 = 4321 − 2161）。

### 3.6 ReadModel 与因果时间线（`n1_read_model.gd` 最小改；S02/S03/S04 断言兼容）
- `N1ReadModel.build`：把各模块 `read_model_fragment` 的顶层 section 合并（含 `destiny`）；`meta.rule_versions.w7 = 1`（destiny available）；`modules.destiny.available = true`。
- `timeline`：原有「回执 → 条目」逻辑保留；追加合并各模块 `timeline_extra` 后按 `days_elapsed` 非递减稳定排序（不破坏既有条目形状/排序断言）；对模块条目按 `request_id` 回填成功回执的 `receipt_id`。
- 天意 `timeline_extra` 条目（每条含 `tick{year,month,day,days_elapsed}`、`kind`、`source`、`text`、去向/回执引用）：
  - `destiny_divination`（source `destiny_ledger`，对应占卜账本与回执 `destiny_divine`）
  - `destiny_dream_message` / `destiny_king_reply`（source `dream:<来源>`，actor 天意=ui_destiny / 国君=ai(若 llm:*) 或 system；带 `receipt_id` 引用）
  - `destiny_dream_seal`、`destiny_annotation`（`destiny_ledger`）
  - `ai_quarter_minutes`（source `ai_minutes`，`S06 国君纪要 qm:<year>-<month>（…来源…）：事实简报含天意段…`）
  - `destiny_four_rites`（source `system_rule`）
  - `destiny_year_settlement`（source `destiny_rule`，带 growth 文本）
  - 另：gateway 回执本身也会进入 receipts 侧时间线（`destiny_divine`、`destiny_four_rites`、`destiny_year_settlement` 等），因此同一天可出现账本条目 + 回执条目两条互补记录。
- `headline_extra` 合并进 `headline`：`destiny_divined / destiny_divined_year / destiny_bonus_bp_sum / destiny_sealed_year`（按**当前年度**计算；跨年后自然归零/false，历史在 `destiny.history` 与 `destiny.reviews`）。
- 深拷贝：`read_model` 返回副本（测试断言修改返回值不影响再次读取）。
- 时间线覆盖卡要求：`destiny_divination → destiny_dream_message/destiny_king_reply → destiny_dream_seal → ai_quarter_minutes → destiny_four_rites → destiny_year_settlement`（测试断言这些 kind 全部出现）。

### 3.7 天意/批注进入 S06 国君事实简报
- `N1AIPrompt.build_state_text(rm)`：当 `rm` 有 `destiny.available` 时追加（未挂 destiny 时输出逐字不变，保证 S06/M1 回归）：
  - 本年天意加成（四方向档位 + 加成合计 %，如「大吉 +20%」「+50%」）
  - 封存天意末句：`「…」（<year> 年封存 · 只动心不增数）`
  - 近期天意批注（心情/目标/短评）
- `N1AIBrain.READ_SECTIONS` 增加 `"destiny"`，离线/LLM 季度决策请求的 state 文本即可读到天意段；S06 系统提示词工具清单仍只有 4 个 AI 工具，不含 `destiny_*`（测试断言）。
- 天意页从 `session._modules["ai"].read_model_fragment([])` 只读 S06 `public_minutes`（避免 read_model 递归），形成 `ai_minutes_refs` 与时间线引用；批注对象 `quarter_minutes` 的 id 即 `qm:<year>-<month>`。

### 3.8 UI 与写入边界
- 页面：`council_page.gd` → 继承 `destiny_page.gd`（天意面板：年度占卜四方向 `OptionButton`、已分配点数标签、占卜按钮；托梦 `LineEdit`+发出托梦+封存末句；批注 `OptionButton`×2 + `LineEdit` + 记入批注；四时祭祀卡；国君纪要引用卡）；`history_page.gd` → 继承 `chronicle_page.gd`（因果时间线 `天意 + 国君纪要 + 四时祭祀`、占卜预测 vs 岁末实际摘要、四时祭祀纪要、天意批注账本、国君纪要引用）。未挂 destiny 模块时两页保持 W2-04 占位结构（`_ribbon_text` 等继承钩子）。
- 写入：页面所有写操作调 `destiny_ui_controller.gd`（`divine/dream_send/dream_seal/annotation_set`）；控制器 `N1IntentGateway.create(session)` 后 `submit("ui_destiny", {request_id, kind, payload})`；`request_id` 由控制器按 `dst:<seed>:<short_kind>:<该 actor 该 kind 已记录回执数+1>` 确定性生成（不用随机数/墙钟）；重复点击同一动作由网关幂等拦截，规则记录网关实际 request_id。
- `game_shell.gd`：保持 8 页 `PAGE_IDS` 与视觉体系；仅只读探测 + 注入 session（`set_n1_runtime`）+ 覆盖页摘要；源码含 `build_wired_default()` 与 `N1UiReader.project(`，不含 `gateway.submit` / `w4_request(`（M1 UI 122 断言不变全绿）。
- 只读扫描（测试断言）：`destiny_page.gd` 不含 `submit(`/`LineEdit` 以外的禁用编辑 token？——实际设计为页面用 `LineEdit/OptionButton` 做天意操作输入，但**禁止** `Button.new/BaseButton` 构造、`tax_*`/`official_*`/`budget_*` catalog、shell 内提交；`ui_destiny` catalog 仅 4 个 `destiny_*`；其他 actor（offline/ai/system）提交 `destiny_*` 被拒；AI catalog（`N1AIPrompt.build_tools`）不含 `destiny_*`。
- 读档/重复渲染稳定：`set_page_data` / `set_n1_runtime` 清理重建，不重复追加控件。

### 3.9 快照/恢复
- `snapshot_state()`：`{schema_version, divinations, dream_turns, dream_seq, sealed, annotations, annotation_seq, ledger, sequence, rites, applied_years, reviews}`（深拷贝）。
- `restore_state(state)`：逐字段深拷贝并 `int()` 归一（JSON 往返后整值 float → int：`total_bonus_bp/tiers/dream_seq/sequence/ledger_seq/points/year/month/day` 等）；读档不重复占卜（已有该年记录 → `ALREADY_DIVINED`）、四祭不重入（`_rites`）、封存保持、结算不重复（`_applied_years`）、`dream_turns` 不变。
- JSON 快照经 `session.snapshot()` → `JSON.stringify/parse_string` → 恢复后状态一致（测试断言）。

---

## 4. 测试命令与结果（本轮真实运行）

统一命令（`$godot` = `D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`，`$n1` = `D:\AI做游戏\春秋战略游戏\N1_灰盒`）：

```
& $godot --headless --path $n1 --script res://tests/<name>.gd
```

回归脚本：逐个 `Start-Process ... -RedirectStandardOutput <S07/logs>/<name>.out.txt -RedirectStandardError <S07/logs>/<name>.err.txt`，全部 `SCRIPT ERROR` 扫描为空（除引擎退出资源清理提示）。

| 测试 | 结果（本轮实际输出） | 耗时 | 证据 |
|---|---|---|---|
| `run_n1_destiny_tests.gd`（新） | `RESULT n1_destiny_tests pass=142 fail=0 total=142`（exit=0） | ~41s（offline diff `elapsed_ms=41028`） | `S07/logs/run_n1_destiny_tests.out.txt` |
| `run_n1_ai_tests.gd` | `RESULT n1_ai_tests pass=79 fail=0 total=79` | 38.2s | `S07/logs/run_n1_ai_tests.out.txt` |
| `run_n1_m2_integration_tests.gd` | `N1-M2 INTEGRATION RESULT passed=79 failed=0 total=79` | 77.6s | `S07/logs/run_n1_m2_integration_tests.out.txt` |
| `run_n1_offline_year_tests.gd` | `RESULT n1_offline_year_tests pass=112 fail=0 total=112` | 55.4s | `S07/logs/run_n1_offline_year_tests.out.txt` |
| `run_n1_contract_tests.gd` | `N1-CONTRACT RESULT passed=89 failed=0 total=89` | 1.8s | `S07/logs/run_n1_contract_tests.out.txt` |
| `run_lean_smoke.gd` | `LEAN-SMOKE RESULT passed=26 failed=0 total=26` | 1.1s | `S07/logs/run_lean_smoke.out.txt` |
| `run_w4_01_tests.gd` | `W4-01 RESULT passed=621 failed=0 total=621` | 17.1s | `S07/logs/run_w4_01_tests.out.txt` |
| `run_n1_officials_tests.gd` | `N1-OFFICIALS RESULT passed=83 failed=0 total=83` | 9.7s | `S07/logs/run_n1_officials_tests.out.txt` |
| `run_n1_budget_tests.gd` | `N1-BUDGET RESULT passed=88 failed=0 total=88` | 32.0s | `S07/logs/run_n1_budget_tests.out.txt` |
| `run_n1_module_host_tests.gd` | `N1-MODULE-HOST RESULT passed=41 failed=0 total=41` | 1.6s | `S07/logs/run_n1_module_host_tests.out.txt` |
| `run_lean_m1_ui_tests.gd` | `LEAN-M1-UI RESULT passed=122 failed=0 total=122 elapsed_ms=14784` | 15.7s | `S07/logs/run_lean_m1_ui_tests.out.txt` |
| `run_w2_04_tests.gd`（额外） | `== W2-04 合计：102 通过，0 失败 ==` | 5.1s | `S07/logs/run_w2_04_tests.out.txt` |

无任何旧测试/旧断言被修改。回归期间测试脚本的 `exit=?` 仅为 PowerShell 脚本笔误（`str()`），非测试结果；测试进程均正常退出（总控作业 exit code 0），新测试 exit=0。

### 4.1 `run_n1_destiny_tests.gd` 覆盖点（142 断言）
- catalog/规格：destiny catalog 仅 4 个 `destiny_*` 且 actor 仅 `ui_destiny`；`ui_destiny` catalog 不含 `tax_*`/`official_*`/`budget_*`；其他 actor（offline/ai/system）提交 `destiny_*` 被拒；AI 工具清单（`build_tools`）不含 `destiny_*`。
- 占卜：成功（4 方向档位、点数、加成 bp、`forecast_id=divine:-770`、回执 `destiny_divine` + 账本 `divine` 末条 seq 一致 + 账本入库）；重复 `ALREADY_DIVINED`；点数超 15 `DIVINE_POINTS_EXCEEDED`；0 点 `DIVINE_POINTS_INVALID`；档位 0/6 → `DIVINE_TIER_INVALID`；年份不符 `DIVINE_YEAR_MISMATCH`；`points_used ≤15`；凶=0bp 非诅咒。
- 托梦/封存：未注入协议 → `rule_fallback`、`llm_calls=0`；transcript 次序 `king(rule_opening) → destiny(destiny_message) → king(rule_fallback)`、发言入 transcript、`can_seal=true`、`last_destiny_text` 一致；文本为空 → `DREAM_TEXT_EMPTY`、超 200 字 → `DREAM_TEXT_TOO_LONG`；**托梦前后 fiscal/granary 快照一致（不改钱粮）**；封存成功 `sealed.text` 一致、`can_seal=false`；封存文本≠最后一句 → `SEAL_NOT_LAST_MESSAGE`；重复封存 `ALREADY_SEALED`；无天意消息 `SEAL_NO_DESTINY_MESSAGE`；年份不符 `SEAL_YEAR_MISMATCH`；封存后新发言可再封存；回执 `destiny_dream_send`×4 / `destiny_dream_seal`×2 成功计数一致。
- LLM 路径（本地 mock `tests/mock_openai.py`，127.0.0.1，无外网）：`set_reply_protocol(proto, "mock")` → `reply_mode()=="llm"`、`king_reply_source=="llm:mock"`、`king_reply==MOCK_DREAM_REPLY`、`llm_calls==1`；投影 `dreams.llm_calls=1, fallback_replies=0, last_llm_source=llm:mock`；transcript 末轮 `source=llm:mock`、`source_label` 含 LLM；时间线 `destiny_king_reply` source=`dream:llm:mock`、actor=`ai`；切 `error500` 场景 → 回退 `rule_fallback`、`llm_calls=0`、`fallback_replies=1`、`last_llm_error` 非空。
- 批注：成功（`receipt` / `quarter_minutes` / `divine_forecast` 目标真实存在）；`ANNOTATION_TARGET_NOT_FOUND`；`ANNOTATION_TARGET_KIND_INVALID`；`ANNOTATION_MOOD_INVALID`；`ANNOTATION_COMMENT_TOO_LONG`；账本 `annotation` 条目；批注不改数值。
- 四祭与快照：季末 3 月触发一次；同月重跑 `on_day` 不重入；非季末不触发；回执 `destiny_four_rites` actor=system source=rule、`cost_qian=0`；JSON 往返 + `restore_state` 后整数归一为 int（`total_bonus_bp / tiers.military / dream_seq / sequence`）、状态一致（占卜 4000bp=4+3+3+2 点 / 封存句 / 批注 1 / 祭祀 1 / turn_count 3 / ledger_count 一致）；恢复后重放不重复占卜（`ALREADY_DIVINED`）、四祭不重入、封存保持、结算不重复；读者深拷贝断言；`N1ReadModel.timeline` 合并 `timeline_extra` 后按 `days_elapsed` 非递减。
- 简报与 AI 引用：`build_state_text` 含 本年天意加成（大吉 +20% / 50%）、封存天意末句（只动心不增数）、近期批注文本；`build_tools` / 系统提示词不含 `destiny_*`；`N1AIBrain` + `N1AISession` 真实跑一季度（offline_brain 路径）生成 `qm:-770-01`，`destiny.ai_minutes_refs` 含之且 `destiny.facts`/时间线含 `ai_quarter_minutes`；时间线含 `destiny_divination / destiny_dream_message / destiny_dream_seal / destiny_annotation / destiny_king_reply / ai_quarter_minutes`。
- 离线一年 A/B：§4.2。
- UI 控制器 + 静态扫描：`destiny_page.gd` 四类操作全部经控制器（`_controller.call("divine"/"dream_send"/"dream_seal"/"annotation_set")`）；控制器 `divine/dream_send/dream_seal/annotation_set` 经网关成功并进入只读投影；`game_shell.gd` 不含 `gateway.submit`/`w4_request(`、含 `build_wired_default()` 与 `N1UiReader.project(`；`council_page.gd`/`history_page.gd` 薄子类；天意页无 `tax_*`/`official_*`/`budget_*`、无 `Button.new/BaseButton` 等禁用编辑构造（见测试断言）；读档/重复渲染稳定。
- 额外：`_test_ui_static_dummy` 等（见测试文件）。

### 4.2 离线一年「有占卜 vs 无占卜」实测差异（同 seed=42、同年 360 日、同 M2 装配 + `N1AISession` + `OfflineBrain`）
测试日志原文：
```
[info] offline year diff: treasury A=323580 B=325524 (+1944) private A=651800 B=652016 (+216) sink A=4321 B=2161 (-2160) growth_total=2160 elapsed_ms=41028
```

| 指标（年末 = -769/1/1） | A 无占卜 | B 有占卜（military 5 / diplomacy 4 / economy 3 / education 2 = 14 点 +50%） | 差值 |
|---|---|---|---|
| headline.treasury_cash_qian 国库现金 | 323580 | 325524 | **+1944** |
| headline.private_cash_qian_total 民户现金 | 651800 | 652016 | **+216** |
| finance.fiscal.cash_fee_sink_qian 征收损耗池 | 4321 | 2161 | **−2160** |
| 岁末结算 growth.total_qian | — | 2160 | 守恒：1944+216 = 2160 = 4321−2161 |

- 分解（B 的 `reviews[0].growth.parts`）：武备(国库,+20%) 申请 864 → 实划 864；邦交(国库,+15%) 648；经济(国库,+10%) 432；教化(民户,+5%) 216（`floor(4321*bp/10000)`，`sink_before=4321`）。国库 +864+648+432=1944；民户 +216；合计 2160。
- 可追溯断言：headline 差值 == `growth.treasury_delta_qian / private_delta_qian`；`total_qian>0` 且 `treasury_delta+private_delta==total_qian==-(sinkB-sinkA)`；`reviews[0]` 绑定 `year=-770 / forecast_id=divine:-770 / 5000bp / sink_before-sink_after=total_qian`；B 有系统回执 `destiny_year_settlement`（actor=system, source=rule, effect.values_changed=true, conserving=true, growth_qian=total_qian）；W4 财政账本末条 `kind=destiny_growth_apply`；天意账本含 `year_settlement`；时间线含 `destiny_divine / destiny_four_rites / destiny_year_settlement / destiny_divination`；B 会话快照 `modules.destiny.reviews` 可重建；`YearSummary` 在 A/B 间存在差异字段（`diff_keys>0`）；A 路径未占卜、无结算、无 `destiny_year_settlement` 回执。
- 结论：**占卜真实影响规则已生效**（非仅 UI 数/非伪造差异），且不触碰 W3/W4 冻结公式、不改 W4-01 621 断言、不改 W1/W2/W3 旧断言。

---

## 5. 截图清单（`docs/N1_收口_降本增效/evidence/M2/S07/`，全部 1280×720，真实 session + M2 装配 + S06 OfflineBrain 离线纪要，已逐张 `read_image` 自查）

运行方式（windowed，非 headless）：
```
& $godot --path $n1 --resolution 1280x720 --script res://tests/capture_lean_s07.gd
```
脚本输出尾部：`FINAL clock=-769-1-1 headline_divined=false headline_bonus_bp=0 rite_count=4 reviews=1 annotations=1 minutes_refs=1 timeline=35 review_growth qian=2160 treasury_delta=1944 private_delta=216 sink_delta=-2160`；`SUBMIT destiny_divine ok=true`, `destiny_dream_send ok=true`, `destiny_dream_seal ok=true`, `destiny_annotation_set ok=true`；`AI_QUARTER source=offline_brain`；`SHOT_PAGE s07_01 ... navigate=true target=text:年度占卜 ·`。

| # | 文件 | 内容（自查） |
|---|---|---|
| 01 | `s07_01_destiny_divination_form.png` | 年度占卜 -770 年（本年尚未占卜）：四方向档位下拉（凶 1 点 +0%）、已分配点数 4/15、占卜按钮、托梦/批注/四祭卡 |
| 02 | `s07_02_destiny_divined.png` | 占卜结果：大吉(5,+20%) 武备 / 中吉(4,+15%) 邦交 / 小吉(3,+10%) 经济 / 不吉(2,+5%) 教化，14/15 点，+50%，growth 口径，记录时点 `tick:-770-01-01` |
| 03 | `s07_03_destiny_dream_transcript.png` | 托梦三回合：国君·规则开场句 → 天意·天意密谈（玩家输入）→ 国君·规则占位回应（未走 LLM），封存状态 尚未封存 |
| 04 | `s07_04_destiny_dream_sealed.png` | 已封存末句「敬天勤民，量入为出；岁末当以实绩验之。」（-770 年封存 · 只动心不增数，带入国君下期事实简报） |
| 05 | `s07_05_destiny_annotation.png` | 批注 #1 嘉许（赞许）`divine_forecast divine:-770`，已记 1 条 |
| 06 | `s07_06_destiny_ai_minutes_ref.png` | 批注对象选择框含 `quarter_minutes: qm:-770-01`；国君纪要引用卡：`qm:-770-01 offline_brain`（目标/情绪/下季/引用回执 1 条） |
| 07 | `s07_07_destiny_rites_spring.png` | 四时祭祀 3 月·春祈 已记 1 次（不扣资源）+ 纪要引用 |
| 08 | `s07_08_destiny_year_settlement.png` | 四时祭祀已记 4 次（春祈/夏雩/秋尝/冬烝）；岁末结算 -770 年：预测 +50% → 实际守恒划转 2160 钱：国库 +1944 / 民户 +216 / 征收损耗池 -2160（sink 4321→2161） |
| 09 | `s07_09_chronicle_timeline.png` | 国史/秘录·因果时间线（天意 + 国君纪要 + 四时祭祀），共 35 条，按 days_elapsed 排序，每条带 tick/来源/receipt_id |
| 10 | `s07_10_chronicle_timeline_divine.png` | 时间线天意段：`destiny_dream_message → destiny_king_reply → ai_quarter_minutes → destiny_four_rites ...` |
| 11 | `s07_11_chronicle_prediction_vs_actual.png` | 占卜预测 vs 岁末实际摘要（已结算 1 年）：四方向划转明细（武备 864 约 40% / 邦交 648 约 30% / 经济 432 约 20% / 教化 216 约 10%）；实际年度摘要 国库 325524 / 民户 652016 / 损耗池 2161；回执 `rcpt-000023 (rule_ledger #9)` |
| 12 | `s07_12_chronicle_rites.png` | 四时祭祀纪要 共 4 次：春祈/夏雩/秋尝/冬烝 祭辞、占卜已记加成合计 50%、留痕 `rcpt-000009/000014/000018/000022 (system/rule) · 天意账本 #5/#6/#7/#8` |
| 13 | `s07_13_chronicle_annotations.png` | 天意批注账本 共 1 条（divine_forecast divine:-770 嘉许）+ 国君纪要引用 `qm:-770-01 offline_brain` |
| 14 | `s07_14_overview_year_end.png` | 总览·年末：日期 -769 年 1 月 1 日、已过日数 360、`rule_versions w4=1 w5=1 w7=1`、国库现金 325524（与 §4.2 的 B 路径年末一致） |

---

## 6. 真实 LLM 与 mock 说明
- **测试/截图全程不联网、不读真实密钥**。S06 原有未改动：AI 模块离线路径 `offline_brain`（规则脑）在本轮离线一年/纪要中实际使用（`source=offline_brain`，如 `qm:-770-01`）。
- 国君托梦回应：默认 **未注入协议 = 确定性规则占位 `rule_fallback`（0 次 LLM 调用）**，截图 03 的「国君·规则占位回应（未走 LLM）」即此路径；`destiny` 模块提供 `set_reply_protocol(proto, tag)` 注入 S06 `N1LLMProtocol` 后走真实协议栈（测试中指向 `tests/mock_openai.py` 本地 mock，`king_reply_source="llm:mock"`，仅证明协议对接与来源标注，不主张为真实模型输出）；mock `error500` 场景验证失败回退 `rule_fallback` 并如实记 `last_llm_error`/`fallback_replies`。所有来源标注（`llm:mock` / `rule_fallback` / `offline_brain` / `system_rule` / `destiny_ledger`）均进入 transcript、投影与时间线，不把占位当真实 LLM。

---

## 7. 已知限制
1. **factory 未接线**（按任务要求）：`n1_session_factory.gd` 未改；`game_shell` 默认 session 仍是 `SessionFactory.build_wired_default()`（M1，只挂 W4MinSession），因此默认启动的 GUI 中 `council/history` 仍显示 W2-04 占位（`_probe_destiny_available()` 为 false）。只有测试/截图脚本手动装配 M2 + destiny + ai 后两页才呈现真实天意投影。待 lead 在 factory/shell 接线后默认 UI 即自动显示（shell 侧逻辑已就绪，无需再改）。
2. 占卜触发时机：本年内任意一天均可（`year == 当前年度`），非仅 1/1；跨年后为下一年重新占卜，不可补占上一年。`headline_extra.destiny_*` 按当前年度计算，跨年后归零/false（历史见 `destiny.history` / `reviews`）。
3. 岁末结算只在跨年日 `on_day` 触发；若某年占卜后未跨年结束则无划转。若该年末 `cash_fee_sink_qian == 0` 或很小，则实际划转 0/受池上限封顶（`parts[].capped` 记录申请额），占卜对钱粮为 0 变化仅留痕（与 W4 实际扣除相关，属口径自然结果）。
4. 成长修正只改 `cash_fee_sink_qian` 的守恒划转；W3 的 `YearSummary` 年度经济摘要渲染文本本身不含天意字段，差异体现在 `YearSummary` 的派生字段（测试断言 `diff_keys>0`，含 timeline_view 等）；未改进 W3 公式/税种请求。
5. 四祭成本恒为 0（不扣资源）；未接 W4 成本口径。
6. 批注对象存在性校验基于当前已记录对象（真实回执 / 真实季度纪要 `qm:` / 真实占卜预测 `divine:`）；尚无纪要/回执/预测时批注会被 `ANNOTATION_TARGET_NOT_FOUND` 拒绝（截图 01 显示「暂无可批注对象」）。
7. 托梦文本仅入 transcript / 简报「封存句」/批注，不当命令执行；不改任何数值（测试 + handler 前/后财政摘要校验）。
8. `run_n1_destiny_tests.gd` 每次运行启动本地 mock_openai.py 子进程（127.0.0.1 随机端口），结束即关闭；不访问外网。
9. `council_page.gd`/`history_page.gd` 被接管为薄子类，W2-04 102 断言、M1 UI 122 断言、其余回归全部保持绿；视觉沿用 `n1_theme.gd` 与 `page_base.gd` 卡片体系，未改导航 8 页。
10. `n1_intent_gateway.gd` 改动极小（ACTORS 已含 ui_destiny，仅核对/文案）；`w4_session.gd` 仅增加 `W4_EXT_MODULES["destiny"]` 一项，既有 W4 逻辑未动；`w4_destiny_effect.gd` 为新文件。完整 diff 请 lead 用 `git diff` 复核。

---

## 8. 待 lead 裁决/接线点
1. **factory 挂 destiny（+ ai）模块**：在 `n1_session_factory.gd` 的 M2/默认装配中 `session.attach_module("destiny", N1DestinyState.create(session)["module"])`（必须早于 `attach_handlers` 与 gateway 创建）；若同时挂 `ai`，`destiny._ai_minutes()` 会自动读取 `_modules["ai"].public_minutes`。恢复路径（`restore_wired_*`）同样消费快照模块状态。
2. **默认 GUI session**：`game_shell` 默认仍 M1（`build_wired_default`）；需要 lead 决定 M2 默认化时点在 factory 切换或 `set_n1_session` 注入；shell 侧已能自动探测 destiny 并切真实页，无需二次改动。
3. **托梦 LLM 接入**：若希望国君托梦回应走真实 LLM，需要上层对 destiny 模块调用 `set_reply_protocol(protocol, model_tag)`（可复用 S06 的 `N1LLMProtocol` 与设置）；未接入时保持 `rule_fallback` 确定性占位并如实标注。
4. **W4 扩展注册复核**：`w4_session.gd` 的 `W4_EXT_MODULES` 增加 `destiny` 与新增 `w4_destiny_effect.gd`（148 行）请 lead 确认是否属于可接受的 S07 边界；不改 W3/W4 冻结公式。
5. **UI 接管复核**：`council/history` 两页由占位切换为 `destiny_page/chronicle_page` 实现（W2-04/M1 UI 断言全绿），请 lead 目检截图（§5）确认文案与视觉。
6. **git**：本执行者未执行任何 git 命令；新增/改动文件见 §2，请 lead 审阅 `git status`/`git diff` 后提交。未删除/未提交任何无关未跟踪文件（`*.gd.uid`、`后续修改方向参考/` 等保持原样）。
