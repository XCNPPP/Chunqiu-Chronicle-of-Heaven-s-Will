# M2 补充验证：真实 LM Studio 端到端（2026-12-30）

> 状态：**首测失败（7/12）→ 2026-12-30 当日返修完成，复测通过（12/12，退出码 0）**。
> 首测失败根因在 AI 决策循环（无状态回灌），不在 LM Studio 服务；返修内容与复测见文末「§6 返修复核」。
> 首测日志归档为同目录 `live_lmstudio_run_before_fix.txt`；返修后日志为 `live_lmstudio_run_after_fix.txt`。
> 本文件是 M2 用户门之外的补充实测记录；不改变 M2 各步骤门禁（mock/离线）结果，也不代表用户已验收 M2。

## 1. 环境

- 本机 LM Studio：`D:\AI\tools\lmstydio\LM Studio\LM Studio.exe`（GUI 进程在运行）。
- 服务初始未监听任何端口（启动配置 `.internal/http-server-config.json` 为 `port=1234`、`autoStartOnLaunch=false`）。
  用其内置 CLI 启动：`lms.exe server start --port 1234` → `Success! Server is now running on port 1234`。
  CLI 路径：`D:\AI\tools\lmstydio\LM Studio\resources\app\.webpack\lms.exe`（不在 PATH 内）。
- 已加载模型：`qwen3vl-4b-instruct`（4B，context 8192，实测可响应）；另有 embedding 模型 `text-embedding-nomic-embed-text-v1.5`。
- `/v1/models` 返回：`qwen3vl-4b-instruct`、`text-embedding-nomic-embed-text-v1.5`（无鉴权）。
- 项目默认端点 `http://127.0.0.1:1234/v1` 与 LM Studio 本次监听端口一致；测试脚本未改任何 AI 模块源码与常量。

## 2. 原始接口探测（PowerShell，直接打 LM Studio）

| 探测 | 耗时 | 结果 |
|---|---|---|
| 简单 chat（`temperature=0, stream=false`）| 272 ms | `content=收到`，usage 16 tokens |
| 带 `tools` + `tool_choice=auto`（2 个工具）| 728 ms | `finish_reason=tool_calls`，返回 2 个 `tool_calls`：`submit_intent(...)` 与 `end_period(...)` |

结论：LM Studio 本机服务、模型加载、OpenAI 兼容 `tool_calls` 协议都正常，延迟很低（~0.2–0.7 s/次）。

## 3. 项目真实端到端

命令（退出码 1）：

```
& 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI做游戏\春秋战略游戏\N1_灰盒' --script res://tests/run_n1_ai_live_lmstudio.gd
```

脚本：`tests/run_n1_ai_live_lmstudio.gd`（新增；走 `N1SessionFactory.build_wired_m2_full_default(42,"QIN")` 全量装配 → `N1AIBrain.run_quarter(session, gateway, ai_mod, -770, 1)`；端点/模型名可用环境变量 `N1_LLM_BASE_URL`/`N1_LLM_MODEL` 覆盖，默认 `http://127.0.0.1:1234/v1`、`qwen3vl-4b-instruct`）。

结果（完整日志见同目录 `evidence/M2/live_lmstudio_run.txt`）：

- 12 项断言：7 通过 / 5 失败（退出码 1），run_quarter 耗时 851 ms。
- 4 轮 LLM 调用，每轮 `prompt_chars=921`、`finish_reason=tool_calls`，**4 轮全部是同一个调用 `observe_state({})`**：
  - R1 ms=330 observe_state({})
  - R2 ms=172 observe_state({})
  - R3 ms=173 observe_state({})
  - R4 ms=174 observe_state({})
- `source=fallback:STEP_LIMIT`，`llm_calls=4 tool_rounds=4`，模型从未提交任何治理意图，也从未调用 `end_period`。
- `ai.model_source=lmstudio_fallback`、`headline.ai_model_source=lmstudio_fallback`、`fallback_this_year=1`；纪要 goals/judgment/mood/next_plan 全是 `_finalize` 的默认占位文字。
- 兜底由 S04 离线脑接管：随后出现 `rcpt-000001`，税政变为 `poll=2 household=8`（**这是离线脑改的，不是模型改的**；`ai receipts kinds=[]`，即本轮没有 actor=="ai" 的回执）。
- 失败断言：L3 真实模型完成本季、L7 ai.model_source==lmstudio、L8 headline.ai_model_source==lmstudio、L10 fallback_this_year==0、L11 纪要 source 与模型一致。

## 4. 根因（已定位）

`godot/scripts/ai/n1_ai_brain.gd` 的决策循环是**无状态回灌**：

