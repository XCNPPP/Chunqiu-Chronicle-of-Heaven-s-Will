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
const N1SessionRestore = preload("res://godot/scripts/core/n1_session_restore.gd")
const N1IntentGateway = preload("res://godot/scripts/core/n1_intent_gateway.gd")
const W4MinSession = preload("res://godot/scripts/w4/w4_min_session.gd")

const DEFAULT_SEED := 42
const DEFAULT_NATION_ID := "QIN"
const OFFICIALS_MODULE_PATH := "res://godot/scripts/w5/w5_min_session.gd"
const BUDGET_MODULE_PATH := "res://godot/scripts/w4/w4_budget_min.gd"
const WORKS_MODULE_PATH := "res://godot/scripts/w4/w4_works_min.gd"
const MARKET_MODULE_PATH := "res://godot/scripts/w4/w4_market_min.gd"
const DESTINY_MODULE_PATH := "res://godot/scripts/core/n1_destiny_state.gd"
const AI_MODULE_PATH := "res://godot/scripts/ai/n1_ai_session.gd"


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


## ---- M2 批装配（S05 官员 + S08 预算）：与 M1 build_wired 分开，旧路径行为不变。 ----

## 把 W4MinSession + 官员模块 + 预算模块 + Gateway 依次挂到已建好的会话上（新建或恢复共用）。
## 恢复路径由 attach_module 触发各模块 restore_state（模块状态来自快照 modules 键）。
static func _wire_m2(session, seed: int, nation_id: String, full: bool = false, m3: bool = false) -> Dictionary:
	var mm: Dictionary = W4MinSession.create(session)
	if not bool(mm.get("ok", false)):
		return {"ok": false, "code": "W4_MIN_CREATE_FAILED", "message": str(mm.get("message", ""))}
	var module = mm["module"]
	var att: Dictionary = session.attach_handlers(module.handlers(), module.intent_specs())
	if not bool(att.get("ok", false)):
		return {"ok": false, "code": "ATTACH_FAILED", "message": str(att.get("message", ""))}
	var out: Dictionary = {"ok": true, "session": session, "module": module, "seed": seed, "nation_id": nation_id}
	var defs: Array = [
		{"name": "officials", "path": OFFICIALS_MODULE_PATH, "key": "officials_module", "code": "OFFICIALS_MODULE_FAILED", "arg": "session"},
		{"name": "budget", "path": BUDGET_MODULE_PATH, "key": "budget_module", "code": "BUDGET_MODULE_FAILED", "arg": "session"},
	]
	if m3:
		defs.append({"name": "works", "path": WORKS_MODULE_PATH, "key": "works_module", "code": "WORKS_MODULE_FAILED", "arg": "session"})
		defs.append({"name": "market", "path": MARKET_MODULE_PATH, "key": "market_module", "code": "MARKET_MODULE_FAILED", "arg": "session"})
	if full:
		defs.append({"name": "destiny", "path": DESTINY_MODULE_PATH, "key": "destiny_module", "code": "DESTINY_MODULE_FAILED", "arg": "session"})
		defs.append({"name": "ai", "path": AI_MODULE_PATH, "key": "ai_module", "code": "AI_MODULE_FAILED", "arg": "config"})
	for def in defs:
		var path: String = str(def["path"])
		if not ResourceLoader.exists(path):
			return {"ok": false, "code": str(def["code"]), "message": "模块脚本不存在: " + path}
		var scr = load(path)
		if scr == null:
			return {"ok": false, "code": str(def["code"]), "message": "模块脚本加载失败: " + path}
		var made = scr.call("create", session) if str(def.get("arg", "session")) == "session" else scr.call("create", {"seed": seed, "nation_id": nation_id})
		if typeof(made) != TYPE_DICTIONARY or not bool((made as Dictionary).get("ok", false)):
			var md: Dictionary = made if typeof(made) == TYPE_DICTIONARY else {}
			return {"ok": false, "code": str(md.get("code", def["code"])), "message": str(md.get("message", "模块创建失败: " + str(def["name"])))}
		var mod = made["module"]
		var ar: Dictionary = session.attach_module(str(def["name"]), mod)
		if not bool(ar.get("ok", false)):
			return {"ok": false, "code": str(ar.get("code", def["code"])), "message": str(ar.get("message", "模块接入失败: " + str(def["name"])))}
		if str(def["name"]) != "ai":
			var ah: Dictionary = session.attach_handlers(mod.handlers(), mod.intent_specs())
			if not bool(ah.get("ok", false)):
				return {"ok": false, "code": "ATTACH_FAILED", "message": str(ah.get("message", ""))}
		out[str(def["key"])] = mod
		if str(def["name"]) == "works" and mod.has_method("bind_deps"):
			var bd: Dictionary = mod.bind_deps({"session": session, "budget": out.get("budget_module")})
			if not bool(bd.get("ok", false)):
				return {"ok": false, "code": str(bd.get("code", "WORKS_BIND_FAILED")), "message": str(bd.get("message", ""))}
	var gw: Dictionary = N1IntentGateway.create(session)
	if not bool(gw.get("ok", false)):
		return {"ok": false, "code": "GATEWAY_CREATE_FAILED", "message": str(gw.get("message", ""))}
	out["gateway"] = gw["gateway"]
	return out


