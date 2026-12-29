# S08 最小预算模块（W4-02 budget）交付报告

- 分支：`n1-lean`（只读，未做任何 git 写操作）
- 交付时间：2026-12-29
- 子代理：dev-s08

## 1. 目标与范围

实现 W4-02「最小预算」模块，作为 `N1LiveSession` 的 `budget` 子模块接入，同时注册为 W4 fiscal 容器扩展。核心职责：

- 六类预算（official_salary / military / ritual / relief / public_works / reserve），defaults 全「月度」基准；public_works 不月付，改为「年度可申领额度 = base×12 + extra − claimed」。
- 每年 1/1 重置年度字段；每月 day==30 在 W4-01 当日 `run_day` 之后执行一次 `settle_month()`（幂等，同月只结一次）。
- 不新建第二份现金：所有现金流转经 `session.w4_ext("budget", <kind>, args)`，落到 W4-01 真实 `treasury_cash_qian` / `private_cash_qian_by_region` / `external_sector_cash_qian`，保持 `FiscalV1.validate_container` 不变量。
- 两个治理意图（`budget_amend` / `budget_release_reserve`，actor 仅 `ai`/`offline`）+ 公共工程认领 API（供 S09/S10）+ ReadModel 片段 + 快照/恢复。

不改动 `n1_live_session.gd`、`w4_session.gd`、`w4_min_session.gd`、`n1_read_model.gd`、`n1_session_factory.gd`、`n1_intent_gateway.gd`（这些文件在本工作区中另有 S05 等并行子代理的改动，与 S08 无关）。

## 2. 变更文件清单

| 文件 | 状态 | 行数 | 说明 |
|---|---|---|---|
| `godot/scripts/w4/w4_budget_min.gd` | 新建 | 741 | 模块主体 + `apply_ext`（`extends RefCounted`，`class_name W4BudgetMin`） |
| `data/w4/w4_budget_defaults_v1.json` | 新建 | 13 | 默认表 `{schema_version:1, regions:{8区:六类}}` |
| `tests/run_n1_budget_tests.gd` | 新建 | 579 | 14 段 88 断言 |
| `docs/N1_收口_降本增效/evidence/M2/S08_report.md` | 新建 | — | 本报告 |

未新建/未修改任何 `.gd.uid`、未提交、未删临时文件以外的任何既有文件（`tests/_tmp_budget_preload_check.gd` 已删除）。

默认表 8 区（与 W4 fiscal 容器 `private_cash_qian_by_region` 键一致）：
`qin_qixi / qin_weibei / jin_fenghui / jin_jinbeiyuan / qi_haibin / qi_linzi / chu_jianghan / chu_yunmeng`，每区统一 `{official_salary:200, military:300, ritual:100, relief:100, public_works:100, reserve:200}`（public_works 月度 100，年度池 1200）。

## 3. 关键设计

### 3.1 模块 API

- `static func create(p_session) -> Dictionary`：校验 `p_session` 有 `w4_ext` 方法；从 `fiscal_view()["private_cash_qian_by_region"]` 取区键，与 defaults 表逐区比对，不一致返回 `BUDGET_REGION_MISMATCH`；返回 `{ok, module, code, message}`。
- `func intent_specs() -> Array` / `func handlers() -> Dictionary`：两个意图的 schema 与处理器，接入 Gateway（actor 仅 `["ai","offline"]`）。
- `func on_day(session) -> Dictionary`：先年重置（`year != _year`），再月结（`day==30` 且 `last_settled_year_month != ym`）。
- `func snapshot_state() / restore_state(state)`：state 放在 `modules["budget"]`，不塞进 W4 fiscal 容器；restore 校验 `schema_version`/`region_ids`/`defaults`，空 `{}` 或旧档返回 `MISSING_BUDGET_STATE`，version 不符返回 `BUDGET_STATE_VERSION`。
- `func apply_ext(w4_session, kind, args)`：确定性机械改动（见 3.2），失败返回 `{ok:false,code,message}` 供 lead 回滚。
- `func public_works_available(region_id) -> int` / `func claim_public_works(region_id, amount) -> Dictionary`：供 S09/S10。
- `func read_model_fragment(sections) -> Dictionary`：返回 `{"budget": {...}, "headline_extra": {...}}`。
- `func budget_view() -> Dictionary`：只读视图（含 `region_ids`、`ledger`）。

### 3.2 ext kind 与 args

`apply_ext` 只做确定性机械改动，金额由 `on_day` 算好后放入 args：

| kind | args | 机械改动 | 账本标签 |
|---|---|---|---|
| `pay_category` | `{region_id, category, amount}` | `treasury_cash_qian -= amount`；`private_cash_qian_by_region[rid] += amount` | `w4_budget_pay` |
| `reserve_deposit` | `{region_id, amount}` | `treasury_cash_qian -= amount`；`external_sector_cash_qian += amount` | `w4_budget_reserve_deposit` |

两处都校验 `amount > treasury` 时返回 `BUDGET_EXT_INSUFFICIENT`；地区不存在返回 `BUDGET_EXT_BAD_REGION`。`apply_ext` 不依赖模块 state，重演安全。