- 每次循环都只用 `system_prompt + Prompt.build_user_prompt(...)` 重新构造 `messages`（brains L83-87），**从不把上一轮 assistant 的 tool_calls 与 tool 结果写回 messages**；
- `observe_state` / `query_receipts` 在循环里被 `continue` 直接忽略（brains L113-114），不改变 `receipts` 也不改变后续 user 文本；
- 因此第 2–4 轮发给模型的提示与第 1 轮**逐字相同**（prompt_chars=921 ×4），`temperature=0.0` 下模型确定性重复同一个 `observe_state({})`；
- 撞上 `MAX_LLM_CALLS=4` → `R_STEP_LIMIT` → 离线兜底。
- mock/脚本化测试之所以全过，是 `tests/mock_openai.py` 按场景返回与请求历史无关的预设序列，掩盖了真实模型多轮交互的这个缺陷（行为契约缺测）。

另外两个隐性风险（本次延迟低未触发，但玩家机器/更大模型可能触发）：

- `N1LLMProtocol.configure()` 把 `timeout_sec` 夹在 `[8, 12]` 秒，而 brain 的 `MAX_QUARTER_TOTAL_SEC=20` 秒；模型慢或首 token 慢时会 TIMEOUT → 兜底。
- `N1AIBrain` / `run_quarter` 只在测试脚本中被调用：`godot/scripts/ui/` 下没有任何地方引用 `N1AIBrain` 或 `run_quarter`（已 grep 确认）。即当前玩家入口 `--n1-m2` 全量装配后，AI 国君并不会在游戏里自动/按按钮运行。

## 5. 对"玩家可用版"的直接含义

- 真实 LLM 路径目前**还不能端到端工作**；M2 门禁全绿只代表 mock/离线路径通过。
- 要修的最小改动（S06 返修）：在 brain 里维护多轮 `messages`（含 assistant tool_calls 与 tool 结果消息；`observe_state` 真正把最新状态回给模型、`query_receipts` 回执列表、`submit_intent` 回回执/拒绝），并补充"真实风格多轮模型行为"的回归（可用脚本化多轮 mock 断言 prompt 历史出现工具结果）；保持预算、兜底与既有断言。
- 玩家版本还缺：推进时间入口（shell 目前没有"看下一年/推进"按钮，也没有驱动季度 AI 的地方）、AI/预算等页面的导航接入（`PAGE_IDS` 无 ai；无预算独立页）、LM Studio 端点/模型/开关的玩家设置（settings_page 目前不含这些）、以及玩家启动说明/打包导出。

## 6. 返修复核（2026-12-30，用户「开始返修」后）

### 6.1 根因（首测 + 返修中段两次真实模型复现）

1. 决策循环每轮只用 `system_prompt + user` 重建 `messages`，不回灌 assistant `tool_calls` 与 `role=tool` 结果 → 4B 模型在 temperature=0 下确定性重复 `observe_state`（首测 4 轮全 observe，STEP_LIMIT 兜底）。
2. 回灌修正后，模型能连续真实调用 `observe_state → submit_intent(tax_policy_set) → submit_intent(budget_amend) → submit_intent(official_appoint)`（3 条回执全落）但不会主动收尾：4 次调用用完仍无 `end_period` → STEP_LIMIT 兜底。
3. 提示词里 `submit_intent.payload` 只有一句"按各 kind 契约"：模型第一次填了中文键 `口赋/户赋`，第二次起才用英文字段但仍漏必填 `client_key` → gateway `INVALID_PAYLOAD: 缺少必填字段: client_key` → 现有契约下重试仍拒 → GATEWAY_REJECTED 兜底。

### 6.2 改动清单（只动 AI 模块与测试；不改规则常量、不改旧断言）

