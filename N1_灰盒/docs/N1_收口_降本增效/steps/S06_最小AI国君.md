# S06 · 最小 AI 国君接入（N1-lean）

- 里程碑：M2；类型：AI 协议与接入；时间盒 2–3 人日；依赖：S02、S05、S08（三者合并后动手，避免抢文件；可提前写 mock 测试）。
- 提交：`S06: add minimal governor AI with receipts and fallback`。不接 28 步循环、不做双模型/多国、不写真实天意 UI、不做真实云 API 矩阵；默认只做 LM Studio/OpenAI 兼容 + 离线兜底。

## 目标
让一个国君“看真实事实 → 用最多 3–4 个受限工具提交国策/预算/官员等 intent → 拿回执 → 生成季度纪要 → 年末对账”；模型挂掉/胡说/越权时由规则层和离线脑安全兜底；纪要连到真实回执与历史。**初期不要求 AI 每季都成功**，只要求不失控、可复跑、玩家能看懂。

## 先读
`02` 契约、`04` 任务板、`S05`/`S08` 报告与接口、`D:\AI做游戏\HANDOFF.md`；参考资料库 `[W6...]zhanguo...` 与 `[W3...]game2...` 的 W6 行（仅读资料库总结，不复制参考项目代码）；可选读本项目 v0.2 `src/online_brain.gd`/`src/llm_protocol.gd`/`src/dream_chat.gd` 的协议思路（不直接搬旧状态/UI）。

## 允许改动/新建
- 新建 `godot/scripts/ai/n1_llm_protocol.gd`（可移植旧 `LlmProtocol` 的最小适配，薄封装 HTTP/JSON/OpenAI 兼容/LM Studio URL 探测；**模型配置和本地 endpoint 只在本机用户配置/临时文件，不进仓库、不写死密钥**）、`n1_ai_prompt.gd`、`n1_ai_brain.gd`、`n1_ai_session.gd` 或等价；新建 `tests/run_n1_ai_tests.gd`、`tests/mock_openai_server.gd`（或 `tests/mock_openai.py` 若 Godot HTTP 更简单，必须 headless 可启动/停止；在报告里写命令与端口；端口用可配置随机高位并保证清理）。
- 新建/改 `godot/scripts/ui/pages/ai_policy_page.gd` 或已有 AI 状态页（只读展示：当前来源/模型/开关、最近一次纪要/回执/拒绝/兜底原因；不得放“让玩家直接发布政策”按钮）；若需要注入，`godot/scripts/ui/shell/game_shell.gd` 只做最小只读 wiring，不动导航/视觉。
- 读取现有 `N1ReadModel`（S02）；如需新增字段，先在报告标“需主控/S02 修改”，不要直接大改。
- 写 `evidence/M2/S06_report.md` 与 mock/LM Studio 证据（不保存密钥/完整系统提示里的敏感配置）。

