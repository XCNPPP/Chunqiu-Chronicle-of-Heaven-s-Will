# 更新记录（CHANGELOG）

本项目采用“可玩版本号 + 阶段标签”的方式管理。规则/数据变更须能对应到一次提交或标签。

## [n1-lean-m3] — 2026-12-30 — N1 收口 M3（S09 仓廪工程 / S10 粮价官市 / S11 三年集成与收口）验收并发布（commit `6900663`，轻量标签 `n1-lean-m3`，已合并 `main` 并推送；S11 门禁 180/0/180，exit 0；用户裁决接受现状不优化，真实 LM Studio 12/12）

- **范围与依据**：按 `N1_灰盒/docs/N1_收口_降本增效/steps/S09_最小仓廪工程.md`、`S10_最小粮价与官市.md`、`S11_三年集成与收口.md` 与设计文档包 `M3/00`–`M3/04`，在 `n1-lean` 分支完成 M3 三项：S09 最小仓廪工程（W4-04 N1-min，`granary` 0→3 级，`works_start` + 逐日力役 + 完工 receipt）、S10 最小粮价与官市（W4-05 N1-min，每地区 `grain_price_bp` 确定性月更 + `market_buy`/`market_sell` 仅粮）、S11 三年（1080 日）固定种子主链集成/不变量/确定性/读档续跑/只读扫描/性能/证据收口。
- **新增/改动文件（工作区现状，未提交）**：新建 `N1_灰盒/godot/scripts/w4/w4_works_min.gd`、`N1_灰盒/data/w4/w4_works_v1.json`、`N1_灰盒/godot/scripts/w4/w4_market_min.gd`、`N1_灰盒/data/w4/w4_market_v1.json`、`N1_灰盒/tests/run_n1_works_tests.gd`、`N1_灰盒/tests/run_n1_market_tests.gd`、`N1_灰盒/tests/run_n1_three_year_tests.gd`、`N1_灰盒/docs/N1_收口_降本增效/M3/00`–`04`、`N1_灰盒/docs/N1_收口_降本增效/evidence/M3/*`；改 `N1_灰盒/godot/scripts/economy/w4_session.gd`、`N1_灰盒/godot/scripts/readmodel/n1_read_model.gd`、`N1_灰盒/godot/scripts/readmodel/n1_session_factory.gd`、`N1_灰盒/godot/scripts/w5/w5_min_session.gd`（F3 类型归一化）与文档（`N1_灰盒/README.md`、`docs/README.md`、`docs/N1_收口_降本增效/README.md`、`04_执行任务板.md`、新增 `backlog_after_lean.md`）。
- **门禁结果**：S09 `tests/run_n1_works_tests.gd` **429/0**（exit 0）；S10 `tests/run_n1_market_tests.gd` **495/0**（exit 0）；S11 `tests/run_n1_three_year_tests.gd` 最终 `N1-THREE-YEAR RESULT passed=180 failed=0 total=180`、`N1-S11 RESULT passed=180 failed=0 total=180`，**exit 0**，`wall_ms=1185500`（采集器 WALL_S=1186.4，约 1186s；A3 总验收独立复核运行）。回归矩阵 33 脚本中 32 个 exit 0；`run_n1_offline_year_tests` 在采集器内超时 exit -1（55.9s 无 RESULT），**单独重跑 exit 0、112/0/112（约 57s）**，归类采集器耗时上限/环境，非断言失败。**A3 总验收（lead）**：独立复跑三年门禁 180/0/180 exit 0（wall_ms=1185500，run_day 累计 194811ms），快测 lean_smoke 26/0、w4_01 621/0、works 429/0、market 495/0 全 exit 0；diff 审计无越界；`S11_report.md` 定稿；D2 文档收口（README/04_执行任务板/收口 README/backlog 新建）。T4 原件留档 `evidence/M3/S11/regression/t4_final_195093ms/`。
- **F3 修复（3 条类型保真缺陷）**：`N1_灰盒/godot/scripts/economy/w4_session.gd`（`create_w4`，L115–122）对 `FiscalV1.POLICY_KEYS` 标量整值 float 归一为 int；`N1_灰盒/godot/scripts/w5/w5_min_session.gd` 同步归一化。`containers.fiscal_v1` 的 `tables_hash` canonical 序列化由 `200.0` 变 `200`（预期内，连续/恢复两侧一致、回归全绿）。快照 sha256：seed42 `b30aa90c0b502d06f134ab86212241094ba421c86c852901d4d574efc26440fb`、seed7 `4905559220112d282e876a2741b95c55e0a8d8f2c1d4f3da98ceead9186e6815`、seed2025 `ffeca2f1549086101a855ba8d48715a6fdcbb8dbcd5b1842062fdae7c0396d04`。
- **性能（S13）**：`tests/run_n1_three_year_tests.gd` 两条性能断言（原 T3 自设硬门）经 lead 按 S11 卡 §6「实测/记录」口径裁定为记录项，断言计数仍为 180、其余 178 项未动；实测 seed42 `run_day` 累计 **194811ms**（avg 180.38ms/日，max 6274ms @-768/12/29，wall_ms=199272），**未达 S11 卡建议目标 30s**，用户已裁决接受现状、不进行性能优化（BL-01/BL-02 留 backlog）；总墙钟约 1186s 仅记录。
- **证据**：`N1_灰盒/docs/N1_收口_降本增效/evidence/M3/S09_report.md`、`S10_report.md`、`S11_report.md`；`evidence/M3/S11/{RESULTS.md,three_year.log,three_year_console.log,perf.txt,hash.txt,static_scan.txt,regression_matrix.log,F3_fix_summary.md}`；`S09/`、`S10/` 下 impl_summary/test_summary/日志/ui_scan。
- **披露项**：① 初始夹具两处 `initial_treasury_grain_he=3000`（合法夹具，不改 data）；② 读档续跑切点 720 日（M3/04 建议 540 日）；③ headless 环境无页面截图（≥6 页 1280×720）与人工目视；④ 真实 LM Studio 已于 M3 用户门时点验证 12/12（`qwen3vl-4b-instruct`，elapsed_ms=4833，日志 `evidence/M3/live_lmstudio_2026-12-30.log`）；离线/mock 测试仍保留；⑤ 范围外未做：W2-03/W4-03/W4-06、完整 W5/W6/W7、地图新层、正式美术、生产链、外交/军事/礼制深度。
- **Backlog（候选）**：新建 `N1_灰盒/docs/N1_收口_降本增效/backlog_after_lean.md`（性能优化、UI 截图/人工目视、真实 LM Studio 只读验证、W2-03/W4-03/W4-06、完整 W5/W6/W7、地图新层、正式美术、生产链、外交/军事/礼制深度、回归矩阵采集器超时、文档漂移治理、待用户裁决的未达项）。
- **红线/停点**：本轮只做 N1-min 缩裁范围，未改 W4-01 公式与 621 条旧断言、未改 W1/W2/W3 旧断言、未新增 UI 写入口/玩家入口/打包/真实 LLM/网络、未改 `*.gd.uid`；发布：**已 git commit `6900663` → 轻量标签 `n1-lean-m3` → 快进合并 `main` → 推送 origin**（用户 2026-12-30 裁决「接受现状，不进行性能优化运行真实LM STUDIO，合并，发布」）；A3 总验收（lead）已完成；真实 LM Studio 12/12。

## [w3-01-impl] — 2026-12-26 — W3-01「人口与劳力」实现（提交 `12276d3`；自测 352/0；七轮独立只读 QA 最终 PASS；停在用户 W3-01 抽检）

