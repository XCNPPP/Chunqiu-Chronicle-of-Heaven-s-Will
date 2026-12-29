# M2 补充验证：真实 LM Studio 端到端（2026-12-30）

> 状态：**真实 LLM 端到端未通过**（7/12 断言通过，5 项失败），根因已定位在 AI 决策循环，不在 LM Studio 服务。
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