## 工具/意图边界（N1-lean）
- **最多 4 个工具**，建议且必须冻结为：`observe_state`（读只读事实简报；返回 ReadModel 的摘要子集）、`submit_intent`（必须为 Gateway catalog 里 actor=ai 的 kind + 合法参数；一次提交一个 intent 或一个包含 2–4 个 intent 的“国策包”，见下）、`query_receipts`（最近回执/拒绝原因，读只读）、`end_period`（结束本季决策返回纪要/摘要）。不暴露任意文件/网络/执行代码/修改数值工具。工具 schema 要能由 `gateway.allowed_intent_kinds("ai")` 动态生成 enum，禁止把不存在/未实现的 kind 列给模型。
- `submit_intent` 参数：`{"kind":String,"payload":Object,"reason":String(≤200字)}`；也可以支持 `submit_policy_package` 一次最多 4 条：`{"intents":[{"kind":...,"payload":{...},"reason":...},...],"summary":String}`；逐条走 Gateway，分别返回 receipt；不能整包绕过原子校验。*若时间有限可只做单 intent 调用，但必须至少支持“季内 2–4 次提交”的循环，不能每季无限调用。*
- **往返/步数预算**：每个国君每季最多 4 次 LLM 调用（或最多 6 个工具回合，取先到者；硬上限写进代码常量）；超限不再等模型，必须生成 `fallback` 回执/纪要（原因 `TIMEOUT`/`STEP_LIMIT`/`BAD_OUTPUT`/`UNKNOWN_TOOL`/`GATEWAY_REJECTED` 等）。同一提交被 Gateway 拒绝后最多重试 1 次（换参数）；再失败→兜底，不无限重试。
- **模型输出校验**：仅接受合法 JSON/函数调用；空/坏 JSON/越界 kind/非 ai actor/非法参数/缺字段→拒绝并记录；**绝不把自然语言回复当命令执行**（game2 的纯文本解析反例不要学）。原始响应与拒绝原因进 `receipts`/决策日志（可脱敏，不打印密钥）；工具返回的是回执与事实，不是可执行脚本。
- **记忆/纪要**：国君有最小 `ai_memory`：人物/局势摘要、上一季纪要、年度预测与年末实际对账（可用关键 3–5 项数字），不塞全历史；纪要结构化六栏 `goals/judgment/tradeoffs/expectations/actuals/mood/next_plan`（可合并到 5–6 字段，报告写 schema）；每季生成一条 `quarter_minutes`（秋/冬/春/夏对应真实月季，年份/季、receipt_refs 至少列实际提交 receipt_id、预期/实际可只在年末真算，不伪造数值），并写入 `ai` 投影与 timeline（只读）。
- **来源/兜底**：配置开关（默认打开 LM Studio 如果可用，否则离线）；本地 LM Studio `http://127.0.0.1:1234/v1` + 可选 API Key（仅本地设置，不硬编码）；模型名从 `/v1/models` 探测过滤；每次 responder 标明 `source:"llm:<model>"` / `source:"offline_brain"` / `source:"fallback:<reason>"`；网络超时（建议 8–12 秒/次，总每季 ≤ 20 秒，具体可配并有上限）；断网/端点错/模型名错/401/500/超时都走兜底且不崩。**离线兜底必须复用 S04 的离线脑规则（或同一策略模块），不要另写策略。**
- **离线路径**：M2 所有 CI/mock 测试必须无真实 LLM/网络依赖；`mock_openai` 覆盖：正常工具调用→receipt→纪要；坏 JSON→拒绝+兜底；越权 kind/actor→拒绝+兜底；超时/连接失败→兜底；step limit→兜底；重复 request_id 幂等；兜底后的年度继续可跑 30/360 日。LM Studio 真实路径：本机已安装可手动开；若运行环境有服务器，跑一次真实集成并记录模型名/耗时/输出摘要（无服务器则报告“未验证真实 LM Studio”；不得把 mock 说成真实模型）。**不自动启动/杀死外部 LM Studio 服务或弹交互登录。**
- **只读红线**：AI 页只展示；不提供输入框/提交按钮；模型只通过 Gateway；UI 不调用 submit；无玩家直接改钱/粮/官/预算入口。

## 测试与验收
- `run_n1_ai_tests.gd` 至少 30 断言：mock 正常路径（至少 1 次 policy/tax + budget + officials 合法 intent，具体以已有 kind 为准，能提交哪些必须来自 gateway catalog）；坏 JSON/未知工具/非法 kind/错 actor 拒绝且状态不变；超时/500 触发兜底；step limit 不再调用模型；同 request_id 幂等；每季纪要含真实 receipt_id 且数字引用真实 state；台账/投影一致；离线路径一年可完成；UI 只读扫描；无硬编码密钥/URL 静态扫描；W4-01 621、S02/S03/S04/S05/S08 回归全绿（若 S08 未并入则列明缺口并等主控）。
- 真实 LM Studio 有则跑一次，记录模型名、每季调用数/耗时、是否触发兜底、输出纪要示例；无则如实报告未验证，不阻塞 mock 门禁但需在 M2 用户门标出。
- 报告：工具清单/JSON schema、实际参与 kind、提示模板位置、步数/重试/超时常量、mock 命令/端口/清理、真实模型/兜底统计、测试数字、已知限制（没有流式/多模型/跨季长期记忆）。
- 主控提交 `S06: ...`。

## 禁止
28 步循环、双模型编排、多供应商矩阵、真实云 API 必须项、自动运行复杂 agent、让模型直接改状态/调 W4 内部函数、把自然语言回复直接当命令、硬编码密钥、在 UI 写发布按钮、自动改动外部 LM Studio 进程、复制参考项目代码/文档长段。

## 风险/升级
若现有可注册的 ai intent 少于 3 个（S05/S08 延迟），先做 tool 层/fallback/纪要 + 已可用 W4-01 intent 的完整闭环，并在报告标“待 S05/S08 合并后补多工具示例”；不要先写假预算/假官员 handler。若真实模型调用超过 20 秒/季或经常坏输出，默认降低上限并依赖离线兜底，在报告中记录实际数据而不掩盖。