- **范围与依据**：用户确认修订后的 W3 文档（D-W3-01～12 全部按建议）并指示开始 W3-01。实现严格限于 W3-01 人口/劳力/经济会话骨架；W3-02～09 未开始。
- **新增文件**：`godot/scripts/economy/economy_core.gd`、`economy_loader.gd`、`economy_session.gd`；`data/w3/w3_population_params.json`、`data/w3/w3_regions.json`；`data/schema/w3_population_params.schema.json`、`w3_regions.schema.json`；`tests/run_w3_01_tests.gd`、`tests/capture_w3_01_evidence.gd`；`docs/W3_经济核心A_人地粮畜/evidence/w3_01_*` 与 `w3_qa.md`；同步 W3-01 步骤卡、W3 README/任务清单/版本说明/证据索引与上层状态。
- **功能口径**：四国各 2 地区；7 类居民（农/工/商/士/吏/役/流民）× 男女 × 单岁 61 桶 × 户结构，W3-01 初始 4 国 38486 口（9648/10331/9431/9076）；每月先按 seed 冻结田亩/季节因子，按整数向下取整算 raw/available/domestic/remaining 工日；请求按固定顺序比例分配，合法短缺成功入账，非法请求整笔回滚（request/fact id 不跳号、session 与原快照不变）；同国 15 类迁移、隐户/归户、岁末 births→deaths→age_advance→newborns/households 顺序；幂等、克隆隔离、`W3Snapshot` 外包装不改 W1 九键契约；W3-01 不接 UI/存档/LLM。
- **自测与证据**：`run_w3_01_tests.gd` 最终 **352/0**（退出码 0；369 行、PASS=352、FAIL=0、耗时约 2–3 分钟，含真实 65536 条历史容量边界）；W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0 全绿（全部退出码 0）。`capture_w3_01_evidence.gd` `EVIDENCE_OK`；证据 JSON `3dd4c28ab40742061b4fabd1842003e24d4997a2f406d0dbcc7bb30b6ddb9387`（45671 字节），QIN 三年人口 9811→9940→10010、事实 1285→2657→4133；表哈希 `30116b82…`；测试日志 `11499f26…`（22957 字节）、回归摘要 `05a2751c…`（481 字节）。
- **独立只读 QA（`qa-w3-01`）**：首轮 FAIL（1×P0、2×P1、1×P2）→ 修复 286/0；第二轮 FAIL（1×P0、2×P1、1×P2）→ 修复 304/0；第三轮 FAIL（1×P1、1×P2）→ 修复 319/0；第四轮 FAIL（无 P0、2×P1：当前日期未绑 W1 真实日、月份结转后历史账本脱锚；P2：demand 排序）→ 修复 331/0（`labor_archive` 全历史对账、事实日期不得晚于 W1 时钟、两端规范排序）；第五轮 FAIL（无 P0、1×P1：`labor_archive` 写入端与快照 65536 上限不一致导致合法会话自身快照不可恢复；1×P2：归档同月顺序未重验）→ 修复 343/0（每地区 `labor_archive + labor_month.demands` 合计上限 `MAX_LABOR_HISTORY_ENTRIES=65536` 在写入/月结/校验一致，超额 `LABOR_HISTORY_LIMIT` 原子拒写；归档月份非降序 + 同月 `_demand_less` 重验；新增 12 条含真实 65536 边界回归）；第六轮 FAIL（无 P0、1×P1：直接内核写入口接受非法 day=0/31，且能写出自身快照无法恢复的状态）→ 修复 352/0（`_write_date_error`/`_write_period_error` 统一校验格式与当前账期，`apply_transaction`/`request_labor_allocation`/`transfer_people`/`year_end_population` 写入前检查，非法日期/错账期不耗游标、不写账本、不动状态；新增 9 条回归）；**第七轮 PASS（无 P0/P1/P2，仅 W3-01）**：独立实跑 352/0、W1/W2 回归全绿、日志/证据哈希与文档一致、第六轮反例关闭且历史反例未回归。全七轮记录见 W3 `evidence/w3_qa.md` 与 `steps/W3-01_人口与劳力.md` §9。
- **有限边界如实声明**：每地区每会话 `labor_archive + labor_month.demands` 上限 65536 条；满额后新月申请拒绝；账本/归档对账保证快照自洽与日期不晚于当前日、规范排序，但**不是 MAC/哈希链**，不能防止同时自洽重写全部 state/archive/ledger/游标；同月内不晚于当前日的较早日期可视为早期申请，不宣称存档级防篡改。W3-01 容量/边界不是 W3 整体验收。
- **红线/停点**：未修改 W1/W2 既有文件、数据、夹具、测试或历史验收结论；无 W3 UI/截图，未接存档/模型，未打 `n1-w3`、未合并 `main`、未推送。W3-01 独立只读 QA PASS 后提交实现/测试/证据/文档为 **`12276d3`**（`feat(W3-01): implement population and labor core`；本文档补记在紧随的 `docs(W3-01)` 提交），停在用户 W3-01 抽检，未开始 W3-02。

## [w3-docs-review-v2] — 2026-12-26 — W3 设计文档独立审查修订（仅文档；仍待确认修订后的 D-W3，未开工）

- **范围与触发**：用户 2026-12-26 要求编写 W3 文档并结合 `D:\AI做游戏\资料库` 设计。初版文档包提交为 `74c1b3c`（建包+状态同步）与 `33c6631`（口径统一/哈希补记）。本轮在不改变用户目标、不砍九步范围与六畜骨架的前提下，用独立只读子代理对真实 W1/W2 契约、W2 文档与 W3 文档逐条做实现前复核；所有采纳/部分采纳/暂不接受项记录于 `N1_灰盒/docs/W3_经济核心A_人地粮畜/07_W3独立设计审查与处置记录.md`。
- **关键修订（文档承诺与真实契约对齐）**：① W1 契约/状态包不原地改；W3 通过新 `W3State` 外包装+适配器持有原 `state`（并保留透明存档替换空值策略）以兼容 W1 既有存档；② 粒级从 16 桶/岁改为**单岁 61 桶**并钉死 `±1` 误差、丢粮容器、逐桶边界，取消假 10 万人规模承诺；③ 明确区分**合法短缺（成功状态，粮食/资金/劳力可为负并触发后果）** 与**请求非法（类型/范围/引用/无权限，原子回滚）**；④ 膳食用能量+蛋白两轴（取消旧“3 类→1 主粮”映射），明确菽/豆与五谷的份数、折算与口粮口径，订正“千人”量纲；⑤ 六畜按牛/马/羊/豕/犬/鸡分组，**草料独立核算**，肉/奶/蛋/役用/粪肥/资产分列且钉死单位与换算；⑥ 工程费按预算/累计/余额/应付与 `reason` 分离，允许合法欠费停工/恢复；⑦ 报表/账本与克隆实验分离，`w3_report.json` 只由原状态派生、不作为第二写入口，克隆快照定义与确定性测试分离；⑧ 验收 AC-W3-11 扩为**四国×不少于 8 种子**，新增游标/幂等/版本/快照/反例断言；⑨ 工期由初估 5–8 天如实上调为**约 12–13 工作日**（实现约 10.5 日 + 独立 QA/收口缓冲 1.5–2.5 日），不砍九步与六畜骨架；⑩ 文档同步标明“初版→独立审查修订稿 v2、待用户重新确认”，不把旧 D-W3 建议表述成已确认口径。
- **同步文件**：`W3_经济核心A_人地粮畜/` 的 README、00 任务清单、00 数据与数值口径、01 待确认事项、02 红线、03 验收标准、04 版本控制、05 接口与文件影响清单、06 资料依据、steps/W3-01～09、evidence/README 与新增 `07_W3独立设计审查与处置记录.md`；上层 `N1_灰盒/docs/README.md`、`N1_灰盒/docs/00_本轮任务清单.md`、`N1_灰盒/README.md`、根 `README.md` 同步为“独立审查修订稿、仍待确认、未开工”。
- **提交**：初版设计包 `74c1b3c`、口径统一/哈希补记 `33c6631`；独立审查修订提交 **`3cc3d10`**（`docs(w3): revise design after independent review`，24 文件仅文档/状态/本 CHANGELOG；本哈希后由紧接的哈希补记提交回填）。
- **红线**：仅改设计文档与状态文本；**未新增/修改 W3 代码、数据表、schema、测试、夹具、截图或任何 W1/W2 既有文件/历史验收结论**；未启动 `W3-01`、未打 `n1-w3`、未合并/推送。
- **停点**：等待用户审阅修订后的 D-W3-01～12 并明确确认后，才按九步开始 `W3-01` 实现；不自动开工。审计处置与遗留问题见 `07_W3独立设计审查与处置记录.md`。