### 3.3 月结与欠项算法（`_settle_month`）

按地区×类别顺序，现金池 `remaining = treasury_cash_qian`（不新建现金）：

1. 欠项优先（同优先级先于新支出）：`pay_arr = min(arrears, remaining)`；
2. 再付 base：`pay_base = min(base, remaining)`；
3. 再付 extra：`pay_extra = min(extra, remaining)`；
4. 新欠项 = `(arrears − pay_arr) + (base − pay_base)`；未付 extra = `extra − pay_extra`（**月末作废**，不累加欠项）；
5. 四类支付顺序 `official_salary → military → ritual → relief`；public_works 不月付；
6. 最后预备费：`deposit = min(reserve_base + reserve_extra, remaining)`，`reserve_balance += deposit`（从国库划入，不抢前面已付类别）。

全部 ext 成功后才更新模块 state（`paid_month`/`paid_this_year`/`arrears`/`extra`/`reserve_balance` 与 `last_settled_year_month`），并写 `settle_month` 账本 + `record_rule_receipt`。任一 ext 失败即返回错误（金额均 ≤ remaining，正常情况下不会失败）。

年重置（1/1）：`extra` 全 0、`paid_month` 全 0、`paid_this_year` 全 0、`claimed` 全 0、`amend_positive_this_year` 全 0；`arrears` 与 `reserve_balance` **跨年保留**。

### 3.4 守恒等式

fiscal 容器现金账户守恒（每次 ext 后不变）：`treasury_cash_qian + Σ private_cash_qian_by_region + external_sector_cash_qian + cash_fee_sink_qian = 常数`。

- `pay_category`：国库 −amount，地区私仓 +amount，净和 0；
- `reserve_deposit`：国库 −amount，外部部门现金 +amount，净和 0；
- 模块级 `reserve_balance += deposit` 只是外部部门现金中「预备费」这部分的镜像，不参与 fiscal 现金守恒（不重复计入）。

### 3.5 错误码表

| 错误码 | 场景 |
|---|---|
| `BAD_SESSION` | create 传入空/无 `w4_ext` 的 session |
| `BUDGET_DEFAULTS_LOAD_FAILED` | 默认表缺失/解析失败 |
| `BUDGET_REGION_MISMATCH` | defaults 地区与 fiscal 容器不一致 |
| `MISSING_BUDGET_STATE` | 旧 W4-01 快照无预算状态 |
| `BUDGET_STATE_VERSION` | schema_version 不支持 |
| `BUDGET_STATE_CORRUPT` | 恢复时 region_ids 为空 |
| `BAD_REGION` | 未知地区 |
| `INVALID_PAYLOAD` | 类别非法 / amount 越界（amend 0 或 \|amount\|>50000；release 不在 1..50000） |
| `BUDGET_WINDOW_CLOSED` | 非每月 1–15 日 |
| `INSUFFICIENT_FUNDS` | amend 正追加累计超国库；release 超 reserve_balance |
| `BUDGET_IDEMPOTENCY_CONFLICT` | client_key 同 key 不同内容 |
| `INSUFFICIENT_BUDGET` | 公共工程认领超可申领额度 |
| `BUDGET_EXT_BAD_ARGS` / `BUDGET_EXT_BAD_REGION` / `BUDGET_EXT_INSUFFICIENT` / `BUDGET_EXT_UNKNOWN_KIND` | ext 参数/地区/现金/kind 非法 |

### 3.6 固定种子欠项场景（测试 _t07）

确定性制造欠项：`restore_state` 注入快照，将全部 8 区六类 defaults 归零，仅 `qin_qixi.military = 400000`。第 1 天窗口内 `budget_amend` 追加 `extra +50000`。跑至 day 30 月结：`treasury`（初始 200000 + 田租/口赋）+ 各私仓现金不足以付 400000 base + 50000 extra → 部分支付，`paid_month + arrears == base`（50000 extra 未付作废、不进欠项），国库不为负、现金守恒。后续验证欠项跨月、跨年保留。

## 4. 实测命令与输出摘要

命令（headless）：

```
& 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\AI做游戏\春秋战略游戏\N1_灰盒' --script res://tests/run_n1_budget_tests.gd
```

输出：

```
N1-BUDGET RESULT passed=88 failed=0 total=88
```

回归（三条并行，均 exit 0，stdout 无 SCRIPT ERROR / Parse Error）：

| 套件 | 结果 |
|---|---|
| `tests/run_w4_01_tests.gd` | `W4-01 RESULT passed=621 failed=0 total=621` |
| `tests/run_n1_contract_tests.gd` | `N1-CONTRACT RESULT passed=89 failed=0 total=89` |
| `tests/run_lean_smoke.gd` | `LEAN-SMOKE RESULT passed=26 failed=0 total=26` |

静态扫描：`godot/` 下无 UI 文件调用 `.submit(`（仅 `n1_session_factory.gd`/`n1_offline_brain.gd` 注释与 offline 脑的 `gateway.submit(ACTOR, req)`，符合预期）。

## 5. DoD 对照表

