# S06 最小 AI 国君 — 交付报告

- 任务：S06（最小 AI 国君）实现子代理
- 日期：2026-12-29
- 分支：n1-lean（无任何 git 写操作）
- 权威任务卡：`docs/N1_收口_降本增效/steps/S06_最小AI国君.md`
- 规则权威：`docs/N1_收口_降本增效/02_统一接口契约.md`、`03_W4最小范围变更单.md`

---

## 1. 目标与范围

让「AI 国君」能经 Gateway 提交政令：接入本地 OpenAI 兼容端点（默认 LM Studio
`http://127.0.0.1:1234/v1`），每季（春夏秋冬，对应真实月季 1/4/7/10）最多 4 次 LLM
调用或 6 个工具回合（先到者）；模型输出只接受合法 JSON/函数调用，自然语言永不执行；
任何断网/端点错/模型名错/401/500/超时/坏输出/未知工具/越界 kind/非法参数都走兜底且不崩，
兜底复用 S04 离线规则脑（同一策略模块，非另写一套）。

只新建 7 个文件 + 本报告，**对 S02/S04/S05/S08 及所有既有文件零改动**
（含 `n1_read_model.gd`、`n1_offline_brain.gd`、`w5_min_session.gd`、`w4_budget_min.gd`、
`n1_session_factory.gd`、`n1_live_session.gd`、`n1_intent_gateway.gd`、`game_shell.gd`、其他测试）。

## 2. 变更文件清单（含行数）

| 文件 | 性质 | 行数 | 说明 |
|---|---|---|---|
| `godot/scripts/ai/n1_llm_protocol.gd` | 新建 | 141 | OpenAI 兼容薄封装（`class_name N1LLMProtocol`） |
| `godot/scripts/ai/n1_ai_prompt.gd` | 新建 | 130 | 提示词模板 + 4 工具 JSON Schema（`class_name N1AIPrompt`） |
| `godot/scripts/ai/n1_ai_brain.gd` | 新建 | 299 | 季度决策脑（LLM 循环 + 兜底 + 纪要，`class_name N1AIBrain`） |
| `godot/scripts/ai/n1_ai_session.gd` | 新建 | 160 | ai 投影/记忆/纪要持久化模块（`class_name N1AISession`） |
| `godot/scripts/ui/pages/ai_policy_page.gd` | 新建 | 63 | AI 状态只读页（`extends page_base.gd`） |
| `tests/mock_openai.py` | 新建 | 170 | 场景化 mock OpenAI 服务器（无真实网络依赖） |
| `tests/run_n1_ai_tests.gd` | 新建 | 479 | 79 条断言集成/契约测试 |
| `docs/N1_收口_降本增效/evidence/M2/S06_report.md` | 新建 | — | 本报告 |

## 3. 关键设计

### 3.1 工具清单（冻结为 4 个，JSON Schema 见 `n1_ai_prompt.gd`）

| 工具名 | 参数 | 语义 |
|---|---|---|
| `observe_state` | 无 | 观察当前国势（读 ReadModel 摘要，纯只读） |
| `submit_intent` | `{kind, payload, reason(≤200)}` 或 `{package:[≤4×{kind,payload,reason}]}` | 逐条走 Gateway 提交，分别拿 receipt |
| `query_receipts` | 无 | 回看本季已提交 receipt 摘要 |
| `end_period` | `{goals, judgment, tradeoffs, mood, next_plan}` | 结束本季，产出纪要 |

- `submit_intent.kind` 的 enum **动态来自 `gateway.allowed_kinds("ai")`**（运行时 7 种：
  `tax_policy_set` / `tax_waiver_apply` / `tax_defer_apply` / `budget_amend` /
  `budget_release_reserve` / `official_appoint` / `official_dismiss`），**禁止列出未实现 kind**，
  不写死、不暴露任意文件/网络/代码/改数工具（无 `set_state`/`works_progress`/`run_python`/`eval`/`apply_effect`）。
- `submit_policy_package` 至多 4 条，逐条走 Gateway 分别拿 receipt。

### 3.2 预算与常量（硬上限，全部常量化）