## [n1-w2-accepted-w3-docs] — 2026-12-26 — W2 用户验收通过（`n1-w2`）；W3 只建设计文档包（结合资料库；待确认 D-W3，未开工）

- **用户验收 W2**：用户 2026-12-26 回复“验收通过，开始编写W3文档，需要结合文件夹‘D:\AI做游戏\资料库’下的资料，进行设计”。W2-06 与整个 W2 验收通过并关闭；已创建轻量标签 **`n1-w2` → `01ddefc`**（分支 `n1-greybox`，未合并 `main`、未推送）；W1 `n1-w1`→`31fe4a4`、`v0.2.0` 未移动。W2-06 最终：S1 `ebf24ac` / S2 `10719d9` / S3 `508fd83` / S4 `1394c1c` / 哈希补记 `01ddefc`；最终回归 W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 150/0、W2-06 64/0；独立 QA PASS，P2-1 双口径（参考视口 236 / GameShell 实显 196）用户已知情验收。
- **W3 只完成设计文档、零实现**：新建 `N1_灰盒/docs/W3_经济核心A_人地粮畜/`（README、00_W3任务清单、00_W3数据与数值口径、01_W3待确认事项、02_W3注意事项与红线、03_W3验收标准、04_W3版本控制与提交说明、05_W3接口与文件影响清单、06_参考资料与设计依据、steps/W3-01～09 九份、evidence/README 证据计划）。**未新增 W3 代码、数据表、测试、截图或存档；W3-01 起未开工。**
- **W3 设计依据**：实读 `D:\AI做游戏\资料库` 的 national-simulator、ClawVillage、zhanguo、village-dominion 参考总结与 `01_按开发环节查询.md`，结合 `正式版规划` 的 W3 范围/W1-W2 既有契约；采用确定性整数定点+单一规则写入口+公共账本/事实归因，取参考项目的账本/确定性/测试避坑，并明确不照搬其硬编码/挂表不用/空壳/计数漂移等反模式（详见 06）。
- **W3 关键建议（D-W3-01～12 待用户拍板）**：公廪共同体口径、`合`为粮基单位/状态禁 float/新 `w3_*.schema.json` 不改 W1/W2 schema、6作物（粟黍菽麦稻麻）与农时/轮作/地力、月度天气旱涝虫霜与单产因子链、仓容/四账户/FIFO 陈粮/损耗/盘点账实差、能量＋蛋白两轴膳食→营养→劳力/流民/超额死亡、六畜（牛马羊豕犬鸡）役用繁殖越冬疫病粪肥还田、四类水资产修建/岁修欠账/淤塞决口、4国×2地区×3地块初始规模、W3 只做只读报表不接 GameShell/W2/守卫、确认后 W3-01→09 顺序实现并最终独立 QA、用户验收 W3 后才打 `n1-w3`。
- **状态同步**：N1 `README`、`docs/README`、`docs/00_本轮任务清单`、W2 `README`/`00`、W2-06 `README`/`00`/`04`/`evidence README`/`w2_verification`、根 `README` 登记 W2 用户验收通过、`n1-w2` 标签与 W3 仅文档待确认状态；不改 W1/W2 代码/测试/夹具/既有历史 QA 结论。文档初版提交 `74c1b3c`（含本文档包、状态同步与 `[n1-w2]` 验收登记）；随后统一 D-W3 口径（单国激活/六畜名单/粮支取优先级/水利工程粮与一次性小工程/W3-09 合计规模）并做哈希补记，单独提交。
- **停点**：**只完成 W3 设计文档；等待用户确认 D-W3-01～12，确认后才开始 W3-01 实现**；不合并 `main`、不推送、不打 `n1-w3`、不开始 W4。

## [n1-w2-06] — 2026-12-26 — W2-06 性能可读性与验收证据（实现/取证/独立 QA PASS/S4 收口；停在 W2-06 用户抽检点）

- **用户确认开工**：用户 2026-12-26 确认“W2-06 文档确认，D-W2-06 全部按建议，开始 W2-06”；D-W2-06-01～08 按建议执行，开工前基线 `27bf1ee`。
- **提交**：
  - S1 `ebf24ac` — `W2-06: improve readability of legend and map labels`（`map_preview_screen.gd` 图例字号 20/14/12px + `LegendScroll` 内部纵向滚动 + 错误态脱开滚动；`map_layer_renderer.gd` 地图标签按缩放 [14,16,18]px、季候徽标 14px、修复 region 分支局部字号串用；同步 W2-03 tooltip 夹紧断言与 W2-05 合法图例滚动计数/断言 149→150）。
  - S2 `10719d9` — `test(w2-06): add performance harness, 60s measurement and regression runner`（新增 `tests/helpers/perf_stats.gd`、`capture_w2_perf.gd`、`run_w2_06_tests.gd`、`run_w2_all.ps1`、`run_w2_perf.ps1` 及 `.uid`；非 headless 60s 性能采集）。
  - S3 `508fd83` — `W2-06: add final screenshots and acceptance evidence`（`capture_w2_06.gd`(+uid)、26 张最终 1280×720 PNG（Git LFS）、`w2_perf_stress.json`/`w2_perf.md`、`w2_readability.md`/`w2_tests.md`/`w2_readonly.md`/`w2_verification.md`（S3 自验版）、`evidence/README.md`；首轮误滚到底的四季截图已修正重拍，删除冗余重复的 `w2_settings_diagnostics.png`，最终 26 张）。
  - **S4 收口提交**：`1394c1c` — `W2-06: record independent QA pass and close acceptance docs`（仅文档/状态/CHANGELOG；独立 QA 报告落盘、最终验收核对表、各层状态与哈希同步；最终哈希由紧接的哈希补记提交回填）。
