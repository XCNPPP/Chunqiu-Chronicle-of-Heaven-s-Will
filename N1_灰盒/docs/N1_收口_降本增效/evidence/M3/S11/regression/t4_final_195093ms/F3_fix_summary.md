# F3 修复总结：T3 三年集成门禁「快照读档数值类型保真」缺陷

- 修复子代理：fix-s11（总控模式）
- 日期：2026-12-30
- 缺陷来源：`tests/run_n1_three_year_tests.gd` T3 实测（原 passed=175 failed=5 total=180，其中 3 条类型缺陷）

---

## 1. 根因

三条缺陷同源，都是 **Godot 4.7 的 `JSON.parse_string` 把 JSON 整数面值解析成 float**（`200` → `200.0`、`44` → `44.0`），而「连续运行」与「读档恢复」两条路径对这批 float 的归一化时机不一致，导致同值异型。

### 缺陷 1 & 2（`receipts[].after.policy.collection_cost_bp` int vs float）

- `godot/scripts/economy/w4_session.gd:114` `create_w4` 里 `s._params = w4_tables["w4_fiscal_params"].duplicate(true)` 直接取 JSON 载入的参数表，`collection_cost_bp` 为 **float 200.0**。
- `fiscal_v1.gd` 的 `build_initial_state`（`policy[k] = v`，不强制 int）把这个 float 存入 policy；`fiscal_view()` 原样输出。因此**运行时生成的 tax 回执 `after.policy.collection_cost_bp` 是 float 200.0**。
- 读档路径 `n1_live_session.gd` 的 `from_snapshot` 先 `_deep_intify(work["receipts"])` 把它变回 **int 200**，随后 `_reconcile_receipt` 应靠重演模板把 int 转回 float。但模板 `_replay_template` 记录的 `before_policy/after_policy` 也来自 `fiscal_view()["policy"]`——在重演 build 的 `create_w4` 阶段 policy 尚未被 `tax_policy_set` 的 `int(val)` 改写，本应是 float；而 receipts 里的 int 200 本可被模板 float 200.0 拉回。三条路径（运行时回执 float / 重演模板 float / JSON 往返归一化 int）不收敛，strict 类型比较即 FAIL。

### 缺陷 3（`officials[0].age` int vs float）

- `godot/scripts/w5/w5_min_session.gd:63-65` `create` 里 `_officials = data["officials"].duplicate(true)` 直接来自 JSON 数据文件，`age` 为 **float 44.0**（连续运行路径）。
- 读档路径 `restore_state`（原行 120-122）已用 `_deep_intify` 把整值 float 变回 **int 44**。
- 两条路径类型不一致：连续运行 float、读档续跑 int，投影深比较 strict 类型 FAIL。

---

## 2. 改动（最小修复，白名单内）

### `godot/scripts/economy/w4_session.gd`（create_w4，行 115-122 新增）

在 `s._params` 取值之后、`build_initial_state` 之前，把 `FiscalV1.POLICY_KEYS` 里的**标量**（非数组）整值 float 归一为 int：

```gdscript
for _pk in FiscalV1.POLICY_KEYS:
    if typeof(s._params.get(_pk)) != TYPE_ARRAY and ValueUtils.is_integral(s._params.get(_pk)):
        s._params[_pk] = int(s._params[_pk])
```

`busy_months` / `corvee_months` 两数组跳过（由 `build_initial_state` 内逐项 `int()` 化）。

### `godot/scripts/w5/w5_min_session.gd`（create，行 63-69 新增注释 + 三行改写）

```gdscript
m._offices  = _deep_intify((data["offices"] as Array).duplicate(true))
m._factions = _deep_intify((data["factions"] as Array).duplicate(true))
m._officials = _deep_intify((data["officials"] as Array).duplicate(true))
```

与 `restore_state` 使用同一个 `_deep_intify`，使连续运行与读档续跑的 officials/offices/factions 类型一致。

---

## 3. 为什么不破坏真 float 字段 / 既有契约

- **契约 §5 方向**：本修复正是让整值字段「连续运行/读档」都稳定为 int，且 `collection_cost_bp` 在 W4 的 policy schema 中本就声明为 `integer`（`w4_min_session.gd` policy schema type integer），归一为 int 符合 schema。
- **只动整值**：`ValueUtils.is_integral` 仅对「非 NaN/Inf、`f == floor(f)`、绝对值 ≤ 2^53」的 float 生效，`land_rent_bp` / `collection_cost_bp` 等 bp 值表全为整数面值；任何真小数 float（如税率小数、fraction）不会被触碰。
- **w5 官员表无真 float**：`data/w5/w5_officials_v1.json` 中 officials/offices/factions 的字段全为整数（age/capability/traits/health/initial_trust/salary_grade），`_deep_intify` 不会误伤分数型数值。
- **schema 版本不变**：未升快照版本、未加字段、未改测试断言；只是让两条路径对同一批整值字段产出相同 typeof。
- **w4_01 测试自洽**：`run_w4_01_tests.gd` 对 policy 值比较均用 `int(...)` 包裹、对 `tables_hash` 用 `_compute_tables_hash_of` 自洽重算而非硬编码 golden，实测 621/0 通过。

