# M2 模块接入约定（lead 主办，2026-12-29）

本文件是 M2 两个并行子任务（S05 官员、S08 预算）共用的**共享接入层契约**。共享文件由 lead 持有并已完成：

- `godot/scripts/economy/w4_session.gd`：新增 `w4_ext`。
- `godot/scripts/core/n1_live_session.gd`：新增模块宿主的 `attach_module` / `w4_ext` / `record_rule_receipt` / 快照 `modules` 键 / `run_day` 模块钩子 / `read_model` 模块片段。
- `godot/scripts/readmodel/n1_read_model.gd`、`godot/scripts/readmodel/n1_session_factory.gd`、`godot/scripts/w4/w4_min_session.gd`：**由 lead 在所有模块交付后统一集成**，子代理**不要修改**这些文件，也不要修改 `w4_session.gd` / `n1_live_session.gd`。

## 1. 模块对象（duck typing）

模块脚本 `extends RefCounted`，无参 `_init()`，提供：

| 成员 | 形状 | 说明 |
|---|---|---|
| `static func create(p_session) -> Dictionary` | `{"ok": true, "module": <实例>}` / `{"ok": false, "code", "message"}` | 构造模块；加载自己的 JSON 数据表；不在此处恢复快照 |
| `handlers()` | `{kind: Callable}` | 每个 Callable 签名 `func(actor: String, payload: Dictionary, context: Dictionary) -> Dictionary`，返回 `{ok, code, message, status: "effective"|"rejected", effect, before, after, result}`（与 W4MinSession 一致；被拒时 effect 为空串、before/after/result 为 {}） |
| `intent_specs()` | `Array[Dictionary]` | 每项 `{kind, description, actor: [...], source, payload_schema}`；actor 白名单只含 `["ai", "offline"]`（`ui_destiny` 不接） |
| `on_day(session) -> Dictionary` | `{"ok": true}` 或 `{"ok": false, "code", "message"}` | 每个 N1LiveSession.run_day 成功后按 attach 顺序调用；确定性，不得使用墙钟/RandomNumberGenerator 无种子源 |
| `snapshot_state() -> Dictionary` | 纯 JSON 值 | 模块自己的状态（不要放 W4 财政数据，那在 economy 里） |
| `restore_state(state: Dictionary) -> Dictionary` | `{"ok": true, "message": ""}` / `{"ok": false, "code", "message"}` | 恢复路径由 `attach_module` 调用；state 已由 lead 做「整值 float → int」归一化；旧档缺本模块状态时传 `{}`，可返回 `{"ok": false, "code": "MISSING_MODULE_STATE", "message": ...}` 由调用方处理 |
| `read_model_fragment(sections: Array) -> Dictionary` | 投影片段 | 返回 `{"officials": {...}}` 或 `{"budget": {...}}`（可选 `"headline_extra": {...}`）；lead 会把它合并进 `N1ReadModel` 的对应段。`sections` 非空时只回被请求的键 |

## 2. 财政自动改动：`session.w4_ext(module_name, kind, args)`

模块的自动结算（贪墨截留、预算月结等）**必须**通过 `session.w4_ext("officials" | "budget", kind, args)` 改动 W4 财政容器，否则 `from_snapshot_w4` 重演会对不上。

- `module_name` 只接受 `"officials"`、`"budget"`（映射到 `res://godot/scripts/w4/w4_official_effect.gd`、`res://godot/scripts/w4/w4_budget_min.gd`）。
- 两个 ext 脚本各自需有**实例方法** `func apply_ext(w4_session, kind: String, args: Dictionary) -> Dictionary`（`extends RefCounted`，无参 `_init`），返回 `{"ok": true, ...}` 或 `{"ok": false, "code", "message"}`。
- `w4_session` 是 W4Session 实例，可用：`w4_session._fiscal()`（财政容器字典，直接就地改）、`w4_session._params`、`w4_session._region_ids`、`w4_session.clock_snapshot()`、`FiscalV1._append_ledger(state, kind, clock, detail)`（自动生成 seq/kind/clock 并追加）。
- 约束：`apply_ext` 必须是 `(fiscal state, params, region_ids, clock, args)` 的**确定性机械函数**；策略数值（哪些地区、倍率、金额、去向、标签）由模块在 `on_day` 里算好放进 `args`，重演时只重放机械改动。不得用随机数/时间。
- lead 负责：失败回滚检查点、成功后 `FiscalV1.validate_container` 校验（不变量不过则回滚并返回 `W4_EXT_INVARIANT`）、写 journal（`op: "w4_ext"`）并刷新哈希。ext 内部改完必须满足 W4-01 财政全部不变量（现金/粮守恒、月税行 `gross+unpaid=collectible`、`fee+net=gross`、账本 `seq` 递增、各 int 型域保持 int）。
- 同一模块的自动结算可调用多次 `w4_ext`（每次一条 journal），也可一次调用传多地区 args；不要一次调用跨模块。

## 3. 留痕

- 意图（`official_appoint`、`budget_amend` 等）：走 Gateway 正常路径，receipt 由 Gateway 生成并落 `session.record_receipt`。
- 规则自动事件（贪墨、预算月结、欠项）：调 `session.record_rule_receipt(kind, code, message, effect, before, after, result, source)`（actor=system、request_id 空、ok=true、source 默认 "rule"，或传 "official_mistake" 之类）。模块自己的账本/事件另存在 `snapshot_state()` 里。

## 4. 测试内接线（子代理测试里用，不依赖 lead 未合并的 factory）

```gdscript
var made = N1LiveSession.create(config)           # 已存在
var session = made["session"]
var w4min = W4MinSession.create(session)
session.attach_handlers(w4min.handlers(), w4min.intent_specs())
var mr = OfficialsModule.create(session)          # 你的 static create
var mod = mr["module"]
session.attach_module("officials", mod)           # 新 API
session.attach_handlers(mod.handlers(), mod.intent_specs())
var gw = N1IntentGateway.create(session)
```

恢复/存档往返（必须验证）：

```gdscript
var snap_text = JSON.stringify(session.snapshot())
var parsed = JSON.parse_string(snap_text)
var restored = N1LiveSession.from_snapshot(parsed, config)["session"]
var mod2 = OfficialsModule.create(restored)["module"]
restored.attach_module("officials", mod2)         # restored 会话：attach_module 会调 mod2.restore_state(状态)
restored.attach_handlers(W4MinSession.create(restored).handlers(), W4MinSession.create(restored).intent_specs())
restored.attach_handlers(mod2.handlers(), mod2.intent_specs())
var gw2 = N1IntentGateway.create(restored)
```

注意：W4MinSession.create 只需调一次并复用它的 handlers/specs。恢复后的新会话不会自动有 handlers/modules，必须按上面顺序重新 attach。

## 5. 视图片段与主控集成

- `read_model_fragment` 返回的 `officials` / `budget` 段字段按各自步骤卡与契约；`available`、`source: "real_rules"`、`unavailable` 占位由片段自己负责。
- 主控交付后统一改 `n1_read_model.gd`（把片段合入 officials/budget、available、rule_versions.w5、headline 预算字段）、`n1_session_factory.gd`（`build_wired_m2` / restore）、补一个 M2 集成门测试。
- 子代理在 `evidence/M2/S05_report.md` / `S08_report.md` 里写清：交付文件、API、测试命令与实测输出、已知限制、需要 lead 在主控侧做的集成点。