- **S1 可读性结果**：图例标题 20px、正文/项 14px、色块 12px、来源自动换行；图例内容改为 `LegendScroll` 内部滚动（带既有 `n1_readonly_action=scroll_view` 白名单元数据，不新增动作类型/写操作；错误态从树中摘除，scroll=0）；地图标签按 1×/2×/3× 为 14/16/18px、季候徽标 14px；11 层顺序/开关语义、夹具/核心/入口未改；18 项静态 + 9 项图例滚动运行期断言通过；W2-03 仅 tooltip 夹紧落点避开全高图例，语义不变。
- **S2 性能实测（真实 GameShell `main.tscn`，1280×720，非 headless，完整 stress 236 实体/12 类/11 层全开）**：预热 2.0s + 采样 60.015s/3601 帧（5×12s 周期）；平均 **60.001 FPS**（≥30 门槛且 60 目标命中）、P95 **16.759ms**（≤33.3ms）、P50 16.666/P99 16.805/max 17.382ms、>33.3ms 帧 0、100–250ms 尖峰 0、>250ms 长帧 0；静态内存 112,283,301→113,047,451 B，增长 **764,150 B（0.681%）** < 5,614,166 B，四点非单调持续上升；脚本错误 0/崩溃 0、wrapper exit 0、stderr 空、`gates.overall_ok=true`、`perf_optimization_done=false`（未专门做性能优化）；真实自动动作完成：缩放 20 次覆盖 1/2/3×、water/settlements/labels 各关/开 15 次、6 类实体选 30 清 30、四向平移，`actions.all_ok=true`。
- **可见实体双口径（P2-1，须用户验收知情确认）**：≥220 绑定 W2-02 参考视口 1214×556、中心(896,512)、1× → **236**（W2-02 基线测试未改）；GameShell 1280×720 实际地图视口 1026×517、同中心/1× → **196**；性能数据全部来自真实外壳实跑，未改夹具/窗口/图层去凑数。独立 QA 裁定：既有布局下“1280×720 外壳实显 ≥220”与“不改窗口/外壳/夹具/图层”数学上不可兼得，属需求口径冲突而非实现/证据缺陷，真实外壳仍为 236 完整实体的高密度压力，性能结论成立，列为 **P2-1 非阻断**；不得把 236 写成外壳实测或把 196 写成 220；用户验收时请确认“≥220 绑定参考视口”口径；若需求方要求 1280×720 外壳实显 ≥220，须修订 AC 文字或另立范围变更，不在 W2-06 擅改基线。
- **S3 最终截图/回归**：`capture_w2_06.gd` 非 headless 退出码 0、stderr 空、`SHOTS_TOTAL=26`、**59 通过/0 失败**，全部 1280×720、全部 Git LFS；覆盖 8 页（设置含只读模型占位+启动诊断首屏）、图例滚到底、地图 1×/2×/3×、图层关闭、悬停、town/field/project/army 四类详情、四季、stress 含滚动、错误态与恢复；四季/错误注入为内存夹具副本/测试 loader，并在底栏与 README 明示，不改磁盘夹具；旧步骤证据保留。
- **全量回归（`run_w2_all.ps1`，最终独立 QA 复跑一致）**：runner exit 0、总判定 PASS；W1 **223/0**、W2-01 **60/0**、W2-02 **99/0**、W2-03 **103/0**、W2-04 **102/0**、W2-05 **150/0**（S1 起 149→150：初期/清选/恢复/选中新增合法 `LegendScroll` 滚动计数与断言，未删弱断言、未扩白名单）、W2-06 **64/0**（29 性能 helper + 8 项 W1 三年/1080 日空年冒烟（finished=true、终局 `-767-01-01`、不写 `user://n1_greybox`）+ 18 可读性静态 + 9 图例滚动运行期）；全退出码 0、无预期外 `ERROR/SCRIPT ERROR/Parse Error`。
- **只读红线复跑**：`scan_project` UI=19/scene=3/readmodel=2/entry=2 共 26 文件、violations=0，白名单仅既有 `boot_diagnostics.gd` 与 `w2_view_provider.gd`；运行期初始/选中/清选/重试恢复=20/21/20 动作、9 滚动、18 滚动条，错误态 scroll=0；夹具/用户目录/旧存档哈希与存在状态不变量通过；未改 core/夹具/schema/入口/v0.2/W2-05 守卫/白名单。
- **独立只读 QA（`qa-w2-06`）**：**PASS，无 P0、无 P1**；独立复跑全量 223/60/99/103/102/150/64、独立非 headless 复拍 26 张/59 通过/0 失败/13.3s/复拍字节与提交一致、独立复算可见数 236/196/208 与 JSON 一致、核 LFS/范围/合并/标签/工作树；P2-1 口径冲突（非阻断、须用户知情）、P2-2 两组预期重复哈希（默认画面三张、S1/终稿滚到底，确定性一致，README 已说明）、P2-3 QA 文档待落盘（已随 S4 落盘 `w2_qa.md` 与最终 `w2_verification.md` 关闭）。完整报告见 `N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-06_性能可读性与验收证据/evidence/w2_qa.md`。
- **S4 收口（仅文档）**：`w2_qa.md` 落盘；`w2_verification.md` 转最终版（AC-W2-06-01 PASS 附 P2-1 口径、02–05 PASS、06 独立 QA PASS、07 收口完成、08 停用户验收；W2 总验收映射）；W2-06 `README/00–05`、`evidence/README.md`、`w2_readability.md`、`w2_perf.md`、`w2_tests.md`、`w2_readonly.md`、W2 父包 `README/00`、`docs/README.md`、N1/根 `README`、本 CHANGELOG 同步；`git status` 干净、`git diff --check` 无错误。
- **停点与未做**：**停在 W2-06 用户抽检点（W2 总验收尚未签收）**；未打 `n1-w2`、未合并 `main`/未推送、未开始 W3、未改 W1 core/夹具/schema/入口/v0.2。仅用户明确验收 W2 后，才创建标签 `n1-w2` 指向最终验收提交并回填验收记录（S5）；是否合并/推送由用户另行明确决定。

## [n1-w2-05-accepted-w2-06-docs] — 2026-12-26 — W2-05 用户抽检通过关闭；W2-06 只建文档包（待确认、未开工）

- **本轮文档提交**：`89bb80e` — `docs(W2): close W2-05 and add W2-06 documentation`（25 files，分支 `n1-greybox`；仅文档/状态/索引与骨架迁移，零生产代码、零测试、零截图；本行由后续文档哈希补记提交记录）。
- **W2-05 用户抽检通过并关闭**：用户 2026-12-26 回复“检验通过，继续W2-06文档”。记录 W2-05 独立 QA 第三轮最终确认 PASS（无 P0/P1；自测 149/0）、实现/测试/证据/文档提交 `3deda5d`、收束 `27bf1ee`；W2-05 文档包各文件与 W2 父级、`N1_灰盒/README.md`、`docs/README.md`、根 README 同步为“用户抽检通过关闭”。W2 总标签 `n1-w2` 未创建，未推送、未合并。
- **W2-06 只写文档，未写任何代码/测试/截图**：原扁平 `steps/W2-06_性能可读性与验收证据.md` 用 `git mv` 移入为 `steps/W2-06_性能可读性与验收证据/原始任务骨架.md`（加归档说明）；新建该文件夹下的 `README.md`、`00_W2-06任务清单.md`、`01_W2-06待确认事项.md`（D-W2-06-01～08 建议默认）、`02_W2-06注意事项与红线.md`、`03_W2-06验收标准.md`（AC-W2-06-01～08）、`04_W2-06版本控制与提交说明.md`、`05_W2-06接口与文件影响清单.md`、`evidence/README.md`（仅计划占位）。
- **W2-06 文档关键建议（待用户确认）**：在非 headless 1280×720 真实窗口下用压力夹具（200+ 实体）做 ≥60 秒性能采样（预热 2 秒后统计；目标平均 FPS ≥30、P95 帧时 ≤33.333ms、内存增长 ≤max(5%, 2MiB) 且无单调泄漏、>250ms 长帧为 0）；调大图例/地图标签字号并保留分页/滚动可达；补人读性能证据与 W1 三年空转回归；提供可复跑的 W2 全量脚本；独立 `qa-w2-06` 复核后才进入验收；仅用户确认 W2 总验收后才打 `n1-w2`。W2-06 当前未开工，不提前宣称性能或可读性达标。
- **下一步**：等待用户确认 W2-06 文档与 D-W2-06 建议后，才按 W2-01～05 流程实现→自测→非 headless 性能取证→独立 QA→提交→用户抽检；不自动开始 W3。

