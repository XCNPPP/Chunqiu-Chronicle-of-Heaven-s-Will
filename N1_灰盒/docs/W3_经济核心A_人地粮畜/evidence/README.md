# W3 · 证据计划与已落盘证据索引

> **状态（2026-12-27）：W3-01 已实现并实际运行落盘证据；七轮独立只读 QA：前六轮 FAIL 问题均已修、第七轮 PASS（无 P0/P1/P2），证据核对一致，W3-01 提交 `12276d3` + 哈希补记 `75b511e`，已由用户验收通过/关闭。W3-02 设计三轮审查收口后用户已确认 D-W3-02-01～07；规则层已实现并实际运行落盘证据：自测 613/0、采集自检 103/0、全量回归 1766/0；v2 五表合并哈希 `4581e115337e95ad6390c11b589a2e0b02b858ccf18a1152a015df147de8161f`，旧两表哈希不变。W3-02 独立运行态 QA 已 PASS（无 P0/P1；1×P2 已闭合）；用户 2026-12-27 明确“W3-02没有问题，验收通过”，W3-02 已验收通过并关闭，实现/数据/schema/测试/证据/文档已提交 `ab01c89`；W3 整体尚未完成，W3-03～09 由子代理开始/进行中，其证据行在未实际落盘前仍为计划。** 本目录的 W3-01 实测摘要见 `w3_01_summary.md` 与 `w3_01_initial_population_labor.json`（最新 JSON SHA-256 `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`），W3-02 实测摘要见 `w3_02_summary.md`（SHA-256 `9e8dc56ad54bf17266e6498fdad2de1dbaed1288fa5eb15a3eb71ee2d98154fd`）；独立 QA 复核记录见 [`w3_qa.md`](w3_qa.md)（W3-01 七轮与 W3-02 运行态 QA 进度如实登记）。不预填数字/哈希/截图冒充完成。

## 1. 实现后按步骤应产生的证据