| DoD 项 | 状态 |
|---|---|
| 正常年可付清（欠项=0、reserve=2400、military 年付 3600、全年 12 次月结） | ✅ 测试 6 |
| 至少 1 类欠项固定种子场景 | ✅ 测试 7 |
| 欠项跨年保留、下月优先补付、extra 未付作废 | ✅ 测试 7/8 |
| 预算不足不出现负国库 | ✅ 测试 6.3/7.4 |
| 现金守恒（支付前后国库/去向/预备费守恒） | ✅ 测试 7.3 |
| 预算窗口 1–15 日（拒绝 BUDGET_WINDOW_CLOSED） | ✅ 测试 3 |
| budget_amend 正负向边界、\|amount\|>50000 拒绝、extra≥0、正追加超现金 INSUFFICIENT_FUNDS | ✅ 测试 2/4 |
| budget_release_reserve 正常与边界 | ✅ 测试 5 |
| public_works_available/claim_public_works 正常与不足 | ✅ 测试 9 |
| 月结幂等（同日重复/读档不重复支付） | ✅ 测试 8 |
| client_key 幂等与冲突 | ✅ 测试 2/5 |
| ReadModel 片段与深拷贝 | ✅ 测试 10 |
| ui_destiny 无预算意图 | ✅ 测试 11 |
| JSON 往返续跑一致 | ✅ 测试 13 |
| 旧 W4-01 快照无预算状态拒绝有明确 code | ✅ 测试 12 |
| 静态扫描 UI 无 submit( | ✅ |
| 回归 w4_01=621/0、contract=89/0、lean_smoke=26/0 | ✅ |
| 输出 `N1-BUDGET RESULT`，exit 0 iff failed=0 | ✅ |

## 6. 已知限制 / 取舍

- **public_works 口径**：defaults 表中 public_works 也按「月度」记（100），年度可申领额度 = `base×12 + extra − claimed`。S09 若按「每级 200 钱、三级共 600」认领，单区年度池 1200 可满足 3 级有余量；如需更大池，改 defaults 即可。
- **extra 生命周期**：四类支付 + reserve 的 extra 在月末作废；public_works 的 extra 只作「当年可申领额度」的一部分，随年重置作废（不跨年）。这是对「public_works 未用额度年末作废」的最小实现。
- **reserve 存入去向**：预备费划转走 `external_sector_cash_qian`（与 S05 officials 的 `_misappropriate` 同字段），模块级 `reserve_balance` 镜像该部分；lead 若要求预备费占用独立 fiscal 字段需另议。
- **`_append_ledger` 复刻**：`FiscalV1._append_ledger` 为私有（下划线约定），S08 按其机械逻辑复刻为模块私有静态方法；账本条目 `seq` 复用 fiscal 容器的 `seq`，与容器账本 seq 一致递增。
- **UI 静态扫描口径**：以「无 UI 文件调用 `gateway.submit(`」为准，未对整树做更细的 UI 分支扫描。
- ObjectDB 泄漏警告（`358 ObjectDB instances were leaked at exit`）为 headless 下 W4/clock 既有测试的普遍现象（回归套件同样出现），非 S08 引入。

## 7. 给 lead 的集成点

1. **ReadModel `finance.budget`**：`N1LiveSession.read_model` 已把模块 `read_model_fragment(sections)` 塞进 `view["modules"]["budget"]`（`n1_read_model.gd` 的 `build` 目前不合并 `modules`）。需 lead 在 `n1_read_model.gd` 把 `modules["budget"]["budget"]` 合入 `finance.budget`（含 `available:true, source:"real_rules"`），`modules["budget"]["headline_extra"]` 合入 headline（字段名 `budget_arrears_qian_total` / `budget_reserve_qian` 已按 02 契约命名）。
2. **`rule_versions.w6`**：`n1_read_model.gd` 的 `_build_meta` 目前 `rule_versions = {w4_schema:1, w5:0, w6:0, w7:0}`；S08 预算规则属 W4-02 子模块，是否要把 `w6` 从 0 抬到 1 请 lead 定夺（S08 未改 `n1_read_model.gd`）。
3. **factory**：`n1_session_factory.gd` 目前只装配 W4MinSession；如需在正式会话路径装配 budget 模块（而非测试自装配），需 lead 在 factory 里加 `W4BudgetMin.create(session)` + `attach_module("budget", mod)` + `attach_handlers(mod.handlers(), mod.intent_specs())`（接线方式见 `module_host_interface.md` §4，与 S05 officials 一致）。
4. **`w4_ext` 注册**：`w4_session.gd` 的 `W4_EXT_MODULES` 已含 `"budget": "res://godot/scripts/w4/w4_budget_min.gd"`，无需改动；S08 的 `apply_ext` 与 `w4_ext` 协议（`{ok,code,message,...}` + `validate_container` 校验 + 失败回滚）对齐。
5. **月结触发**：`n1_live_session.run_day` 已在 `_w4.run_day()` 之后遍历模块调 `on_day(self)`，预算月结随之在 day==30 自动执行，lead 无需额外接线。

无阻塞项。未做任何 git 写操作（未 commit/push/reset/checkout/stash），未删除 `*.gd.uid` 或「后续修改方向参考」目录。