## [n1-w2-05-dev] — 2026-12-26 — W2-05 只读红线检查实现（QA 第三轮最终确认 PASS，无 P0/P1；自测 149/0；已提交 `3deda5d`，待用户抽检）

- **用户确认**：“W2-05 文档确认，D-W2-05 全部按建议，开始 W2-05”。
- **实现基线**：分支 `n1-greybox`；S1 `4f3eb98` 将只读诊断 `boot_diagnostics.gd` 从 `godot/scripts/ui/` 迁入 `godot/scripts/readmodel/` 并移除 `BootDiagnostics` 符号；S2 `d080ced` 给 W2-04 的 5 类交互控件加 `n1_readonly_action` 白名单动作元数据（`nav_page` / `layer_toggle` / `clear_selection` / `retry_fixture_load` / `scroll_view`）；S3 `3deda5d` 为守卫/测试/证据/文档与 `BootReadout` 别名收尾（实现提交）。
- **S3 守卫/测试**：新增 `tests/helpers/readonly_guard.gd`（白名单动作、28 项禁词、运行期树扫描、`authorize_node`/`set_action`、静态源码/场景/入口扫描与 readmodel 豁免、原因码 `untagged_interactive`/`forbidden_action`/`untagged_scroll_container`/`forbidden_scrollbar`/`banned_word`/`forbidden_node`/`core_path_load`）与 `tests/run_w2_05_tests.gd`（首轮自测 135/0；QA 首轮修复并补 12 个回归后 **147 通过 / 0 失败**）。覆盖真实 GameShell 初始/选中/错误/重试恢复扫描：20/21/9/20 个交互动作控件、8 个 ScrollContainer、16 条合法原生滚动条、各级禁用导航；11 层开关、拖动/滚轮、详情溢出滚动（临时缩视口 max 304）与错误重试后恢复；夹具 SHA-256、provider、视图、顶栏/诊断与 `user://n1_greybox` 无新增存档不变量；空树/空项目不误报、带毒反例逐项转红。首轮 QA 后补：安全取 Button.text（兼容 TextureButton）、ProgressBar 不误报、ColorPickerButton/OptionButton 拦截、RichTextLabel 内部滚动条不噪音、core 路径字面量加载拦截、OS/DirAccess/FileAccess 数字模式/ResourceSaver/ConfigFile 词表、入口 main.tscn+project.godot 扫描（26 文件）、空目录/不存在文件不静默放绿。
- **独立 QA 首轮（`qa-w2-05`）**：**FAIL**（无 P0；P1×2、P2×9）——TextureButton 无 text 属性报错并漏禁词；路径字符串加载 core 与部分 core 写方法漏检；其余 P2 见 `06_QA与验收记录.md`。已逐条修复并重跑 W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0、W2-05 **147/0**、非 headless 冒烟 0 错误。
- **独立 QA 第二轮（`qa-w2-05`）**：**PASS（无 P0/P1；复跑 147/0）**，首轮 P1-1/P1-2 原始复现路径与实际假工程样本均验证修复，P2-1～P2-9 逐项通过；另提 6 条非阻断 P2（A 越界文件 `<unmapped_path>` 口径、B readmodel `reset`/`restore`/`restore_state`、C 字符级拼接残余绕过、D MenuButton popup 项、E 测试断言名措辞、F 证据旧计数）。**全部处理**：越界文件返回 `<unmapped_path>`；readmodel-only 写词表 `reset`/`restore`/`restore_state`；MenuButton 列入 forbidden_node；断言名/证据口径修正（W2-04 28 张 PNG=12 页+16 WMCP、102 项；W2-05 自测 149）；路径拼接残余绕过写入 06 残余风险。新增 2 项回归，W2-05 最终自测 **149/0**，六套回归 223/60/99/103/102/149 全绿、非 headless 冒烟 0 错误；**第三轮最终只读确认 PASS（无 P0/P1；149/0）**，未阻断项。
- **状态对齐**：`BootReadout` 别名在 `boot_screen.gd`/`game_shell.gd` 中收尾，保持 W2-04 可见文案不变；W2-05 文档头部/任务清单/06 QA 记录/证据摘要与父级 README/00、N1/根 README、本 CHANGELOG 同步为“QA 第三轮最终确认 PASS（无 P0/P1；149/0）、P2-A～F 已修；实现/测试/证据/文档已提交 `3deda5d`，待用户抽检”。**未打 `n1-w2`，未合并/推送，未开始 W2-06；停在用户抽检点。**

## [n1-w2-04-accepted-w2-05-docs] — 2026-12-26 — W2-04 用户抽检通过关闭；W2-05 只建文档包（待确认、未开工）

- **W2-04 用户抽检通过并关闭**：用户回复“检验通过，做的很好，继续W2-04文档”，随后明确指示“继续W2-05文档”。同步 W2-04 README/00–06/evidence、W2 父级 README/00、N1/根 README 状态；实现提交 `3812b1e` 保持不变（分支 `n1-greybox`）；未打 `n1-w2`、未推送、未合并。
- **本轮提交**：文档/验收留痕 `72c839d`（`docs(W2): close W2-04 and add W2-05 documentation`）；W2-04 Godot 自动生成的 `tests/run_w2_04_tests.gd.uid` 单独提交 `6151b67`（`chore(tests): track W2-04 test script uid`）；未混入任何 W2-05 实现文件。
- **W2-05 只写文档，未写任何代码/测试/截图**：新建 `N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-05_只读红线检查/`，将旧扁平骨架移入为 `原始任务骨架.md` 并加归档说明；新增 `README.md`、`00_W2-05任务清单.md`、`01_W2-05待确认事项.md`（D-W2-05 建议默认）、`02_W2-05注意事项与红线.md`、`03_W2-05验收标准.md`（AC-W2-05 草案）、`04_W2-05版本控制与提交说明.md`、`05_W2-05接口与文件影响清单.md`、`evidence/README.md`（仅计划占位）。
- **W2-05 文档关键建议**：红线只约束玩家操作入口/展示层，不把 W1 内核正常校验写成只读违规；`boot_diagnostics.gd` 计划从 `ui/` 移入 `readmodel/`，保留只读诊断白名单；给 W2-04 既有 5 类可操作控件加 `n1_readonly_action` 元数据；静态扫描源码/场景/依赖；运行期只读守卫（无写/网络/时钟推进/规则调用）、文件与状态快照不变量、Windows-MCP 真实操作取证；独立 QA 复核后才可提交并停用户抽检。
- **下一步**：等用户确认 W2-05 文档/默认值后，才按 W2-01～04 的流程实现→自测→真实页面取证→独立 QA→提交→用户抽检；W2-06 未开始。另：`run_w2_04_tests.gd.uid` 为 Godot 生成元数据，待单独作为测试元数据 chore 处理，不混入 W2-05。

