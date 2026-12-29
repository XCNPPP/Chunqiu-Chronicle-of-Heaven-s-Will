# M2 用户门验收记录（2026-12-30）

- 用户原话（本会话）：「M2 通过，先 M3，push，我会确认的，是默认值，保留，并入，合回main，你把这些执行后，再写好交接文档」
- 验收时 `n1-lean` HEAD：`88de82a fix(ai): feed tool results back across turns and verify live LM Studio`（其上 S05 `0952de9`、S08 `0458aec`、S06 `aeacce9`、S07 `a0b0e5b`、docs `4e01986`）
- 标签：轻量标签 `n1-lean-m2` → 本验收记录所在提交（已打；已推送至 origin）
- 验收依据（均 lead 独立复跑或复核报告，exit 0）：
  - S05 最小官员：`tests/run_n1_officials_tests.gd` 83/0、模块宿主契约 `tests/run_n1_module_host_tests.gd` 41/0
  - S08 最小预算：`tests/run_n1_budget_tests.gd` 88/0
  - S06 最小 AI 国君：返修后 `tests/run_n1_ai_tests.gd` 112/0；真实 LM Studio 闭环 12/12（`qwen3vl-4b-instruct`，2026-12-30，`evidence/M2/live_lmstudio_2026-12-30.md`）
  - S07 最小天意闭环：`tests/run_n1_destiny_tests.gd` 142/0
  - M2 全量接线：`tests/run_n1_m2_full_wiring_tests.gd` 40/0；M2 集成：`tests/run_n1_m2_integration_tests.gd` 79/0
  - 回归：`run_lean_smoke.gd` 26/0、`run_w4_01_tests.gd` 621/0、`run_w1` 223/0
- 用户同时确认的事项：
  1. 下一步**先 M3**（S09 最小仓廪工程 ∥ S10 最小粮价与官市 → S11 三年集成与收口）；玩家可用版排在 M3 用户门之后。
  2. push：用户提供远端地址 `https://github.com/XCNPPP/Chunqiu-Chronicle-of-Heaven-s-Will` 后已执行——origin 已配置，合并远端 `a0e97ba`（LICENSE）后 main/n1-lean 同指 `c548a76` 并推送，标签全部推送成功（详见 git/TASKS.md）。
  3. LM Studio：保持现状并作为默认（`lms server start` 拉起 1234 端口，模型 `qwen3vl-4b-instruct`）；真实闭环需要用户在场确认模型加载。
  4. 未跟踪的 `*.gd.uid` 与 `N1_灰盒/后续修改方向参考/` 保留，不提交、不删除、不清理。
  5. `D:\AI做游戏\W4_01_dev_contract.md` 并入仓库：已移至 `docs/W4_经济核心B_财政工料工程市场/09_W4_01_实现契约.md`。
  6. `n1-lean` 合回 `main`（快进合并，无冲突）。
- 下一步：M3 批 S09（0.5–1.5 人日，可与 S10 并行）∥ S10（1–1.5 人日）→ S11（1.5–2.5 人日）；M3 用户门未过不做玩家入口/打包。
