# W3-02《土地与作物》证据汇总

> 本文件由 `tests/capture_w3_02_evidence.gd` 从真实 Godot 4.7.2 headless 运行结果与数据表现算生成。W3-02 没有新增 UI，本步不提供也不伪造游戏截图。

## 表与哈希

- v2 五表合并 `table_hash`：`4581e115337e95ad6390c11b589a2e0b02b858ccf18a1152a015df147de8161f`
- v1 旧两表 `table_hash`：`30116b82c0a31bcbc6f6d15a869dd4c93d95987ff653464625140614e55dd159`（与 W3-01 冻结值一致）
- `population_params`：`04942ea421acc3b9160117b2921678b33e94c51e0627e0a7b70106feb1be6d3d`
- `regions`：`2cb37d1276c6389b70b417b58277bc0c2b1217092b00f7d8c45deae9fe91126f`
- `crops`：`67c0b026a2074f81bbd4c8fd8010fb7cce736b4203c69503a3de80a2f9634a3b`
- `soil_params`：`67fc88e400ee181a3e30147fbfb259e20626cdea7e8de750c49457fc982cb16d`
- `initial_lands`：`ef0a6117ff84e66020aa00b3b3f94bf52f982b2eab70ffd2e2e4859f8ee80a13`

## 实测摘要（由采集脚本本机实测）

- 初始静态全表：8 地区 / 24 地块；初态在生 4 块（每国1块冬麦）、休耕 4 块。每会话仅本活动国 2 地区 / 6 地块。
- 六作物日历：6 种全部与设计黄金参数一致（播期/生育期/阶段阈值/收获窗）；负年 abs_day 往返、floor_div/ceil_div 负值例见 JSON。
- 连作粟 3 年：总粮 718080 合、终地力 63、streak 3；粟—菽—粟 3 年：总粮 629120 合、终地力 77、streak 1。
- 种子 strict=true：`INSUFFICIENT_SEED`（状态逐字不变）；默认缩播：133 亩、短播 27 亩、用种 798 合、余额 2 合。
- 休耕一月恢复：渭北 p02 52→54（1月）、54→56（2月）；同月转休耕再播不清 streak；跨月末恢复清零后再播、收获时新开 streak=1。
- 地力边界/部分亩：0→0（+5夹取）、1→0（+4）、99→100（-2）、100→100（-3），部分 80/160 亩地力84→81、产量×80亩。
- 双熟纸面基线（160亩、初地力72、前作麦/streak1）：冬麦→菽 粮 283680 合（麦 164640 + 菽 119040）；单季粟 226880；单季菽 124480；地力轨迹 [72, 67, 70]。**仅为 W3-02 高投入策略基线，W3-03/04/06/09 仍需校准。**
- 接口：v1 旧表哈希不变、旧 v1 `sow` 仍 `UNKNOWN_TRANSACTION_KIND`、旧无 plot `farm_core` 申请仍可；v2 工日归属适配通过（见接口 JSON）。
- 采集脚本自检：103 项（失败 0）；采集仅内存/临时结果，写证据文件到本目录，不写存档。运行耗时只输出到 stdout（`EVIDENCE_CAPTURE_TESTS ... elapsed_ms=`），不写入本摘要，保证重跑摘要哈希稳定。

## 证据文件索引

- `w3_02_initial_lands.json`：全表24地块/初态6块/四国会话摘要与隔离
- `w3_02_crop_calendar_summary.json`：六作物日历/阶段边界/跨年与负年
- `w3_02_rotation_vs_continuity.json/.md`：连作粟 vs 粟—菽—粟三年对照
- `w3_02_seed_strict_vs_shrink.json/.md`：种子不足 strict vs 自动缩播
- `w3_02_fallow_recovery.json/.md`：月末休耕恢复/同月转换/断茬
- `w3_02_fertility_clamp_and_rounding.json/.md`：肥力0/1/99/100夹取与部分亩取整
- `w3_02_double_crop_vs_single.json/.md`：冬麦→菽 vs 单粟/单菽；高投入策略边界
- `w3_02_v2_interface_contract.json`：v2 五表哈希/归属适配/v1不变

## 全量回归摘要（来自 evidence/w3_02_regression_summary.txt）

```text
W3-02 最终全套回归（Godot v4.7.2.stable.official；逐套 headless；2026-12-27）
[run_w1_tests.gd] exit=0 :: == W1 合计：223 通过，0 失败 ==
[run_w2_01_tests.gd] exit=0 :: == W2-01 合计：60 通过，0 失败 ==
[run_w2_02_tests.gd] exit=0 :: == W2-02 合计：99 通过，0 失败 ==
[run_w2_03_tests.gd] exit=0 :: == W2-03 合计：103 通过，0 失败 ==
[run_w2_04_tests.gd] exit=0 :: == W2-04 合计：102 通过，0 失败 ==
[run_w2_05_tests.gd] exit=0 :: == W2-05 合计：150 通过，0 失败 ==
[run_w2_06_tests.gd] exit=0 :: == W2-06 合计：64 通过，0 失败 ==
[run_w3_01_tests.gd] exit=0 :: W3-01 TESTS passed=352 failed=0
[run_w3_02_tests.gd] exit=0 :: W3-02 TESTS passed=613 failed=0
合计断言：1766 通过，0 失败；overall_exit=0
```

## 已知边界与后续（不得越界宣称）

- 本步完成的是 W3-02 土地与作物规则层；**不是整体 W3 完成**：W3-03 土壤水/天气灾害/真实产量、W3-04 仓粮/种子预留/膳食、W3-05 营养疾病、W3-06 畜禽/役畜/粪肥、W3-07 需求等尚未接入。
- 产量、用种、地力、双熟对照均为 W3-02 阶段冻结/校准占位或纸面基线，不宣称最终游戏平衡。
- 内部 QIN/CHU 等四国为开发期顺序调试存档；无 v0.2 根目录或整体换国切换。
- W3-02 无专属游戏画面/UI；规则/CLI 证据不得伪装成游戏截图或画面实测。
- QA 结论以独立只读审查和最终签收状态为准；未得到用户抽检前不得要求或宣称 W3-02 验收通过。