## [n1-w2-04-dev] — 2026-12-26 — W2-04 只读主界面骨架实现（首轮 QA FAIL 已修，复轮 PASS；已提交 `3812b1e`，用户抽检通过关闭）

- **用户确认**：回复“W2-04 文档确认，D-W2-04 全部按建议，开始 W2-04”；开始实现 W2-04-01～09。
- **提交**：`3812b1e` — `W2-04: add read-only GameShell and eight pages`（代码、测试、证据、文档一并提交；本补记提交补充提交哈希）；**未打 `n1-w2`、未合并、未推送，待用户抽检**。
- **入口/旧场景**：`godot/main.tscn` 切到 `GameShell`（默认地图页）；W2-03 独立预览保留为 `godot/scenes/map_preview.tscn`；`w1_boot.tscn` 归档保留；W2-01/02/03 测试/采集仅改场景路径，断言不变（60/99/103）。
- **GameShell/主题/8 页**：新增 `godot/scripts/ui/theme/n1_theme.gd`、`godot/scripts/ui/shell/game_shell.gd`、`nav_button.gd`、8 页脚本（`overview/map/granary/finance/officials/council/history/settings`）、`godot/scenes/shell/game_shell.tscn`；顶部状态带 66px（国号/岁时/4 指标/只读徽标）、侧栏 208px（8 导航）、底部状态栏 30px、统一深蓝/金铜主题、中文字体回退；仅只读浏览，无治理/保存/时间推进按钮。
- **地图复用**：地图页以 `embed_mode=true` 嵌入同一个 W2-03 `MapPreviewScreen/MapView/MapLayerRenderer/MapPicker`；切页保留 zoom/center/图层/选中/详情卡，离开清 hover/tooltip、取消拖动；重载夹具重置；地图页统一页边距。
- **诊断纯数据**：新增 `godot/scripts/ui/boot_diagnostics.gd`（实际路径记录在 06）；`boot_screen.gd` 只渲染纯数据、不再引用内核对象；设置页只读展示模型占位与 W1 自检（W1 14/14、全量 15/15、360 日、7 RNG 域、存档路径、当前范围），无输入控件/无网络/不读 API Key。
- **错误/空态**：`GameShell` 为唯一夹具加载入口，支持测试 Callable 注入；失败显示“占位夹具读取失败 / 重试读取夹具”，清旧页/旧读数、禁用导航；重试恢复默认地图；空实体/空指标/空页面文案安全；错误态文案统一为“读取失败”。
- **测试/证据**：新增 `tests/run_w2_04_tests.gd`（首轮 100/0；首轮 QA 后补 `w1_boot.tscn` 真实加载/挂载回归 2 项，最终 **102 通过 / 0 失败**）、`tests/capture_w2_04.gd`（18 检查；12 张 1280×720 截图）、`tests/tools/windows_mcp_w2_04_driver.py`（真实 Windows-MCP：8 页真实点击、设置只读打字、地图选点/图层/2×、跨页往返、清除、Tab+Space/Tab+Enter；16 张 960×540 纯游戏窗口截图）。自测 W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0 全绿。
- **独立复核**：`qa-w2-04` 首轮 **FAIL**（无 P0；1 个 P1：`boot_screen.gd:122` 误用裸 `C_WARN`，应为 `ThemeKit.C_WARN`，致归档 `w1_boot.tscn` 脚本解析失败；4 个 P2：陈旧文档状态、空态断言 `and/or` 优先级、`capture_w1_boot.gd` 断言弱、详情卡折行与 `__pycache__` 卫生）。已修复：改为 `ThemeKit.C_WARN`；w1_boot 独立启动 0 错误并重采 `docs/evidence/w1_boot.png`；新增真实 load/instantiate w1_boot 回归（100→102）；`capture_w1_boot.gd` 增加脚本挂载与诊断文本断言；修空态断言优先级与陈旧状态；删 `tests/tools/__pycache__/`。复轮 **PASS（无 P0/P1/P2 未处理项）**，复跑 W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0、W2-04 102/0。
- **文档修订**：修正 W2-04 文档中旧的 W4=官员、W5/W6=AI 编号为 W3/W4 经济与财政、W5 官员、W6 国君/AI、W7 天意/轻系统；`原始任务骨架.md` 保留归档并加历史说明；证据 README/06 QA 记录先“自测/待复核”，复轮后在 06/README 如实写入 PASS 与修复闭环。
- **范围/卫生**：未改夹具、W1 核心、W2 provider、v0.2；临时布局探针已删除；实现已提交 `3812b1e`，当前分支 `n1-greybox`；用户抽检通过关闭（见上一条）。

## [n1-w2-04-docs] — 2026-12-26 — W2-03 用户验收关闭；W2-04 文档包（待确认、未开工）

- **W2-03 用户抽检通过**：用户回复“验证通过，做的很好，继续W2-04文档”；W2-03 验收关闭；同步 W2-03 的 README/00–06/evidence 与 W2 父级 README/00 状态（实现 `249a743`、补记 `49def44`）。
- **W2-04 独立文档文件夹**：`N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-04_只读主界面骨架/`：原扁平 `W2-04_只读主界面骨架.md` 用 `git mv` 移入为 `原始任务骨架.md` 并加归档说明；新建 `README.md`、`00_W2-04任务清单.md`、`01_W2-04待确认事项.md`（D-W2-04-01～10 建议默认值）、`02_W2-04注意事项与红线.md`、`03_W2-04验收标准.md`（AC-W2-04-01～09）、`04_W2-04版本控制与提交说明.md`、`05_W2-04接口与文件影响清单.md`、`evidence/README.md`（计划占位）。
- **W2-04 关键默认（待用户确认）**：`godot/main.tscn` 切到 `GameShell`（默认地图页，不采用夹具 `pages.default=overview`、不改夹具）；W2-03 预览保留为独立场景；8 个只读页面壳 + 左侧导航 + 顶部国势条 + 底部状态；设置只读占位；关于/诊断由 `boot_diagnostics.gd` 供纯数据；`GameShell` 为唯一夹具加载口并支持注入测试、错误卡与重试；不改 W1 内核/夹具/schema（如确需追加键应纯增量并有证据）。
- **本提交范围**：仅文档/索引/状态与 W2-03 验收留痕；**不含任何 W2-04 代码、测试或截图**；W2-04 待用户确认 D-W2-04 后才开工，不自动开始 W2-05/06。

## [n1-w2-03] — 2026-12-26 — W2-03 点选/悬停/只读详情：QA 复轮 PASS，已提交，待用户抽检

- 实现与证据提交：**`249a743`** — `W2-03: add map picking, hover and read-only detail`（48 files，`n1-greybox`；本文件后续仅补记提交哈希）。

