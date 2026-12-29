extends SceneTree
## N1-lean M2 共享接入层（lead 主办）单测：模块宿主 attach/恢复/快照/run_day 钩子/规则回执/只读片段。
## 运行：--headless --path $n1 --script res://tests/run_n1_module_host_tests.gd
## 退出码：0=全过，1=有失败。最后一行：N1-MODULE-HOST RESULT passed=<p> failed=<f> total=<t>

const Factory = preload("res://godot/scripts/readmodel/n1_session_factory.gd")
const N1LiveSession = preload("res://godot/scripts/core/n1_live_session.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const W4MinSession = preload("res://godot/scripts/w4/w4_min_session.gd")

var _passed := 0
var _failed := 0
var _total := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(cond: bool, label: String, detail = "") -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failed += 1
		var line := "[FAIL] " + label
		if detail != "":
			line += " :: " + str(detail)
		print(line)


func _sec(t: String) -> void:
	print("[m2-host] " + t)


class FakeModule:
	extends RefCounted
	## 最小 duck-typing 模块：只实现 module_host_interface.md 约定的成员。
	var v: int = 0
	var days: int = 0
	var restore_calls: int = 0
	var restore_calls_before_check: int = 0
	var fail_restore: bool = false

	func handlers() -> Dictionary:
		return {"fake_inc": func(actor, payload, context): return _inc(actor, payload, context)}

	func intent_specs() -> Array:
		return [{
			"kind": "fake_inc",
			"description": "test-only module intent",
			"actor": ["ai", "offline"],
			"source": "test",
			"payload_schema": {
				"type": "object",
				"required": ["n"],
				"additionalProperties": false,
				"properties": {"n": {"type": "integer"}},
			},
		}]

	func _inc(actor, payload, context) -> Dictionary:
		var before: int = v
		v += int(payload.get("n", 0))
		return {"ok": true, "code": "OK", "message": "", "status": "effective",
			"effect": {"v": v}, "before": {"v": before}, "after": {"v": v}, "result": {"v": v}}

	func on_day(session) -> Dictionary:
		days += 1
		return {"ok": true}

	func snapshot_state() -> Dictionary:
		return {"schema_version": 1, "v": v, "days": days}

	func restore_state(state: Dictionary) -> Dictionary:
		restore_calls += 1
		if fail_restore:
			return {"ok": false, "code": "FAKE_RESTORE_FAIL", "message": "forced failure"}
		if typeof(state) != TYPE_DICTIONARY or not state.has("v"):
			return {"ok": false, "code": "MISSING_MODULE_STATE", "message": "模块状态缺失"}
		v = int(state["v"])
		days = int(state.get("days", 0))
		return {"ok": true, "message": ""}

	func read_model_fragment(sections: Array) -> Dictionary:
		return {"fragment": {"available": true, "v": v}}


class BadModule:
	extends RefCounted
	## 缺少 snapshot_state() 的坏模块。
	func handlers() -> Dictionary:
		return {}


func _run() -> void:
	var fx: Dictionary = Factory.load_fixtures()
	_ok(bool(fx.get("ok", false)), "夹具加载成功", fx.get("error", ""))
	if not bool(fx.get("ok", false)):
		_finish()
		return
	var cfg: Dictionary = Factory.make_config(fx, 42, "QIN")

	var made: Dictionary = N1LiveSession.create(cfg)
	_ok(bool(made.get("ok", false)), "N1LiveSession.create 成功")
	var session = made["session"]

	# 没有模块时：旧行为（read_model 片段无 modules 键影响；attach 后才有）
	_ok(session.module_names().is_empty(), "初始无模块")

	# --- attach 失败路径 ---
	var bad = BadModule.new()
	var ar_bad: Dictionary = session.attach_module("bad", bad)
	_ok(not bool(ar_bad.get("ok", true)) and str(ar_bad.get("code", "")) == "BAD_MODULE", "缺 snapshot_state 的模块被拒 BAD_MODULE", ar_bad)
	var ar_name: Dictionary = session.attach_module("", FakeModule.new())
	_ok(not bool(ar_name.get("ok", true)) and str(ar_name.get("code", "")) == "BAD_MODULE", "空模块名被拒 BAD_MODULE")
	var ar_colon: Dictionary = session.attach_module("a:b", FakeModule.new())
	_ok(not bool(ar_colon.get("ok", true)) and str(ar_colon.get("code", "")) == "BAD_MODULE", "含冒号模块名被拒 BAD_MODULE")

	# --- attach 正常路径 ---
	var fake = FakeModule.new()
	var ar: Dictionary = session.attach_module("fake", fake)
	_ok(bool(ar.get("ok", false)), "attach_module 成功", ar)
	_ok(session.has_module("fake") and session.module_names() == ["fake"], "has_module / module_names 正确")
	var ar_dup: Dictionary = session.attach_module("fake", FakeModule.new())
	_ok(not bool(ar_dup.get("ok", true)) and str(ar_dup.get("code", "")) == "MODULE_DUPLICATE", "重复 attach 被拒 MODULE_DUPLICATE", ar_dup)

	# --- W4Min + 模块 handlers 一起挂 Gateway ---
	var w4m: Dictionary = W4MinSession.create(session)
	_ok(bool(w4m.get("ok", false)), "W4MinSession.create 成功")
	session.attach_handlers(w4m["module"].handlers(), w4m["module"].intent_specs())
	session.attach_handlers(fake.handlers(), fake.intent_specs())
	_ok(session.allowed_intent_kinds("ai").has("fake_inc") and session.allowed_intent_kinds("ai").has("tax_policy_set"), "allowed_intent_kinds(ai) 含模块与 W4-min kind")
	_ok(not session.allowed_intent_kinds("ui_destiny").has("fake_inc"), "ui_destiny 不含模块 kind（actor 白名单生效）")

	var gw_made: Dictionary = N1IntentGateway.create(session)
	_ok(bool(gw_made.get("ok", false)), "Gateway 创建成功")
	var gw = gw_made["gateway"]
	var r1: Dictionary = gw.submit("ai", {"request_id": "host-1", "kind": "fake_inc", "payload": {"n": 2}})
	_ok(bool(r1.get("ok", false)), "模块 intent 经 Gateway 提交成功", r1)
	_ok(fake.v == 2, "模块状态被 handler 改写 v==2", fake.v)
	var r2: Dictionary = gw.submit("ui_destiny", {"request_id": "host-2", "kind": "fake_inc", "payload": {"n": 5}})
	_ok(not bool(r2.get("ok", true)) and str(r2.get("code", "")) == "UNKNOWN_INTENT", "ui_destiny 提交模块 intent 被拒 UNKNOWN_INTENT", r2)
	_ok(fake.v == 2, "被拒提交不改模块状态")
	var r2b: Dictionary = gw.submit("ai", {"request_id": "host-1", "kind": "fake_inc", "payload": {"n": 3}})
	_ok(not bool(r2b.get("ok", true)) and str(r2b.get("code", "")) == "IDEMPOTENCY_CONFLICT", "同 request_id 不同 payload 被拒 IDEMPOTENCY_CONFLICT", r2b)

	# --- run_day 模块钩子 ---
	var dr1: Dictionary = session.run_day()
	_ok(bool(dr1.get("ok", false)), "run_day 成功", dr1)
	_ok(fake.days == 1, "run_day 调用模块 on_day 一次", fake.days)
	_ok(not dr1.has("module_errors"), "run_day 无 module_errors")

	# --- record_rule_receipt ---
	var rr: Dictionary = session.record_rule_receipt("fake_settle", "FAKE_SETTLED", "测试规则回执", {"amount": 1}, {"a": 1}, {"a": 2}, {"x": 1}, "fake_rule")
	_ok(str(rr.get("actor", "")) == "system" and str(rr.get("request_id", "x")) == "" and bool(rr.get("ok", false)), "record_rule_receipt 落盘为 system 空 request_id ok 回执", rr)
	_ok(str(rr.get("source", "")) == "fake_rule" and str(rr.get("code", "")) == "FAKE_SETTLED", "规则回执 source/code 保留")
	var receipts: Array = session.receipts_view()
	var found_rule := false
	for r in receipts:
		if typeof(r) == TYPE_DICTIONARY and str(r.get("kind", "")) == "fake_settle" and str(r.get("actor", "")) == "system":
			found_rule = true
	_ok(found_rule, "规则回执出现在 receipts_view")

	# --- 未知 w4_ext 模块被拒 ---
	var we: Dictionary = session.w4_ext("nope", "x", {})
	_ok(not bool(we.get("ok", true)) and str(we.get("code", "")) == "W4_INVALID_KIND", "w4_ext 未知模块被拒 W4_INVALID_KIND", we)

	# --- 快照含 modules 键 ---
	var snap: Dictionary = session.snapshot()
	_ok(typeof(snap.get("modules", null)) == TYPE_DICTIONARY and int((snap["modules"] as Dictionary).get("fake", {}).get("v", -1)) == 2, "snapshot.modules.fake.v == 2", snap.get("modules", null))
	_ok(int((snap["modules"] as Dictionary).get("fake", {}).get("days", -1)) == 1, "snapshot.modules.fake.days == 1")

	# --- JSON 往返恢复 + attach_module 调 restore_state ---
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(snap))
	_ok(parsed != null, "快照 JSON.stringify/parse 往返成功")
	var restored_made: Dictionary = N1LiveSession.from_snapshot(parsed, cfg)
	_ok(bool(restored_made.get("ok", false)), "from_snapshot 恢复成功", restored_made.get("message", ""))
	var session2 = restored_made["session"]
	var fake2 = FakeModule.new()
	var ar2: Dictionary = session2.attach_module("fake", fake2)
	_ok(bool(ar2.get("ok", false)), "恢复会话 attach_module 成功", ar2)
	_ok(fake2.restore_calls == 1, "恢复路径调用 restore_state 一次", fake2.restore_calls)
	_ok(fake2.v == 2 and fake2.days == 1, "恢复后模块状态一致 v==2 days==1", [fake2.v, fake2.days])

	# 恢复后模块快照仍正确
	var snap2: Dictionary = session2.snapshot()
	_ok(int((snap2.get("modules", {}) as Dictionary).get("fake", {}).get("v", -1)) == 2, "恢复后再快照 modules.fake.v==2")

	# 恢复会话经 Gateway 继续提交，模块状态继续累积
	var w4m2: Dictionary = W4MinSession.create(session2)
	session2.attach_handlers(w4m2["module"].handlers(), w4m2["module"].intent_specs())
	session2.attach_handlers(fake2.handlers(), fake2.intent_specs())
	var gw2_made: Dictionary = N1IntentGateway.create(session2)
	var gw2 = gw2_made["gateway"]
	var r3: Dictionary = gw2.submit("ai", {"request_id": "host-3", "kind": "fake_inc", "payload": {"n": 3}})
	_ok(bool(r3.get("ok", false)) and fake2.v == 5, "恢复后 Gateway 提交成功且 v==5", [r3.get("code", ""), fake2.v])

	# --- 旧档缺模块状态：attach_module 失败 ---
	var old_snap: Dictionary = snap.duplicate(true)
	(old_snap as Dictionary).erase("modules")
	var old_parsed: Dictionary = JSON.parse_string(JSON.stringify(old_snap))
	var old_restored: Dictionary = N1LiveSession.from_snapshot(old_parsed, cfg)
	_ok(bool(old_restored.get("ok", false)), "无 modules 的旧档仍可恢复 W4 部分")
	var old_session = old_restored["session"]
	var fake3 = FakeModule.new()
	var ar3: Dictionary = old_session.attach_module("fake", fake3)
	_ok(not bool(ar3.get("ok", true)) and str(ar3.get("code", "")) == "MISSING_MODULE_STATE", "旧档缺模块状态 attach 被拒 MISSING_MODULE_STATE", ar3)
	_ok(not old_session.has_module("fake"), "失败的 attach 不登记模块")
	_ok(fake3.restore_calls == 1, "旧档 attach 也调 restore_state 一次（传 {}）")

	# --- restore_state 显式失败 ---
	var fake4 = FakeModule.new()
	fake4.fail_restore = true
	var ar4: Dictionary = old_session.attach_module("fake", fake4)
	_ok(not bool(ar4.get("ok", true)) and str(ar4.get("code", "")) == "FAKE_RESTORE_FAIL", "restore_state 失败时 attach 返回其 code", ar4)

	# --- 只读片段透传：read_model 全量不崩，sections 子集不崩 ---
	var rm_all: Dictionary = session.read_model()
	_ok(typeof(rm_all) == TYPE_DICTIONARY and rm_all.has("schema_version") and rm_all.has("clock"), "read_model 全量仍可构建")
	var rm_sub: Dictionary = session.read_model(["finance"])
	_ok(rm_sub.has("finance") and not rm_sub.has("headline"), "read_model sections 子集仍正确")

	_finish()


func _finish() -> void:
	print("N1-MODULE-HOST RESULT passed=%d failed=%d total=%d" % [_passed, _failed, _total])
	if _failed > 0:
		quit(1)
	else:
		quit(0)