---

## 4. 验证结果

### 4.1 针对性探针（临时脚本，已删除）

12 日 roundtrip（连续跑 → snapshot → JSON.stringify/parse → restore_wired_m3(parsed, fx, true) → 立即 snapshot 深比较）：

| 字段 | 修复前 | 修复后 |
|---|---|---|
| 存档前 `officials[0].age` | 44.0/FLOAT | 44/INT |
| 存档前 `receipts[0].after.policy.collection_cost_bp` | 200.0/FLOAT | 200/INT |
| 恢复后 `officials[0].age` | 44/INT | 44/INT |
| 恢复后 `receipts[0].after.policy.collection_cost_bp` | 200.0/FLOAT | 200/INT |
| 整快照 `first_diff` | 有 type 失配 | **空（无失配）** |

### 4.2 完整三年门禁测试

`run_n1_three_year_tests.gd`（完整跑一遍，约 20 分钟）：

```
N1-THREE-YEAR RESULT passed=178 failed=2 total=180 wall_ms=1218554
```

三条类型缺陷全部转 PASS：
- PASS 61 `P3 恢复后立即快照 == 存档快照（JSON 往返无损，类型 int 还原）`
- PASS 76 `P3 恢复后续跑 1 年终态快照 == 连续 3 年终态快照（核心一致）`
- PASS 78 `P3 恢复续跑关键只读投影 == 连续 3 年投影`

剩余 2 条 FAIL 均为 **S13 性能门（T4 域）**，与本次类型修复无关：
- FAIL 1 `S13 三年主链 run_day 累计耗时 ≤ 120000ms`（实测 207968ms）
- FAIL 2 `S13 三年主链测试总墙钟 ≤ 600s`（实测 1218s）

### 4.3 回归（全部通过）

| 测试脚本 | 结果 |
|---|---|
| run_w4_01_tests.gd | passed=621 failed=0 total=621 |
| run_n1_officials_tests.gd | passed=83 failed=0 total=83 |
| run_n1_budget_tests.gd | passed=88 failed=0 total=88 |
| run_n1_works_tests.gd | passed=429 failed=0 total=429 |
| run_n1_market_tests.gd | passed=495 failed=0 total=495 |
| run_n1_m2_integration_tests.gd | passed=79 failed=0 total=79 |
| run_n1_m2_full_wiring_tests.gd | passed=40 failed=0 total=40 |
| run_n1_contract_tests.gd | passed=89 failed=0 total=89 |
| run_n1_module_host_tests.gd | passed=41 failed=0 total=41 |
| run_lean_smoke.gd | passed=26 failed=0 total=26 |

---

## 5. 写入文件清单

- 改：`godot/scripts/economy/w4_session.gd`（行 115-122 新增）
- 改：`godot/scripts/w5/w5_min_session.gd`（行 63-69 注释 + 三行改写）
- 新增：`docs/N1_收口/降本增效/evidence/M3/S11/F3_fix_summary.md`（本文件）
- 新增：`docs/N1_收口/降本增效/evidence/M3/S11/regression/f3_three_year.log`（三年测试完整日志）

---

## 6. 白名单遵守与残留

- 只改了白名单内的 `w4_session.gd` 与 `w5_min_session.gd` 两个业务脚本；未改 `n1_live_session.gd` / `n1_session_factory.gd` / `n1_read_model.gd` / `value_utils.gd` / `w4_min_session.gd`。
- 未改任何测试断言、未改 `data/*.json`、未改设计文档、未动 T4 的测试性能门与报告。
- 临时探针 `tests/_tmp_probe_fix_s11.gd` 已完成使命并删除，无 `_tmp*` 残留。
- 未 git commit/push/clean，未动 `*.gd.uid`。

---

## 7. 风险 / 未决点

- **tables_hash 值变化（预期内，已由回归覆盖）**：policy 标量 int 化后，`containers.fiscal_v1` 的 canonical 序列化由 `200.0` 变 `200`，`tables_hash` 取值随之变化。因 `from_snapshot_w4` 用同一 `create_w4` 重建并自洽重算，一致性不受影响；w4_01（621/0）、m2（79/0、40/0）、contract（89/0）、三年（178/2）全部通过，确认无硬编码 golden hash 被破坏。
- **性能门仍超**：2 条 S13 性能 FAIL 属 T4 域，本次未触碰。三年 headless 实测 run_day 累计 207968ms、总墙钟 1218s，远超 120s/600s 建议门，需 T4 按 S11 卡「实测为准」口径处理或优化。
- **测试脚本自身无害告警**（非本次改动引入）：`run_n1_three_year_tests.gd:369` 的 `S/seed%d` 字符串格式在 seed 循环里对非 seed 变量套 `%d` 触发 `String formatting error`（仅打印告警，断言均 PASS），以及 PART8 截断 JSON 用例有意构造的 `Parse JSON failed` 告警，均不影响结果。