- 新增纯逻辑 `godot/scripts/ui/map/map_picker.gd`：只读视图命中，固定层序优先级、12px 世界半径、同层最近/绘制索引平局、仅可见层、无输入修改。
- `map_camera.gd` 增加 `pick_view_snapshot()`；`map_layer_renderer.gd` 增加选中金色四角框/底部光晕与悬停较轻描边，绘制在所有层之上、按所在层隐藏而收起；`map_view.gd` 接入悬停/选中状态机、点击≤4px/拖动阈值、空白/Esc/清除、切夹具清空、隐藏保留选择与恢复；保留 W2-01 相机/输入与 W2-02 图层开关。
- `map_preview_screen.gd` 升级为 W2-03 预览：左上只读详情卡（标题/类别/所属/锚点/rows/recent/占位来源与声明/隐藏层提示/清除按钮）、跟随光标的 entity tooltip（避让图例与详情卡，均无安全位时隐藏）、状态栏与焦点；新增/调整部分均为只读，无治理入口、无存档/网络/规则写入。
- 新增 `tests/run_w2_03_tests.gd`（**103 通过/0 失败**）与 `tests/capture_w2_03.gd`（20 项检查；7 张 1280×720 页面截图，含 6 类详情卡、tooltip、隐藏层、stress、清除后悬停、坏夹具错误态）；`tests/tools/windows_mcp_w2_03_driver.py` 用真实 Windows-MCP 完成 **18 张 960×540** 交互证据，覆盖 hover/click、卡片拦截、空白/Esc 清除、6 类详情、图例叠层、图层关闭/重开、选中层隐藏保留卡片、2×/3× 同点命中，以及首轮 QA 的“卡片左缘外 4px 悬停不压卡”P1 回归。
- 独立复核：`qa-w2-03` 首轮 **FAIL**（无 P0；1 个 P1：实体 tooltip 可压住详情卡标题/类别；2 个 P2：图例 CheckBox 原生提示压正文、01–05 文档状态头陈旧）。已修复：卡片区域（grow 6px）加入 tooltip 避让，四个候选位均不安全时隐藏；补 4 条 P1 回归（99 → 103）与真实场景 18；禁用 CheckBox 原生 tooltip；同步状态头。复轮 **PASS（无 P0/P1）**；复跑 W1 223/0、W2-01 60/0、W2-02 99/0、W2-03 103/0；25 张 PNG（7×1280×720 + 18×960×540）与夹具 SHA-256 经 QA 核对。
- 回归：夹具源未改；无 `user://n1_greybox/` 存档产生；W1 核心未改。
- 状态：**QA 复轮 PASS、实现已提交；已于 2026-12-26 经用户抽检通过验收关闭；W2-04 仅先写文档、待确认**。

## [n1-w2-dev] — 2026-12-26 — W2-01/W2-02 已验收；W2-03 文档待确认（未开工）

### W2-03（仅文档；待用户确认，未开工实现）

- 新建独立文件夹 `N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-03_点选与悬停只读详情/`，原扁平 `steps/W2-03_点选与悬停只读详情.md` 移入为 `原始任务骨架.md`（保留归档说明）。
- 新增 `README.md`、`00_W2-03任务清单.md`、`01_W2-03待确认事项.md`（D-W2-03-01～08 默认建议）、`02_W2-03注意事项与红线.md`、`03_W2-03验收标准.md`（AC-W2-03-01～07）、`04_W2-03版本控制与提交说明.md`、`05_W2-03接口与文件影响清单.md`、`evidence/README.md`（证据计划占位，无任何实现/测试/截图）。
- 本提交不含 W2-03 代码、夹具、schema、测试、截图；W2-03 需用户确认后再按既有流程实现→独立子代理 QA→用户抽检→关闭。

### W2-02（QA 三轮最终 PASS，用户抽检通过关闭）

- 新增 `data/schema/w2_view_model.schema.json`，manifest 14 → 15（W1 14 份 schema 文件字段未改）；W1 manifest 断言改为“W1 14 项全在册且总数 ≥14”。
- 新增确定性生成脚本 `tests/tools/generate_w2_fixtures.py` 与两份只读夹具：`data/fixtures/w2_demo_view.json`（116 实体/12 类/11 层，56×32）与 `w2_stress_view.json`（236 实体，初始 1× 基准视口全部可见 ≥220）。
- 新增只读 provider `godot/scripts/readmodel/w2_view_provider.gd`：schema 校验、版本/夹具标识/ID 唯一/坐标范围/kind/layer/引用检查，返回深拷贝、不写档/不联网。
- 新增 `godot/scripts/ui/map/map_layer_renderer.gd`：11 层固定顺序绘制（地形/水系/道路/势力/经济/聚落/工程/流动/军事/季候/标注），视口外剔除；`map_view.gd` 接入只读地图数据与本地图层可见性；`map_preview_screen.gd` 图例含图层开关、季候色、标记图例、占位/数据源徽标；四季覆盖色与左下天气徽标用夹具副本驱动，无玩家改季控件。
- 测试与证据：`tests/run_w2_02_tests.gd` **99 通过/0 失败**；W2-01 **60/0**、W1 **223/0**；`tests/capture_w2_02.gd` 生成 normal 1×/2×、四季、stress 1×/关闭对比截图；`tests/tools/windows_mcp_w2_02_driver.py` 真实桌面点击水系/标注开关并恢复（960×540 纯游戏窗口证据）。详见 `N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-02_地图图层占位.md` 与 `evidence/README.md` §4–§6。
- 首轮独立复核 `qa-w2-02`：FAIL（无 P0；3 个 P1）。已修复：全实体显式 `layer`（两夹具 116/116、236/236）；provider 真实执行 kinds/pages 唯一、实体 id/kind/layer/anchor/owner 引用、固定层序校验；渲染器按 canonical 层序与实体 `layer` 绘制；季节色对齐红线（春青绿/夏浓绿/秋橙黄/冬浅蓝灰）；补齐 provider 拒绝/层序/深拷贝等回归测试，重出截图与 Windows-MCP 四张真实点击证据。图例小字号留 W2-06 最终可读性处理。
- 第二轮独立复核 `qa-w2-02`：首轮 3 个 P1 确认已修复；新发现 1 个 P1（schema/生成器/夹具缺红线要求的 `generated_note`）已修复：schema 顶层必填 `generated_note`（8–240 字）、生成器写固定非正式说明、两夹具已重生成、测试补正向/缺字段拒绝；W2-02 自测 99/0。P2 已知边界（重复 faction id、锚点环/目标类型、空白标签）与图例字号不阻断本轮，记录到 evidence README §8。第三轮独立复核 `qa-w2-02` 最终 PASS（复跑 W1 223/0、W2-01 60/0、W2-02 99/0，无 P0/P1）。**实现提交 `a7fc6c3`；2026-12-26 用户抽检通过（“检验通过”）并关闭本步；W2-03 仅进入文档待确认阶段。**

### W2-01（已由用户抽检关闭）

### 新增

- `godot/main.tscn` 暂时切到 W2-01 只读地图预览页；W1 启动页归档到 `godot/scenes/w1_boot.tscn`（原 W1 脚本未改）。
- 2D 相机 `godot/scripts/ui/map/map_camera.gd`：32px tile 世界坐标、视口尺寸、整数 1×/2×/3× 缩放、四边夹紧、世界小于视口居中、光标锚定缩放（边界夹紧时允许偏移）、屏幕↔世界坐标、`snapshot_state`/`restore_state`（仅内存 UI 状态）、`view_changed`。
- 地图视口 `godot/scripts/ui/map/map_view.gd`：单 Control `_draw()` 批量绘制 56×32 占位色块（非正式地图/夹具）；左键 >4px 拖动平移，≤4px 松开为点击；滚轮在地图内缩放；WASD/方向键平移；失焦/隐藏取消拖动、回页保留相机；信号 `map_clicked`、`map_hovered`、`view_changed`；不接规则、存档、网络。
- 只读预览页 `godot/scripts/ui/map_preview_screen.gd`：标题栏、地图视口、右上图例（`MOUSE_FILTER_STOP` 拦截事件）、缩放/中心/悬停/点击只读状态条；无任何治理操作按钮；W2-04 将由 GameShell 接管入口。
- 测试：`tests/run_w2_01_tests.gd`（60 通过/0 失败，含 unicode-only WASD 兜底回归）；W1 回归仍 **223 通过/0 失败**。
- 验收证据：`N1_灰盒/docs/W2_2D灰盒地图与只读界面/steps/W2-01_2D地图与镜头.md` 结果区；`evidence/` 下三档缩放截图与 Windows-MCP 真实桌面鼠标/滚轮/点击/方向键截图（960×540 纯游戏窗口裁剪，见 `evidence/README.md`）。
- 实测：Windows-MCP 真实左键拖动（中心 (896,512)→(716,402)）、滚轮 1×→2×→3×→2×、点击只发坐标、图例悬停不触发地图交互、方向键 ↑/← 平移；UIA SendKeys 单字母 w/W 未使当前 Godot 平移（工具限制，物理 WASD 仍由单测覆盖，残余风险记录在案）。真实物理 WASD 的后续补测留给 W2-05/06。