## 用已加载夹具构造已接线 M2 会话。返回 {ok, session, gateway, module, officials_module, budget_module, seed, nation_id}。
static func build_wired_m2(fx: Dictionary, seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID, full: bool = false) -> Dictionary:
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	var sc: Dictionary = N1LiveSession.create(make_config(fx, seed, nation_id))
	if not bool(sc.get("ok", false)):
		return {"ok": false, "code": str(sc.get("code", "SESSION_CREATE_FAILED")), "message": str(sc.get("message", ""))}
	return _wire_m2(sc["session"], seed, nation_id, full)


## 读取真实夹具并构造默认 M2 会话（不传夹具）。
static func build_wired_m2_default(seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	var fx: Dictionary = load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	return build_wired_m2(fx, seed, nation_id)


## ---- M2 全量装配（S05 官员 + S08 预算 + S07 天意 + S06 AI 模块）：供默认入口 / M2 集成使用。 ----
## 旧 build_wired_m2 / build_wired_default 语义保持不变（旧测试与离线脑基线仍以 M1/M2 最小装配为准）。
static func build_wired_m2_full(fx: Dictionary, seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	return build_wired_m2(fx, seed, nation_id, true)


static func build_wired_m2_full_default(seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	var fx: Dictionary = load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	return build_wired_m2_full(fx, seed, nation_id)


## 从 N1 快照恢复已接线 M2 会话（快照可为 JSON 往返后的字典；seed/nation 取自快照并校验）。
static func restore_wired_m2(snapshot: Dictionary, fx: Dictionary, full: bool = false) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return {"ok": false, "code": "BAD_SNAPSHOT", "message": "snapshot 必须为 Dictionary"}
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	if not snapshot.has("seed") or not snapshot.has("nation_id"):
		return {"ok": false, "code": "BAD_SNAPSHOT", "message": "snapshot 缺少 seed/nation_id"}
	var seed_value = snapshot["seed"]
	if typeof(seed_value) != TYPE_INT and typeof(seed_value) != TYPE_FLOAT:
		return {"ok": false, "code": "BAD_SNAPSHOT", "message": "snapshot.seed 必须为数值"}
	var seed_int: int = int(seed_value)
	var nation: String = str(snapshot["nation_id"])
	var cfgr: Dictionary = N1SessionRestore.restore_session(snapshot, make_config(fx, seed_int, nation))
	if not bool(cfgr.get("ok", false)):
		return {"ok": false, "code": str(cfgr.get("code", "SNAPSHOT_RESTORE_FAILED")), "message": str(cfgr.get("message", ""))}
	return _wire_m2(cfgr["session"], seed_int, nation, full)


## 读取真实夹具并恢复默认 M2 会话。
static func restore_wired_m2_default(snapshot: Dictionary) -> Dictionary:
	var fx: Dictionary = load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	return restore_wired_m2(snapshot, fx)


## 从 N1 快照恢复已接线的全量 M2 会话（官员 + 预算 + 天意 + AI 模块；模块状态由 attach_module 触发 restore_state）。
static func restore_wired_m2_full(snapshot: Dictionary, fx: Dictionary) -> Dictionary:
	return restore_wired_m2(snapshot, fx, true)


static func restore_wired_m2_full_default(snapshot: Dictionary) -> Dictionary:
	var fx: Dictionary = load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	return restore_wired_m2_full(snapshot, fx)


## ---- M3 批装配（S05 官员 + S08 预算 + S09 仓廪工程；full 时再加天意 + AI）：与 M2 入口分开，M2 旧入口语义不变。 ----

## 用已加载夹具构造已接线 M3 会话。返回 {ok, session, gateway, module, officials_module, budget_module, works_module, seed, nation_id}。
static func build_wired_m3(fx: Dictionary, seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID, full: bool = false) -> Dictionary:
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	var sc: Dictionary = N1LiveSession.create(make_config(fx, seed, nation_id))
	if not bool(sc.get("ok", false)):
		return {"ok": false, "code": str(sc.get("code", "SESSION_CREATE_FAILED")), "message": str(sc.get("message", ""))}
	return _wire_m2(sc["session"], seed, nation_id, full, true)


## 读取真实夹具并构造默认 M3 会话（不传夹具）。
static func build_wired_m3_default(seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	var fx: Dictionary = load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	return build_wired_m3(fx, seed, nation_id)


## 用已加载夹具构造 M3 全量会话（追加天意 + AI 模块）。
static func build_wired_m3_full(fx: Dictionary, seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	return build_wired_m3(fx, seed, nation_id, true)


static func build_wired_m3_full_default(seed: int = DEFAULT_SEED, nation_id: String = DEFAULT_NATION_ID) -> Dictionary:
	var fx: Dictionary = load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	return build_wired_m3_full(fx, seed, nation_id)


## 从 N1 快照恢复已接线 M3 会话（快照可为 JSON 往返后的字典；seed/nation 取自快照并校验）。
static func restore_wired_m3(snapshot: Dictionary, fx: Dictionary, full: bool = false) -> Dictionary:
	if typeof(snapshot) != TYPE_DICTIONARY:
		return {"ok": false, "code": "BAD_SNAPSHOT", "message": "snapshot 必须为 Dictionary"}
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	if not snapshot.has("seed") or not snapshot.has("nation_id"):
		return {"ok": false, "code": "BAD_SNAPSHOT", "message": "snapshot 缺少 seed/nation_id"}
	var seed_value = snapshot["seed"]
	if typeof(seed_value) != TYPE_INT and typeof(seed_value) != TYPE_FLOAT:
		return {"ok": false, "code": "BAD_SNAPSHOT", "message": "snapshot.seed 必须为数值"}
	var seed_int: int = int(seed_value)
	var nation: String = str(snapshot["nation_id"])
	var cfgr: Dictionary = N1SessionRestore.restore_session(snapshot, make_config(fx, seed_int, nation))
	if not bool(cfgr.get("ok", false)):
		return {"ok": false, "code": str(cfgr.get("code", "SNAPSHOT_RESTORE_FAILED")), "message": str(cfgr.get("message", ""))}
	return _wire_m2(cfgr["session"], seed_int, nation, full, true)


## 读取真实夹具并恢复默认 M3 会话。
static func restore_wired_m3_default(snapshot: Dictionary, full: bool = false) -> Dictionary:
	var fx: Dictionary = load_fixtures()
	if not bool(fx.get("ok", false)):
		return {"ok": false, "code": "FIXTURE_LOAD_FAILED", "message": str(fx.get("error", "夹具加载失败"))}
	return restore_wired_m3(snapshot, fx, full)
