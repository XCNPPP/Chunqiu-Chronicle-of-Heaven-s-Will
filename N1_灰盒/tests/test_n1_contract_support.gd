class_name N1ContractSupport
extends RefCounted
## N1 契约测试支撑/夹具（不参与独立测试逻辑）。提供一次调用的夹具加载与会话/网关装配。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const W4Bridge = preload("res://godot/scripts/economy/w4_bridge.gd")
const N1LiveSession = preload("res://godot/scripts/core/n1_live_session.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const W4MinSession = preload("res://godot/scripts/w4/w4_min_session.gd")


static func load_fixtures() -> Dictionary:
	var lt: Dictionary = EconomyLoader.load_tables_v7()
	if not bool(lt.get("ok", false)):
		return {"ok": false, "error": "load_tables_v7 失败: " + str(lt.get("message", lt.get("error", "")))}
	var clock_cfg: Dictionary = DataCatalog.load_clock_config()["data"]
	var raw_reg: Dictionary = DataCatalog.load_state_registry()["data"]
	var lw: Dictionary = W4Bridge.load_w4_tables()
	if not bool(lw.get("ok", false)):
		return {"ok": false, "error": "load_w4_tables 失败: " + str(lw.get("message", lw.get("error", "")))}
	return {
		"ok": true,
		"w3_tables": lt["tables"],
		"w4_tables": lw["tables"],
		"clock_config": clock_cfg,
		"raw_registry": raw_reg,
	}


static func make_config(fx: Dictionary, seed: int = 42, nation_id: String = "QIN") -> Dictionary:
	return {
		"seed": seed,
		"clock_config": fx["clock_config"],
		"raw_registry": fx["raw_registry"],
		"nation_id": nation_id,
		"w3_tables_v7": fx["w3_tables"],
		"w4_tables_raw": fx["w4_tables"],
		"initial_args": {},
	}


static func make_session(config: Dictionary) -> Dictionary:
	return N1LiveSession.create(config)


## 装配会话 + W4-min handlers/specs + Gateway，返回 {ok, session, gateway, module}。
static func build_wired_session(config: Dictionary) -> Dictionary:
	var sc: Dictionary = make_session(config)
	if not sc.get("ok", false):
		return {"ok": false, "code": str(sc.get("code", "SESSION_CREATE_FAILED")), "message": str(sc.get("message", ""))}
	var session = sc["session"]
	var mm: Dictionary = W4MinSession.create(session)
	if not mm.get("ok", false):
		return {"ok": false, "code": "W4_MIN_CREATE_FAILED", "message": str(mm.get("message", ""))}
	var module = mm["module"]
	var att: Dictionary = session.attach_handlers(module.handlers(), module.intent_specs())
	if not att.get("ok", false):
		return {"ok": false, "code": "ATTACH_FAILED", "message": str(att.get("message", ""))}
	var gw: Dictionary = N1IntentGateway.create(session)
	if not gw.get("ok", false):
		return {"ok": false, "code": "GATEWAY_CREATE_FAILED", "message": str(gw.get("message", ""))}
	return {"ok": true, "session": session, "gateway": gw["gateway"], "module": module}