### 状态

- **W2-01 已获独立 QA PASS，并经用户抽检点击确认关闭（2026-12-26 02:40）；随后进入 W2-02。** 未打 `n1-w2` 总验收标签，未 push、未合并 `main`。
- 项目版本 `0.2.0-w2.02`；不触碰根目录 v0.2、W1 核心数据/规则/存档。

## [n1-w1] — 2026-12-26 — W1 工程底座与数据契约（N1 首个工作包）

### 新增

- N1 独立 Godot 工程：工程根 `N1_灰盒/`（`project.godot`，使 `res://` 覆盖 `data/` 与 `art/`），场景/脚本在 `N1_灰盒/godot/`；不引用、不修改根目录 v0.2。
- 核心脚本（`N1_灰盒/godot/scripts/core/`）：`game_clock.gd`、`rng_streams.gd`、`state_store.gd`、`rules_core.gd`、`tick_engine.gd`、`schema_validator.gd`、`data_catalog.gd`、`save_store.gd`、`value_utils.gd`。
- 时钟与 tick 契约：规则历 12 月 × 30 日 = 360 日/年；固定 `production → consumption → disaster → finance → officials → ai_decision → settlement → minutes → advance clock`；阶段失败不推进。
- 状态写入总闸：`RulesCore.apply_effect` 注册键/类型/上下限钳制，拒绝也留痕；读取只返回深拷贝；官方注册表 W1 有意为空。
- 确定性随机 7 个分域；RNG state 以字符串入档，读档后续抽样与未存档分支一致。
- 14 份 JSON Schema（区域/地块/作物/畜禽/物资/工程/官职/官员/国策原子/事件/纪要/决策/效果/状态）+ 轻量校验器 + manifest。
- 独立存档 `user://n1_greybox/`：原子临时文件 → 旧主档轮为 `.bak` → 主档；主档损坏自动回退备份，主备都坏则报错。
- W1 启动页 `godot/main.tscn` + `boot_screen.gd`；取证截图 `N1_灰盒/docs/evidence/w1_boot.png`（1280×720）。
- 测试：`tests/run_w1_tests.gd` + `w1_test_helpers.gd`，**223 通过 / 0 失败**（含独立 QA 加固回归）；`tests/capture_w1_boot.gd` 产出启动画面。
- 文档：`N1_灰盒/docs/04_W1_工程与数据契约.md`；`00/01/03` 状态更新；`决策记录/2026-12-26_D1-D10确认.md` 记录确认与工程根技术落点调整。

### 加固（独立 QA 复审后）

- `TickEngine.run_day()` 增加整日事务检查点：阶段返回失败、非字典或非法 `ok` 字段时整日回滚，时钟/天数/资源/账本/决策/RNG 不动。
- `RulesCore.from_snapshot` 复核时钟、种子、RNG 派生/状态、固定域集合、账本回放与 tick 合法性。
- 存档保存前用注册表预检，临时文件回读校验；损坏主档不顶掉旧备份并保留 `.corrupt.json`，拒绝 Windows 保留设备名槽名，避免覆盖未初始化 RNG。
- schema 校验器严格区分 bool 与数字、支持 enum/const，遇到未知关键字报错；minutes 增加 model 字段、effect_record tick 固定七字段。
- **第二轮独立 QA 后的 P1/P2 修复**：阶段处理器必须显式返回布尔 `ok`，空字典 `{}`（含带返回类型的 GDScript 处理器运行时错误默认返回值）判违约并回滚；处理器不得自行推进时钟，发现时钟变动整日回滚；被拒写入的非法 `value` 不再原样写入账本 `requested`，改为 `requested=null` + 有界 `requested_summary`，并增加“批量非法值→账本→快照→读档/保存→后续回滚”回归，避免一次被正确拒绝的坏写入毒化整档。

### 未做

- W2–W8 未开工：没有 2D 地图、经济/官员/国策/事件/AI 国君玩法，没有 N1 正式或占位美术；W1 启动页不是可玩 Demo。
- **停在 W1，等用户验收/确认后再开始 W2。**

## [n1-prep] — 2026-12-26 — N1 灰盒准备（仅清单、目录与工具，无 N1 实现）

### 新增

- 建立 `N1_灰盒/` 空目录骨架与 `README.md`。
- 写定 [`00_本轮任务清单.md`](N1_灰盒/docs/00_本轮任务清单.md)：W1–W8 工作包、范围边界、验收思路与 6–10 周量级估算。
- 写定 [`01_开工前待确认.md`](N1_灰盒/docs/01_开工前待确认.md)：D1–D10。
- 写定 [`02_验收标准.md`](N1_灰盒/docs/02_验收标准.md)：G1–G8。
- 写定 [`03_目录与命名约定.md`](N1_灰盒/docs/03_目录与命名约定.md)。
- 规划文档对齐新方向：`正式版规划/06` 为最新修订，`07` 收录 164 项国策目录种子；更正 `07` 中“官员与教育 30 项起”为 33 项。
- 本机安装 `aseprite-mcp-server@0.3.0`，配置并验证 Aseprite MCP（创建、绘制、导出各一次），确认 Aseprite 1.3.18.7 可脚本化。
- 建立 Git 本地仓库，提交 v0.2 基线 `v0.2.0`。

### 未做（等用户确认）

- 未写 N1 代码、数据表、美术、测试；未切 `n1-greybox` 分支；未修改 v0.2 玩法。

## [v0.2.0] — 2026-12-25 — 可玩原型（AI 国君 + 托梦）

### 新增

- LM Studio（OpenAI 兼容 `/v1`）接入：模型发现、筛选对话模型、失败/超时兜底到离线规则脑；仍保留 Ollama 原生兼容。
- 托梦密谈：占定天意后至临朝前可不限轮数白话对话；可封存最后一句带入临朝，可撤回；批注满意度与国君记忆进入下一轮议政。
- 国君议政引用封存句与批注，岁末史册保存密谈记录；保留离线规则脑，不联网可玩。
- “乌龙事件”因果判定与黑龙结算动画；岁末实录、国史导出、复玩入口。
- 自动化测试：规则单测、存档续玩、离线/在线契约、托梦与真实 LM Studio 巡检。

### 修复/改进

- 统一公元前年份按带符号数计算，避免年末判定提前触发；修正相关界面与提示文案。
- 完善存档兼容、测试备份恢复与截图采集脚本。

## [v0.1.0] — 2026-12-25 — 最小闭环

- 秦国立国、三年度春秋循环；四方向天意占卜（15 点/年）、五项国策候选 + 筮卜改革、规则结算、国君离线/在线选择、三年结局与基础界面。
- 建立规则权威边界：模型只提交合法候选 ID 与理由，资源与状态结算由规则层完成。
