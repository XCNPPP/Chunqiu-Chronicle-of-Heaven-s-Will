# W3 · 已落盘证据索引与待落盘证据计划

> **状态（2026-12-27，W3-05/06 规则层实现后核对）**：W3-01～04 已实现并经用户验收通过关闭，证据已实际落盘。**W3-05/06 的 v6 规则层已实现，独立复审 PASS、待用户验收：`steps/W3-05` 与 `steps/W3-06` 的开发自测原始输出已落盘（W3-05 106/0、W3-06 126/0），既表示开发自测通过，也经独立复审复跑，独立复审已 PASS，尚待用户验收；W3-08 的 capture/报表等尚未实现，不预填。** **W3-07 水利工程 v1 已实现（2026-12-27 开发自测通过、独立设计复审与独立运行态测试复审均 PASS、待用户验收）：新增 `waterworks_v7.gd`、2 张表与 schema、`run_w3_07_tests.gd`（209/0）、`capture_w3_07_evidence.gd`（failed=0）及真实证据文件；独立设计复审与独立运行态测试复审均 PASS、待用户验收。W3-08/W3-09 仍为设计稿（用户已确认开发、尚未实现），不预填测试数/哈希/证据。** 2026-12-27 第二轮复审 P0-1/P2-1 已修复：v6 公开旧事务白名单拒绝真实 `kind="stocktake"`；月结先校验 `d==30`/合法年月再幂等返回（错误日期 `V6_SETTLE_DATE_INVALID`）。开发自测 W3-05 106/0、W3-06 126/0、旧 11 套 2549/0、13 套 2781/0，独立复审 PASS、待用户验收。 当前工作区有未提交实现改动（`economy_v6.gd`、4 张 v6 表与 schema、测试、证据日志）；无 `n1-w3` 标签，未合并/推送。实际测试命令为 Godot 4.7.2 headless；W3 无新 UI，截图不是必需。

## 1. 已落盘证据（实测）