| 常量 | 值 | 位置 |
|---|---|---|
| `MAX_LLM_CALLS` | 4（每季每国君 LLM 调用上限） | `n1_ai_brain.gd` |
| `MAX_TOOL_ROUNDS` | 6（每季工具回合上限，observe/query 也计入） | `n1_ai_brain.gd` |
| `MAX_RETRY` | 1（同提交被 Gateway 拒后最多重试 1 次，换 request_id） | `n1_ai_brain.gd` |
| `MAX_PACKAGE` | 4 | `n1_ai_prompt.gd` |
| `MAX_REASON` | 200 | `n1_ai_prompt.gd` / `n1_ai_brain.gd` |
| `MAX_QUARTER_TOTAL_SEC` | 20.0（每季 LLM 总时长预算，先到者） | `n1_ai_brain.gd` |
| `DEFAULT_TIMEOUT_SEC` / `MIN` / `MAX` | 10 / 8 / 12（单次请求超时可配、clamp） | `n1_llm_protocol.gd` |
| `CONNECT_TIMEOUT_SEC` | 4 | `n1_llm_protocol.gd` |

超限（LLM 调用达 4 或工具回合达 6 或季度总时长超 20s）后不再等模型，直接生成兜底纪要。

### 3.3 兜底与来源标注

- 兜底原因枚举：`TIMEOUT` / `STEP_LIMIT` / `BAD_OUTPUT` / `UNKNOWN_TOOL` /
  `GATEWAY_REJECTED` / `NETWORK_ERROR`（`HTTP_4xx/5xx` 归 `NETWORK_ERROR`，坏 JSON 归 `BAD_OUTPUT`）。
- 每次 responder 标 `source`：
  - `llm:<model>`（正常 LLM 决策）
  - `offline_brain`（离线兜底，**复用 S04 `OfflineBrain.build_requests(rm, used)` 静态策略**，
    逐条以 actor `"offline"` 经 gateway 提交；未复制第二套策略）
  - `fallback:<reason>`（兜底原因）
- 断网/端点错/模型名错/401/500/超时/坏 JSON/未知工具/越界 kind/非 ai actor/非法参数/缺字段 →
  拒绝并记录，永不执行自然语言，永不崩。
- 越界 kind / 缺字段 / 未知工具为**本地拒绝**（不进 gateway 回执、状态不变）；
  非法参数（schema 校验失败）走 gateway 拿 `rejected` receipt，重试 1 次仍拒才兜底。

### 3.4 关键实现细节

- **JSON 数字 float→int 归一**：Godot `JSON.parse_string` 把所有数字解析为 float（`2`→`2.0`），
  会触发各 intent 的 `integer` 类型校验失败。`n1_ai_brain.gd::_intify` 递归把整数型 float 归一为 int
  （`if v is float and fmod(v,1.0)==0.0: return int(v)`），作用在解析出的工具参数上。
  这是本任务最大的一个坑（首个版本税政/预算提交全部被 `INVALID_PAYLOAD` 拒绝）。
- **幂等**：LLM 提交 request_id 形如 `llm:<seed>:<year>:m<month>_<kind>_<counter>`；
  同 request_id 重放经 gateway 幂等回执不重复写状态；同 request_id 异 payload → `IDEMPOTENCY_CONFLICT`。
- **纯离线可完成**：`N1AIBrain.new(null, "")`（protocol 为 null）直接走离线兜底，一年 4 季照常产出纪要。

### 3.5 ai 投影与季度纪要（`n1_ai_session.gd`）

`read_model_fragment()` 返回：
```
{
  "ai": {
    "available": true, "source": "real_rules", "schema_version": 1,
    "ruler": <nation_id>, "model_source": "offline"|"lmstudio"|"lmstudio_fallback",
    "last_receipts": [...], "public_minutes": [...], "fallback_this_year": <int>,
    "rejection_log": [...], "last_error": {...}
  },
  "headline_extra": {"ai_model_source": ..., "ai_fallback_this_year": ...}
}
```

`quarter_minutes`（每季一份，六栏核心 + 记录栏；`record_quarter` 落库的规范化形态）：
```
{year, month, season(spring/summer/autumn/winter), source, goals, judgment, tradeoffs,
 expectations, actuals, mood, next_plan, receipt_refs:[真实 receipt_id],
 rejections:[字符串化拒绝摘要], fallback_reason, llm_calls, tool_rounds}
```
- brain 一次性返回的 minutes 更丰富（含 `fallback_detail` 与 dict 形态 `rejections`），
  `N1AISession.record_quarter` 落库时规范化为上表（`rejections` 字符串化、`fallback_detail` 不持久化）。
