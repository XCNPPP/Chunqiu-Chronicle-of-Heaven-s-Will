# M3 用户门验收记录（2026-12-30）

- 用户原话（本会话）：「接受现状，不进行性能优化运行真实LM STUDIO，合并，发布」
- 验收时 `n1-lean` HEAD：`ddb93e6 docs: record push complete (origin main/n1-lean/tags)`（其上 `c548a76` 合并远端 LICENSE、`a0e97ba` 远端初始提交）
- 标签：轻量标签 `n1-lean-m3` → 本验收记录所在提交（已打；推送至 origin）
- 用户裁决（M3 门禁）：
  1. **接受 M3 现状**：S09 仓廪工程、S10 粮价官市、S11 三年集成与收口 技术门禁全过；性能未达 S11 卡建议目标 30s（实测约 195s，约 6.5 倍）**接受现状，不进行性能优化**（BL-01 / BL-02 继续保持 backlog 记录，不阻塞发布）。
  2. **运行真实 LM Studio**：本机 LM Studio 运行中（`127.0.0.1:1234`，模型 `qwen3vl-4b-instruct`），lead 实跑 `tests/run_n1_ai_live_lmstudio.gd`：`passed=12 failed=0 total=12 elapsed_ms=4833`，`source=llm:qwen3vl-4b-instruct`，LLM 调用 4 次、工具回合 4 次、网关回执 `tax_policy_set` + `budget_amend`、未走离线兜底；日志见 `live_lmstudio_2026-12-30.log`。
  3. **合并**：执行 `n1-lean` 合入 `main`。
  4. **发布**：提交 M3 全部代码/数据/文档/证据，打标签 `n1-lean-m3`，推送 `main`、`n1-lean` 与标签至 `origin`。
- 验收依据（lead 独立复跑或复核报告，exit 0）：
  - S09 仓廪工程：`tests/run_n1_works_tests.gd` 429/0
  - S10 粮价官市：`tests/run_n1_market_tests.gd` 495/0
  - S11 三年集成：`tests/run_n1_three_year_tests.gd` 180/0（wall_ms=1185500，run_day 累计 194811ms，avg 180.38ms/日，max 6274ms @ -768/12/29，restore_ms=169147）
  - 回归快测：`run_lean_smoke.gd` 26/0、`run_w4_01_tests.gd` 621/0（`run_n1_offline_year_tests.gd` 单独重跑 112/0）
  - 真实 LM Studio 闭环：`tests/run_n1_ai_live_lmstudio.gd` 12/12（2026-12-30，见上）
- 用户同时确认/沿用的事项：
  1. 性能未达建议目标（30s → 实测 ~195s）为**已接受未达项**，不再开性能优化任务。
  2. 未跟踪的 `*.gd.uid` 与 `N1_灰盒/后续修改方向参考/` 保留，不提交、不删除、不清理（沿用 M2 约定）。
  3. 玩家入口与打包仍排在 M3 用户门之后（另行安排，不在本次发布范围）。
  4. 真实 LM Studio 使用本机已加载模型 `qwen3vl-4b-instruct`，本次验证已完成。
- 下一步：M3 已验收、合并、发布；后续任务（玩家入口/打包与 backlog）由用户另行安排。