| 步骤 | 证据文件（建议名，实现时按实际落盘） | 必须证明 |
|---|---|---|
| W3-01 人口与劳力 | **已落盘**：`w3_01_initial_population_labor.json`、`w3_01_summary.md`、`w3_01_test_output.txt`、`w3_01_regression_summary.txt` | 四国全表8地区/7类 cohort 单岁61桶初始可加载（38486口），每会话仅激活国2地区；`active_nation_id` 隔离、异国/篡改参数拒绝；月劳力容量/去向/合法短缺账/超龄拒绝；15→16、59→60、跨年多桶 shift/出生死亡余数进位/劳力比例分配；W1 v1 九键不动/W3Snapshot 两半/非法请求原子回滚/克隆隔离（详见 `w3_01_summary.md`） |
| W3-02 土地与作物 | **已实际落盘并提交 `ab01c89`（规则层实现，用户已确认 D-W3-02-01～07；独立运行态 QA 已 PASS（无 P0/P1；1×P2 已闭合）；用户 2026-12-27 验收通过并关闭）**：`w3_02_initial_lands.json`、`w3_02_crop_calendar_summary.json`、`w3_02_rotation_vs_continuity.json/.md`、`w3_02_seed_strict_vs_shrink.json/.md`、`w3_02_fallow_recovery.json/.md`、`w3_02_fertility_clamp_and_rounding.json/.md`、`w3_02_double_crop_vs_single.json/.md`、`w3_02_v2_interface_contract.json`、`w3_02_summary.md`、`w3_02_test_output.txt`、`w3_02_capture_output.txt`、`w3_02_regression_summary.txt`/`w3_02_regression_output.txt`（由 `tests/capture_w3_02_evidence.gd` + Godot 4.7.2 headless 真实运行生成；无 UI/截图） | 实测：8 地区 24 地块（会话 6 块，4在生冬麦/4休耕）；六作物日历/阶段/冬麦跨年/自然双熟窗与黄金表一致；种子**过渡账** `seed_store` 缩播成功记 `seed_shortfall` vs `strict=true` 整笔拒绝回滚；基准 harvest `W3-02_baseline` 用 `fertility_before`、连作粟/粟—菽—粟对照、肥力 0/1/99/100 夹取闭合、部分亩 ceil/floor、休耕带宽/同月再播仍连作/跨月清 streak、清田与麻纤维副产品；双熟冬麦→菽纸面基线（待 W3-03/04/06/09 校准）；地力 0..100→`fertility_factor_bp` 显式映射；跨 active_nation/非可耕/错窗/未熟/篡改快照拒绝与回滚；v1 旧路径不变。自测 613/0、采集 103/0、全量回归 1766/0；关键摘要见 `w3_02_summary.md` |
| W3-03 田间与灾害 | `w3_03_yield_breakdown_cases.json/.md`（足管理/误农时/旱/涝/虫/霜对照）、`w3_03_management_fertility_once.json` | YieldBreakdown 闭合：base 只按作物、suitability→fertility_factor_bp 映射→water_bp→management_bp（不含粪肥/追肥）→disaster_bp_remain→potential×area→gross→field_harvest_loss→net；水分用 points；常规水与急性灾害不重复；管理 shortfall 合法成功并致后果；舍入尾差审计 |
| W3-04 粮仓与损耗 | `w3_04_month_settlement_stocktake.json/.md`、`w3_04_harvest_overflow_vs_store_reject.json/.md`、`w3_04_harvest_fodder_split.json` | 四账户+白名单；FIFO 批次/账户守恒；自然损耗+陈粮叠加；`spoilage_loss` 唯一名；月结幂等；盘盈/盘亏恒等式；**harvest 合法超容成功 stored=空容、overflow_loss、清田一次提交 vs 独立 store 超容拒绝无半写**；seed/military/relief 禁止用途；工程粮 general/reason 预算；秋收岁末 relief 划转与不足；独立草料库不入粮仓四账户 |
| W3-05 膳食与缺粮 | `w3_05_deficit_chain_case.json/.md`、`w3_05_two_axis_cases.json/.md`、`w3_05_relief_order_case.json/.md` | 能量/蛋白两轴同时；菽双轴复合累计不漏能量、不因一轴满停；mp 换算与 `ration_overshoot`；先 general 后 relief、种子军粮锁定；同比例配给 r_bp 与最大余数；缺粮→营养→劳力/同国迁流/超额死亡事实链；日营养死亡与岁末常规死亡不双计；恢复不瞬满；赈济有效/无对照 |
| W3-06 畜禽 | `w3_06_livestock_cases.json/.md`（缺料越冬、粪肥肥田、役畜竞争、独立草料、角色转换等） | 六畜 young_female/male 年龄年桶、adult_*_breeding/other、draft_female/male；年度繁殖与余数进位；年末确定转役/转种 RoleAssignFact；役/种/幼不得屠；缺料四级优先级及同优先级按比例；三来源（放牧→独立草料→general 精料，人口口粮在精料前）；独立草料入库/超容成功溢损/月损/盘点；役用优先级；疫病病畜不产食；产物须真实产出才进 W3-05 两轴、易腐报废独立事实；粪肥需 `farm_fertility` 工日经 fertility 一次生效，无工无加成 |
| W3-07 水利工程 | `w3_07_water_cases.json/.md`（岁修足/欠账遇涝、渠/陂旱防洪对照、合法短缺/非法拒绝对照） | 四类资产效益及封顶；岁修工日+工程粮（general/engineering 预算，不动 seed/military/relief/口粮核心畜料）；**合法缺工缺粮部分执行成功记 WaterworkAllocationFact allocated/shortfall 与欠账**；只有非法请求回滚；新建足额成功/不足默认 `ConstructionShortfallFact` 无副作用/`strict=true` 拒绝；欠账跨年/失修减退/决口将田仓损请求交 W3-03/04 不双计/修复不凭空；重复幂等 |
| W3-08 报表与实验 | `w3_08_report_sample.json/.md`、`w3_08_shortage_attribution_*.json/.md`、`w3_08_scenario_experiment_*.json/.md` | ReportBuilder 只读、重复生成 byte 一致、不读无源 summary；粮流恒等式（含 harvest 溢损/账户/草料）；YieldBreakdown/人口/畜/水汇总与账本一致；ScenarioRunner 在克隆会话重放，原/实验双哈希，原 state/ledger/全部计数器哈希前后不变、事实数不增；缺粮归因分实际 vs 反事实且可运行 |
| W3-09 不变量与回归 | `w3_09_four_nation_3year_summary.json/.md`、`w3_09_seed_matrix_summary.json/.md`、`w3_09_three_shortage_cases.json/.md`、`w3_09_test_output.txt`、`w3_09_perf.txt` | 四国各自独立1080日无错/守恒/确定性重复；AC-11 四国×≥8种子（4校准+4验证分开）分布指标/校准-验证比较/表哈希；三个不同机制缺粮案例（因子/数量/责任/事实 id/独立克隆反事实双哈希）；全量 W1/W2/W3 回归；性能/内存/最大事实数实测；合法短缺 vs 非法请求反例全过 |
| 独立 QA | `w3_qa.md` | 只读复核自跑关键测试/反例/对照/基准/种子矩阵；PASS/FAIL 与 P0/P1/P2 处理记录；复核签名/日期 |

> 截图不是必需：W3 无新 UI；若后续用户要求真实窗口只读展示，再另做 W6/W8 或单独补证。当前计划不包含 W3 截图。

## 2. 证据规则

1. 只记录实际运行的命令/输出、种子、日期、提交哈希与测试总数（实测），不把计划或预览填成完成；测试失败也保留记录到修复通过。
2. JSON 证据必须来自规则/会话/报表真实运行（固定种子，含文件名/版本/生成方式/表哈希）；不手改数字；原始输出与摘要分开。
3. 对照必须有相同初态/种子仅改一个变量，并标明改了什么/没改什么；反事实只来自 `EconomyScenarioRunner` 的独立克隆，原会话哈希不变，报告必须标注“反事实实验”不与真实账混合。
4. 不泄密：无 API Key/绝对个人路径秘钥/模型凭据；不读取个人文件；只写入本工程允许的目录/temp；W3 不写 `user://` 存档。
5. 最终状态与哈希以提交和 W3 README 为准；本文件在实现过程中逐步补实际表，未完成时保持“未实现”标记。