- `season` 用 `N1AIPrompt.season_of()`：1→spring / 4→summer / 7→autumn / 10→winter（春夏秋冬对应真实月季）。
- `expectations`/`actuals` 只在年末（10 月，冬季）**真算**（读 ReadModel 实际值），非冬季留 `（年末核算）`，不伪造数值。
- `receipt_refs` 只列真实提交的 receipt_id（与 session 回执一致）。
- `model_source` 映射：`offline_brain`→`offline`，`llm:*`→`lmstudio`，`fallback:*`→`lmstudio_fallback`。

### 3.6 ReadModel 接线口径

`n1_read_model.gd` 已按模块 section `ai` available 合并（模块名兼容 `["ai","n1_ai"]`），
`rule_versions.w6` 在 ai available 时置 1，`headline.ai_model_source` / `headline.ai_fallback_this_year`
经 `headline_extra` 合入，timeline 已含 ai 来源条目。**因此本任务无需改 `n1_read_model.gd`**（读模型零改动）。

## 4. 测试与验收

### 4.1 运行命令

```
# 自测
& 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI做游戏\春秋战略游戏\N1_灰盒' --script res://tests/run_n1_ai_tests.gd
# mock 独立启动（测试内部会自动拉起，无需手动）
python tests/mock_openai.py --port 18765
```

### 4.2 mock 用法与清理

- mock 场景（`tests/mock_openai.py`）：`tax` / `budget` / `official` / `single_batch`
  （正常路径：税政/预算/官员/合并包），`bad_json` / `unknown_tool` / `illegal_kind` /
  `bad_payload` / `empty_payload` / `error500` / `timeout` / `endless` / `observe_flood`（错误路径）。
- 端点：`GET /health`、`GET /__reset`、`GET /__set_scenario?name=<S>`、`GET /__call_count`、
  `POST /v1/chat/completions`。
- 测试内 `_launch_mock()` 用随机高位端口（`_free_port()`）、`_cleanup_mock()` 用 `OS.kill(pid)`
  确保进程清理；无真实网络依赖。测试内一次完整运行 `run_n1_ai_tests.gd` 会拉起→使用→杀死 mock。

### 4.3 测试结果

- **S06 自测**：`RESULT n1_ai_tests pass=79 fail=0 total=79`（≥30 断言要求，79 条；无 SCRIPT ERROR / Parse Error）。
- **全量回归**（全部通过）：

| 测试脚本 | 结果 |
|---|---|
| `run_n1_ai_tests.gd`（新增） | 79/0 |
| `run_n1_m2_integration_tests.gd` | 79/0 |
| `run_n1_offline_year_tests.gd` | 112/0 |
| `run_n1_contract_tests.gd` | 89/0 |
| `run_lean_smoke.gd` | 26/0 |
| `run_w4_01_tests.gd` | 621/0 |
| `run_n1_officials_tests.gd` | 83/0 |
| `run_n1_budget_tests.gd` | 88/0 |
| `run_lean_m1_ui_tests.gd` | 122/0 |
| `run_n1_module_host_tests.gd` | 41/0 |

### 4.4 覆盖项对照（任务卡 §测试与验收）

| 验收项 | 状态 |
|---|---|
| mock 正常路径（税政/预算/官员合法 intent 经 gateway 提交拿回执并进纪要） | ✅ |
| 坏 JSON / 未知工具 / 非法 kind / 错 actor（ai 工具只以 ai 身份）/ 非法参数 拒绝且状态不变 | ✅ |
| 超时 / 500 触发兜底 | ✅ |
| step limit（4 调用 / 6 回合）不再调用模型 | ✅ |
| 同 request_id 幂等（重放不重复写状态） | ✅ |
| 纪要含真实 receipt_id 且数字与真实 state 一致 | ✅ |
| 台账（receipts）与投影（read_model ai 片段）一致 | ✅ |
| 离线路径一年可完成（复用 S04 策略，四季真实月季，年末真算 actuals） | ✅ |
| UI 只读扫描（无输入/提交控件、不调用 submit） | ✅ |
| 无硬编码密钥/URL 静态扫描（除默认 `127.0.0.1:1234` 外不写死其它端点/密钥） | ✅ |