| 步骤 | 实际文件 | 实测与核对 |
|---|---|---|
| W3-01 人口与劳力（已验收） | `w3_01_initial_population_labor.json`、`w3_01_summary.md`、`w3_01_test_output.txt`、`w3_01_regression_summary.txt` | 自测 **352/0**，W1/W2/W3 回归绿，七轮独立只读 QA 最终 PASS；提交 `12276d3`，哈希补记 `75b511e`。初态 `w3_01_initial_population_labor.json` SHA-256 `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`；`w3_01_test_output.txt` SHA-256 `11499f2644e79e96195fb5c5a2ef66c97c86b480322ad94fbcb2bb9694816eaf`。 |
| W3-02 土地与作物（已验收） | `w3_02_initial_lands.json`、`w3_02_crop_calendar_summary.json`、`w3_02_rotation_vs_continuity.json/.md`、`w3_02_seed_strict_vs_shrink.json/.md`、`w3_02_fallow_recovery.json/.md`、`w3_02_fertility_clamp_and_rounding.json/.md`、`w3_02_double_crop_vs_single.json/.md`、`w3_02_v2_interface_contract.json`、`w3_02_summary.md`、`w3_02_test_output.txt`、`w3_02_capture_output.txt`、`w3_02_regression_summary.txt`、`w3_02_regression_output.txt` | 自测 **613/0**、采集自检 **103/0**、全量回归 **1766/0**；v2 五表合并哈希 `4581e115337e95ad6390c11b589a2e0b02b858ccf18a1152a015df147de8161f`；独立运行态 QA PASS；提交 `ab01c89`、收口 `44d8e40`；用户验收关闭。`w3_02_summary.md` 是采集时区冻结摘要（SHA-256 `9e8dc56ad54bf17266e6498fdad2de1dbaed1288fa5eb15a3eb71ee2d98154fd`），内含“W3-03 后未接入/未验收”等历史表述，**不改内容、不重写哈希**；当前状态看本表与 W3 README。 |
| W3-03 田间管理与灾害（已验收） | **实际落盘**：`w3_03_evidence.json`、`w3_03_evidence.md`、`w3_03_test_output.txt`、`w3_03_regression_summary.txt` | 自测 **449/0**；十套回归 **2215/0**（W1 223、W2-01～06 60/99/103/102/150/64、W3-01 352、W3-02 613、W3-03 449），exit 0；`w3_03_evidence.json` 的 v3/v2 table hash 与 `w3_03_evidence.md`/回归摘要一致；提交 `affc7c1`；独立双审 PASS、用户验收关闭。旧建议名 `w3_03_yield_breakdown_cases.json/.md`、`w3_03_management_fertility_once.json` **未采用/未落盘**，实际名以上列四份为准。 |
| W3-04 粮仓与损耗（已验收） | `w3_04_granary_evidence.json`、`w3_04_test_output.txt`、`w3_04_capture_output.txt`（另有独立 QA 记录于 `w3_qa.md`） | 自测 **334/0**；采集 exit 0、表哈希 `68fadf5f7feed3085f3da19045cbfd963492c657fd9398cf3a89779d424e221e`、overflow=1、roundtrip=true；`w3_04_capture_output.txt` 记录 `day30` 往返/顺序违例回滚/幂等重复、真实 POSTED 籽粒收获、PENDING 回滚被拒、满仓 overflow、hemp fiber/旧 v3 兼容等；提交 `4a9e075`；独立双审 PASS、用户验收关闭。**全 11 套回归 2549/0 有独立复跑记录于 `w3_qa.md` §12 与 `steps/W3-04_粮仓与损耗.md` 实现记录，但未单独落盘聚合日志**（逐套日志相加为 2549；待补存则作为 P2 文档改进，不影响已核实测试数/验收）。 |
| **W3-05** 膳食营养与缺粮后果（规则层已实现，独立复审 PASS、待用户验收） | `w3_05_test_output.txt` | 开发自测原始输出 **106/0**（`W3-05 RESULT passed=106 failed=0 total=106`），SHA-256 `8fe45b9eddfb95691ba0d09420389a097dcb8b3c2ddebe828a64801c9e98e7ba`；开发自测并经独立复审复跑，尚待用户验收。 |
| **W3-06** 畜禽（规则层已实现，独立复审 PASS、待用户验收） | `w3_06_test_output.txt` | 开发自测原始输出 **126/0**（`W3-06 RESULT passed=126 failed=0 total=126`），SHA-256 `5d87931b7c6c0d7a8a2aa70b98c422d0b29eb0da718150a7ae022d507f2b6b2d`；开发自测并经独立复审复跑，尚待用户验收。 |
| W3-04 前的十套回归摘要 | `w3_03_regression_summary.txt` | **历史范围**：十套 2215/0；不含当时尚在修复的 W3-04。当前全套数字以 W3-04 的 2549/0 与 QA §12 为准，不把 2215 当全套最终数。 |
| **W3-07** 水利工程 v1（已实现，开发自测通过、独立设计复审与独立运行态测试复审均 PASS、待用户验收） | `w3_07_test_output.txt`、`w3_07_capture_output.txt`、`w3_07_evidence.json`、`w3_07_summary.md` | 开发自测原始输出 **209/0**（`W3-07 RESULT passed=209 failed=0 total=209`），SHA-256 `13e30411a52fd94f0d2f6302c2fd272be7d1fc004eaf397aab1ea1368cad56b0`；采集原始输出失败 0（`W3-07 CAPTURE result failed=0`），SHA-256 `5323a00e111ab2ada41367f7deecf89b548475ba1f610f5e3f501e00273c7789`；采集 JSON SHA-256 `21d96c742ac2cabb6f3ca78c2020103763137ae017be6b4c62545eb7110cc031`，摘要 SHA-256 `e62798e507a1c844183fabe77404d5c5b32e9d90cfc65cbcf68cd400b1d717e8`；`table_hash=7134788bdb7c4c805a1b8b025c7eb7d7b7fba389580742da01cd46bb22eb0d84`、`waterworks_hash=9b86678c8d3e4a668de943f74a890d9fb816a5d2816ad2973e49cc0dd6c78488`；独立设计复审与独立运行态测试复审均 PASS，仍待用户验收。 |
| 独立 QA/审查 | `w3_qa.md` | 记录 W3-01 七轮、W3-02 运行态 QA PASS、W3-03/04 独立复审与全量复跑、残边界；当前状态以其 §11/§12 与 W3 README 为准。 |

