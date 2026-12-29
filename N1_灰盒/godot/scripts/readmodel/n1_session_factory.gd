class_name N1SessionFactory
extends RefCounted
## N1 默认会话装配（M1 批共享，lead 建立）：
## 从真实 W3/W4 数据与 W4-min handlers/specs 构造 N1LiveSession + N1IntentGateway。
## S03（game_shell 默认注入 / UI 测试）与 S04（离线脑 CLI / 测试）共用同一初始构造，避免两处配置漂移。
## 只做装配，不写任何规则状态；任何治理意图都必须经 gateway.submit(actor, request) 提交。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const W4Bridge = preload("res://godot/scripts/economy/w4_bridge.gd")
const N1LiveSession = preload("res://godot/scripts/core/n1_live_session.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const W4MinSession = preload("res://godot/scripts/w4/w4_min_session.gd")

const DEFAULT_SEED := 42
const DEFAULT_NATION_ID := "QIN"


## 读取真实 W3 v7 / W4 表与时钟/国土注册表。返回 {ok, w3_tables, w4_tables, clock_config, raw_registry} 或 {ok:false, error}。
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


static func make_config(fx: Dictionary, seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	return {
		"seed": seed,
		"clock_config": fx["clock_config"],
		"raw_registry": fx["raw_registry"],
		"nation_id": nation_id,
		"w3_tables_v7": fx["w3_tables"],
		"w4_tables_raw": fx["w4_tables"],
		"initial_args": {},
	}


## 用已加载夹具构造已接线的会话。返回 {ok, session, gateway, module, seed, nation_id} 或 {ok:false, code, message}。
static func build_wired(fx: Dictionary, seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	var sc: Dictionary = N1LiveSession.create(make_config(fx, seed, nation_id))
	if not bool(sc.get("ok", false)):
		return {"ok": false, "code": str(sc.get("code", "SESSION_CREATE_FAILED")), "message": str(sc.get("message", ""))}
	var session = sc["session"]
	var mm: Dictionary = W4MinSession.create(session)
	if not bool(mm.get("ok", false)):
		return {"ok": false, "code": "W4_MIN_CREATE_FAILED", "message": str(mm.get("message", ""))}
	var module = mm["module"]
	var att: Dictionary = session.attach_handlers(module.handlers(), module.intent_specs())
	if not bool(att.get("ok", false)):
		return {"ok": false, "code": "ATTACH_FAILED", "message": str(att.get("message", ""))}
	var gw: Dictionary = N1IntentGateway.create(session)
	if not bool(gw.get("ok", false)):
		return {"ok": false, "code": "GATEWAY_CREATE_FAILED", "message": str(gw.get("message", ""))}
	return {
		"ok": true,
		"session": session,
		"gateway": gw["gateway"],
		"module": module,
		"seed": seed,
		"nation_id": nation_id,
	}


## 读取真实夹具并构造默认会话（不传夹具）。返回同 build_wired。
static func build_wired_default(seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	var fx: Dictionary = load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	return build_wired(fx, seed, nation_id)