## 5. 真实模型 / 兜底统计

- **真实 LM Studio（2026-12-30 更新）**：用户启动本机 LM Studio 后首测 7/12 失败（根因：决策循环不回灌工具结果，模型重复 observe_state）；当日返修后复测 **12/12 通过**（`qwen3vl-4b-instruct`，4 轮真实调用 observe_state → submit_intent(tax) → submit_intent(officials) → end_period，无兜底，2 条真实回执）。详见 `live_lmstudio_2026-12-30.md` §6 与 `live_lmstudio_run_after_fix.txt`；首测失败日志留档 `live_lmstudio_run_before_fix.txt`。
- 本报告下方 §1–§4 的数字（mock 门禁 79/0）是返修前的原始实现口径；返修后 `tests/run_n1_ai_tests.gd` 为 **112/0**（新增多轮/工具结果回灌/字段契约/client_key 补齐断言，旧断言未改），受影响回归 destiny 142/0、full_wiring 40/0、m2_integration 79/0、offline_year 112/0、lean_smoke 26/0。
- 兜底路径（离线脑、TIMEOUT/STEP_LIMIT/BAD_OUTPUT/UNKNOWN_TOOL/GATEWAY_REJECTED/NETWORK_ERROR）
  均由 mock 触发并断言；`source` 标注 `llm:<model>` / `offline_brain` / `fallback:<reason>` 已全部覆盖。

## 6. 已知限制 / 设计取舍

1. **无流式**（`stream:false`）、**无多模型并发/多国**、**无跨季长期记忆**（`ai_memory` 为每季一条的
   滚动记忆，最多 12 条 ≈ 一年四季 × 3 年；`last_receipts` 最多 8 条；不做完整对话历史/长期记忆检索）。
2. **单模型单端点**：`N1LLMProtocol` 一次只配一个 `base_url`/`model`；不做 API key 持久化
   （key 仅来自调用方 config 运行时传入，**不写仓库**）。
3. **不支持 https**：`_parse_url` 只收 `http://`（本地 LM Studio 为明文）。
4. **AI 状态页未接入 `game_shell.gd` 导航**：`ai_policy_page.gd` 类自身可实例化 + 只读扫描通过；
   为避免改 shell 的 8 页固定 `PAGE_IDS`/fixture 校验、不破坏旧 UI 测试 `run_lean_m1_ui_tests.gd`（122/0），
   未做 shell 接线。若要挂导航，需 lead 在 shell 增页（会连带改 fixture 与 UI 测试断言，超出本步骤最小范围）。
5. **季末 `actuals` 真算口径**：只在 10 月（冬季）计算，取 ReadModel 当前 `headline` 实际值；
   其余三季 `expectations`/`actuals` 均留 `（年末核算）` 占位，不伪造。
6. **float→int 归一在 brain 层**：作用在工具参数解析后，对嵌套 payload/package 递归；若未来有
   更大整数范围（>2^53）需改用字符串传递，本作数值均在万以内无虞。

## 7. 给 lead 的集成点

1. **factory 接线（需 lead 决定）**：本任务未改 `n1_session_factory.gd`（避免破坏
   `run_n1_m2_integration_tests.gd` 里 `build_wired_m2` 的 `rule_versions.w6==0` 断言）。
   接 AI 模块的口径：`build_wired_m2` 后 `N1AISession.create({seed,nation_id})` →
   `session.attach_module("ai", mod)` → `brain = N1AIBrain.new(proto, model)`，每季决策日
   `brain.run_quarter(session, gateway, mod, year, month)`。是否把 ai 并入 factory 的 M3 批、是否
   `rule_versions.w6` 常驻 1，由 lead 按下一里程碑裁决（本模块片段已就绪，`read_model.gd` 无需改）。
2. **UI 页接线（可选）**：见 §6.4，需 lead 在 shell 增页。
3. **测试脚本**：`tests/run_n1_ai_tests.gd` 可加入 CI 回归集；输出 `RESULT n1_ai_tests ...` 与现有 run_* 一致。

## 8. 阻塞

无阻塞。所有必读文档与现有代码均已读齐，模块、脑、协议、提示词、UI 页、mock、测试、回归全部通过；
对既有文件零改动（无需 lead 复核既有断言）。