> 以上实测来自仓库源码/JSON/已有原始输出/哈希的独立核对。历史摘要（尤其 `w3_02_summary.md`）里“后续步骤未接入/未验收”等句子保留当时事实，不表示当前；不能拿历史摘要当作 W3-03/04 状态，也不能篡改已冻结证据去“同步”。

## 2. W3-05/06 v6 与 W3-07 v1 已落盘日志及 W3-08/09 证据计划

- W3-05 v6（规则层已实现，独立复审 PASS、待用户验收；开发自测并经独立复审复跑日志见本文件 §1）：城级两指标（`satiety/diet_health`）月结、口粮/肉食池分配、低分无人口/劳力/迁徙后果、v6 状态/快照/重演；牛粮加成钩子只接真实普通 harvest 路径（冻结 `_stage_production` 无自动收获）；**不再有**旧两轴/`mp`/逐人营养/死亡/流民/赈济队列证据。独立复审已完成 PASS；用户验收与 capture 尚未完成，不预填。
- W3-06 v6（规则层已实现，独立复审 PASS、待用户验收；开发自测并经独立复审复跑日志见本文件 §1）：六畜纯头数、唯一人工（残余 `pasture_herding` priority=3）、月产肉/蛋/羊毛/牛皮/箭羽/粪肥/服务、独立马场/羊毛库存/冬季军需、狗捕猎独立 RNG（实际状态在 `w3_extra.v6.rng`）、`set_livestock` 免费瞬时、缺料不减头/不死亡；**不再有**旧分性别年龄/繁殖/役用/屠宰/草料精料/疫病证据。独立复审已完成 PASS；用户验收尚未完成，不预填。
- W3-07 水利 v1（已实现，开发自测 209/0、采集 failed=0，见 §1）：v1 只做 L1 标量模板，含修建/岁修、合法短缺、淤塞/失修/决口、双哈希/幂等索引、`built_ym` 当前月受益查询和 v4→v6→v7 显式迁移；独立设计复审与独立运行态测试复审均 PASS，仍待用户验收。
- W3-08 只读报表/克隆反事实（v4 部分、v6 全旧域、v7 校验后 R7 not_available；Runner 仅 v6、AC-11 B/C/D 合法公开案例）、W3-09 全 W3 不变量/回归/四国三年/结构反事实案例/性能：均尚未实现，证据文件名/数量以定稿设计稿的验收与证据清单为准（不预填）；五稿确认前的独立设计/测试复审 PASS 仅是**设计审查历史结论**，不等于实现/证据/验收通过。
- 未见实际运行前，W3-08/09 不得新增“已通过/已落盘”的数字、哈希、截图或聚合汇总；实现后在本表补真实文件/哈希/命令/测试数，并如实记录失败与修复。W3-05/06（106/0、126/0）与 W3-07（209/0）已落盘开发自测原始输出；W3-05/06 已独立复审 PASS 待用户验收，W3-07 独立设计复审与独立运行态测试复审均 PASS、待用户验收，均不表示用户验收。

## 3. 证据规则（有效）

1. 只记录实际运行的命令/输出、种子、日期、提交哈希与实测总数；不把计划/预览当完成；失败记录也保留。
2. 证据来自真实规则/会话运行（固定种子，含版本/生成方式/表哈希），不手改数字；原始输出与摘要分开；已冻结摘要不改哈希。
3. 对照同初态同种子仅改一个变量；反事实在独立克隆会话运行，原 state/ledger/计数器哈希前后不变，实验带独立 ID/标记；报告不把反事实混入真实账。
4. 不泄密（无 Key/凭据/个人路径）；不改 `user://` 存档；只写工程允许目录/temp。
5. 最终状态与哈希以 W3 README/提交/步骤实现记录为准；本次文档修订不动代码/数据/schema/测试/证据文件，不改写已落盘的自测原始输出。