| 文件 | 改动 |
|---|---|
| `godot/scripts/ai/n1_ai_brain.gd` | ① 循环内维护真实多轮 `messages`：把上轮 assistant 原始 `tool_calls`（id/type/function.name/arguments 字符串原样）追加，再按每个调用的实际执行结果追加 `role=tool` + `tool_call_id` 消息；`observe_state` 回当前最新国势文本（`_remaining_llm_calls` 提示字段）；`query_receipts` 回本季回执摘要+拒绝摘要；`submit_intent` 回每项 `ok`+回执摘要或拒绝原因；非法 kind/缺 payload 本地拒绝也回给模型，模型可自行修正继续。② `READ_SECTIONS` 加 `officials`。③ 每轮取 `gateway.intent_catalog("ai")` 传给提示词；工具结果 JSON 附带 `_remaining_llm_calls`，剩 1 次时附 `_next_must=end_period`（纯提示，不改工具语义）。④ `_exec_submit`：模型漏填 `client_key`（或空串）时补「顶层 client_key → 确定性 `_rid` 同源键」，不改模型给的任何治理参数。 |
| `godot/scripts/ai/n1_ai_prompt.gd` | 系统提示词新增规则 8（多轮 tool 结果会回灌、先看结果再决定）、9（被拒先修正，不重复提交）、10（payload 键名必须用英文原名/整数/真实 id）；规则 5 加"每次响应只发 1 个工具调用、最多提交 1–2 条意图、`_next_must=end_period` 时下一轮只能 end_period"；新增 `build_schema_text(specs)` 从 gateway 真实 spec 生成 7 个 kind 的 payload 字段契约（必填星号、范围、枚举、busy/corvee_months 分区约束）；`build_state_text` 增加"可用 region id / official_id / office_id"真实清单。 |
| `tests/mock_openai.py` | 新增 `history_aware` 场景：解析请求 `messages`，按回灌的 tool 消息数量推进（0→observe，1→submit，2→query，3→end）；若请求有 `role=tool` 却没有 `assistant.tool_calls`，或 `tool_call_id` 对不上 tool_calls id，返回 HTTP 400（与真实 OpenAI 兼容服务行为一致）。 |
| `tests/run_n1_ai_tests.gd` | 新增 `_test_history_aware`（mock 历史驱动场景 4 轮真实完成）与 `_test_multiturn_stub`（进程内 StubProto：逐条断言请求 2/3/4 的 messages 结构——assistant.tool_calls id/type/name 原样、tool 的 tool_call_id 对应、observe 结果含真实国势、submit 结果含 ok+tax_policy_set 回执摘要、query 结果含回执；非法 kind 被拒后模型自行修正；漏 fill client_key 自动补齐且治理参数原样生效）。旧断言未删改。 |
| `tests/run_n1_ai_live_lmstudio.gd` | 仅日志增强：每轮 tool_calls 参数打印上限 180→900 字符；拒绝详情打印完整 JSON（便于定位缺字段）。 |

### 6.3 复测（本机 LM Studio，模型 `qwen3vl-4b-instruct`，`127.0.0.1:1234`）

- `tests/run_n1_ai_tests.gd`（mock + StubProto）：**112/0**（返修前 79/0，新增 33 条断言全过；旧的坏 JSON / 500 / 超时 / 断网 / STEP_LIMIT / GATEWAY_REJECTED 等错误路径断言原样保留并全过）。
- 真实端到端 `tests/run_n1_ai_live_lmstudio.gd`：**12/12 通过，退出码 0**，`run_quarter` 4.2–4.6 秒。
- 本次真实模型 4 轮调用（完整参数见 `live_lmstudio_run_after_fix.txt`）：
  - R1 `observe_state({})`（356 ms，prompt 4088 字符）
  - R2 `submit_intent(tax_policy_set)`：模型自主调低/免征部分税项（`land_rent_bp=0, poll_per_adult_qian=0, household_qian=5, busy_months=[1..12]`）；幂等键由调用方补齐；回执 `rcpt-000001`
  - R3 `submit_intent(official_appoint)`：`o_zhangzhi → court_scribe`（御史）；回执 `rcpt-000002`
  - R4 `end_period`：给出真实纪要（goals/judgment/mood/next_plan/tradeoffs）
- `source=llm:qwen3vl-4b-instruct`，`fallback_reason` 空，`llm_calls=4 tool_rounds=4`，`rejections_count=0`，`ai receipts kinds=["tax_policy_set","official_appoint"]`，`ai.model_source=lmstudio`、`headline.ai_model_source=lmstudio`、`fallback_this_year=0`；税政 `poll=0 household=5`，国库 200000 未变（税政是政策参数，未直接改国库）。
- 受影响回归全套复跑通过：destiny 142/0、m2_full_wiring 40/0、m2_integration 79/0、offline_year 112/0、lean_smoke 26/0。

### 6.4 仍存在的限制（未在本次返修范围内，不掩盖）

- 单季 4 次模型调用 / 6 个工具回合的硬上限未改（S06 冻结契约）：模型若把 4 轮全花在观察/提交上仍会 STEP_LIMIT 兜底；本次靠"剩余轮次提示 + 必须 end_period"的提示词把 qwen3vl-4b 引到正常收尾，**不同模型/不同种子下不保证 100% 不兜底**（兜底本身是设计内行为）。
- 真实模型偶尔仍可能漏字段/参数越界被 gateway 拒绝：现有 S06 契约（与旧断言）是"gateway 拒绝后重试一次仍拒 → GATEWAY_REJECTED 兜底"，本次通过字段契约+client_key 自动补齐降低概率，但未改变该兜底语义。
- 玩家侧入口仍缺（见 §5）：shell 无"推进时间/AI 运行"按钮，AI/预算页未接入导航，LM Studio 端口/模型/开关无玩家设置，未打包导出——这些属于后续步骤（S06 之后的玩家可用版工作），本次未做。
