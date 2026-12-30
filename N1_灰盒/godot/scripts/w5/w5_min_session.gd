class_name W5MinSession
extends RefCounted
## W5 最小官员系统（S05 / N1-lean）。
## 让"人"开始影响规则：6–8 名官员、6 官职、2 派系；AI 国君经 Gateway 任免；
## 税赋"执行落地"受主官执行系数影响（仅降不升、守恒）、经手主官廉洁低时确定性贪墨；
## 最小考绩与贪墨记录。不做完整 W5 原规划（无真实 LLM/党争/KPI 细化）。
##
## 模块对象遵循 module_host_interface.md §1：static create / handlers / intent_specs /
## on_day / snapshot_state / restore_state / read_model_fragment。
## 财政改动一律经 session.w4_ext("officials", kind, args) 调 w4_official_effect.gd 的
## apply_ext 做确定性机械改动（保持 FiscalV1.validate_container 全不变量）。
##
## 执行系数（整数 bp，0.75–1.25 → 7500..12500；缺员 8000）：
##   exec_bp = clampi(8500 + finance*30 + diligence*10 + integrity*10 - (ambition>70 ? 500 : 0), 7500, 12500)
## 地区主官解析：region_governor（郡守）管 qin_qixi/qin_weibei；其余地区由 finance_minister（治粟内史）直辖；皆缺→缺员 0.80。
## 贪墨（确定性，每月结算一次，经手主官=finance_minister）：integrity<50 时
##   chance_bp = (50-integrity)*50 * (6000+40*diligence)/10000  （每万）
##   roll = fnv1a32(official_id|year|month|integrity|diligence) % 10000；roll < chance_bp 则发生。
##   截留 siphon = min(floor(本期应收总计*500/10000), 国库现金)，国库→external_sector_cash_qian（官囊/吏弊损失）。

const FiscalV1 = preload("res://godot/scripts/economy/fiscal_v1.gd")
const ValueUtils = preload("res://godot/scripts/core/value_utils.gd")

const DATA_PATH := "res://data/w5/w5_officials_v1.json"
const SCHEMA_VERSION := 1

const BASE_BP := 8500
const CAP_MIN := 7500
const CAP_MAX := 12500
const VACANT_BP := 8000
const YEAR_CHANGE_LIMIT := 3
const MISAPPROPRIATION_CAP_BP := 500        # ≤ 该期应收 5%（每万 500）
const MAX_CLIENT_KEY := 64
const MAX_OFFICIAL_ID := 64
const MAX_REASON := 200

# ---- 模块状态（snapshot_state 持久化；不含 W4 财政数据） ----
var _session = null                 # N1LiveSession（仅薄委托调用，不存第二份财政状态）
var _officials: Array = []          # [{id,name,age,origin,office_id,faction_id,capability{...},traits{...},health,initial_trust,salary_grade}]
var _offices: Array = []            # [{id,name,domain,regions:[...]}]
var _factions: Array = []           # [{id,name}]
var _appointments: Dictionary = {}  # office_id -> official_id（含任职者；缺员=无键）
var _change_count_by_year: Dictionary = {}  # year -> {"appoint": int, "dismiss": int}
var _idem: Dictionary = {}          # client_key -> {kind, digest, result}
var _ledger: Array = []             # 模块账本（追加，seq 递增）
var _last_monthly_ym: String = ""   # 已结算的月（去重，读档不重复触发）
var _region_ids: Array = []         # 由 session 财政容器派生（nation 的 8 个地区）


# ======================================================================================
# 构造 / 恢复
# ======================================================================================

static func create(p_session) -> Dictionary:
	if p_session == null or typeof(p_session) != TYPE_OBJECT or not p_session.has_method("w4_ext"):
		return {"ok": false, "code": "BAD_SESSION", "message": "p_session 必须为 N1LiveSession 实例", "module": null}
	var m: W5MinSession = new()
	m._session = p_session
	m._region_ids = _derive_region_ids(p_session)
	var data := m._load_data()
	if not data.get("ok", false):
		return {"ok": false, "code": str(data.get("code", "DATA_LOAD_FAILED")), "message": str(data.get("message", "")), "module": null}
	# 契约 §5「快照数值归一化不得把 int 变成 float」：Godot JSON 把整数面值解析成 float（44→44.0），
	# 这里与 restore_state 同用 _deep_intify，使连续运行载入的 officials/offices/factions 里 age 等整值字段为 int，
	# 与读档续跑路径（restore_state 已 _deep_intify）类型保真一致。官员数据表无真 float 字段（能力/特质/健康/薪资全整数），
	# 不会误伤分数型数值。
	m._offices = _deep_intify((data["offices"] as Array).duplicate(true))
	m._factions = _deep_intify((data["factions"] as Array).duplicate(true))
	m._officials = _deep_intify((data["officials"] as Array).duplicate(true))
	m._appointments = {}
	for o in m._officials:
		var od: Dictionary = o
		var off: String = str(od.get("office_id", ""))
		if off != "":
			m._appointments[off] = str(od["id"])
	m._change_count_by_year = {}
	m._idem = {}
	m._ledger = []
	m._last_monthly_ym = ""
	return {"ok": true, "code": "OK", "message": "", "module": m}


static func _derive_region_ids(p_session) -> Array:
	var ids: Array = []
	if p_session != null and typeof(p_session) == TYPE_OBJECT and p_session.has_method("fiscal_view"):
		var fv: Dictionary = p_session.fiscal_view()
		if typeof(fv.get("private_cash_qian_by_region")) == TYPE_DICTIONARY:
			ids = (fv["private_cash_qian_by_region"] as Dictionary).keys()
	if ids.is_empty():
		ids = ["qin_qixi", "qin_weibei", "jin_fenghui", "jin_jinbeiyuan", "qi_haibin", "qi_linzi", "chu_jianghan", "chu_yunmeng"]
	return ids


func _load_data() -> Dictionary:
	if not FileAccess.file_exists(DATA_PATH):
		return {"ok": false, "code": "DATA_LOAD_FAILED", "message": "官员数据表不存在: " + DATA_PATH}
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return {"ok": false, "code": "DATA_LOAD_FAILED", "message": "无法打开: " + DATA_PATH}
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if parsed == null or typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "code": "DATA_LOAD_FAILED", "message": "官员数据表 JSON 解析失败"}
	var d: Dictionary = parsed
	if int(d.get("schema_version", -1)) != SCHEMA_VERSION:
		return {"ok": false, "code": "DATA_SCHEMA_MISMATCH", "message": "官员数据表 schema_version 必须为 1"}
	for k in ["offices", "factions", "officials"]:
		if typeof(d.get(k)) != TYPE_ARRAY:
			return {"ok": false, "code": "DATA_LOAD_FAILED", "message": "官员数据表缺字段: " + k}
	return {"ok": true, "offices": d["offices"], "factions": d["factions"], "officials": d["officials"]}


func restore_state(state: Dictionary) -> Dictionary:
	if typeof(state) != TYPE_DICTIONARY:
		return {"ok": false, "code": "BAD_OFFICIALS_STATE", "message": "官员模块状态必须为 Dictionary"}
	if state.is_empty():
		return {"ok": false, "code": "MISSING_OFFICIALS_STATE", "message": "旧档无官员模块状态（旧 W4-01 快照）"}
	if int(state.get("schema_version", -1)) != SCHEMA_VERSION:
		return {"ok": false, "code": "OFFICIALS_SCHEMA_VERSION_MISMATCH", "message": "官员模块 schema_version 必须为 1"}
	for k in ["officials", "offices", "factions", "appointments", "change_count_by_year", "idempotency", "ledger", "last_monthly_ym"]:
		if not state.has(k):
			return {"ok": false, "code": "MISSING_OFFICIALS_STATE_FIELD", "message": "官员模块状态缺字段: " + k}
	_officials = _deep_intify((state["officials"] as Array).duplicate(true))
	_offices = _deep_intify((state["offices"] as Array).duplicate(true))
	_factions = _deep_intify((state["factions"] as Array).duplicate(true))
	_appointments = _deep_intify((state["appointments"] as Dictionary).duplicate(true))
	_change_count_by_year = _deep_intify((state["change_count_by_year"] as Dictionary).duplicate(true))
	_idem = _deep_intify((state["idempotency"] as Dictionary).duplicate(true))
	_ledger = _deep_intify((state["ledger"] as Array).duplicate(true))
	_last_monthly_ym = str(state["last_monthly_ym"])
	return {"ok": true, "code": "OK", "message": ""}


# ======================================================================================
# Gateway 接入：intent specs / handlers
# ======================================================================================

func intent_specs() -> Array:
	return [
		{
			"kind": "official_appoint",
			"description": "任命官员到官职（同官可替换；每年任免合计上限 3 次）",
			"actor": ["ai", "offline"],
			"source": "w5",
			"payload_schema": {
				"type": "object",
				"required": ["official_id", "office_id", "client_key"],
				"additionalProperties": false,
				"properties": {
					"official_id": {"type": "string", "minLength": 1, "maxLength": MAX_OFFICIAL_ID},
					"office_id": {"type": "string", "minLength": 1, "maxLength": MAX_OFFICIAL_ID},
					"client_key": {"type": "string", "minLength": 1, "maxLength": MAX_CLIENT_KEY},
				},
			},
		},
		{
			"kind": "official_dismiss",
			"description": "罢免在任官员（转为无职并记录原因）",
			"actor": ["ai", "offline"],
			"source": "w5",
			"payload_schema": {
				"type": "object",
				"required": ["official_id", "reason", "client_key"],
				"additionalProperties": false,
				"properties": {
					"official_id": {"type": "string", "minLength": 1, "maxLength": MAX_OFFICIAL_ID},
					"reason": {"type": "string", "minLength": 1, "maxLength": MAX_REASON},
					"client_key": {"type": "string", "minLength": 1, "maxLength": MAX_CLIENT_KEY},
				},
			},
		},
	]


func handlers() -> Dictionary:
	return {
		"official_appoint": func(actor, payload, context): return _dispatch("official_appoint", actor, payload, context),
		"official_dismiss": func(actor, payload, context): return _dispatch("official_dismiss", actor, payload, context),
	}


func _dispatch(kind: String, actor, payload, context) -> Dictionary:
	if typeof(payload) != TYPE_DICTIONARY:
		return _rej("W5_INVALID_PAYLOAD", "payload 必须为 Dictionary")
	match kind:
		"official_appoint":
			return _h_appoint(actor, payload, context)
		"official_dismiss":
			return _h_dismiss(actor, payload, context)
		_:
			return _rej("W5_INVALID_KIND", "W5 不支持 kind: " + kind)


func _rej(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message, "status": "rejected", "effect": "", "before": {}, "after": {}, "result": {}}


## client_key 业务幂等：同 client_key 同 digest 回放上次 result（不重复变更）；
## 同 client_key 不同 digest 拒绝 OFFICIAL_IDEMPOTENCY_CONFLICT。
## 返回 {"hit": true, "result": ...} / {"hit": true, "conflict": true} / {"hit": false}
func _check_idem(kind: String, client_key: String, digest: String) -> Dictionary:
	if _idem.has(client_key):
		var prior: Dictionary = _idem[client_key]
		if str(prior.get("digest", "")) != digest:
			return {"hit": true, "conflict": true}
		return {"hit": true, "conflict": false, "result": (prior.get("result", {}) as Dictionary).duplicate(true)}
	return {"hit": false, "conflict": false}


func _set_idem(kind: String, client_key: String, digest: String, result: Dictionary) -> void:
	_idem[client_key] = {"kind": kind, "digest": digest, "result": result.duplicate(true)}


func _h_appoint(actor, payload: Dictionary, context) -> Dictionary:
	var official_id := str(payload.get("official_id", ""))
	var office_id := str(payload.get("office_id", ""))
	var client_key := str(payload.get("client_key", ""))
	if client_key == "" or client_key.length() > MAX_CLIENT_KEY:
		return _rej("OFFICIAL_BAD_CLIENT_KEY", "client_key 必须非空且≤%d 字符" % MAX_CLIENT_KEY)
	var digest := "appoint\u001f" + official_id + "\u001f" + office_id
	var idem := _check_idem("official_appoint", client_key, digest)
	if idem.get("conflict", false):
		return _rej("OFFICIAL_IDEMPOTENCY_CONFLICT", "同 client_key 但内容与首次成功不一致")
	if idem.get("hit", false):
		var r: Dictionary = (idem["result"] as Dictionary).duplicate(true)
		return {"ok": true, "code": "OK", "message": "幂等回放", "status": "effective", "effect": r.get("effect", {}), "before": {}, "after": {}, "result": r}

	var off := _official_by_id(official_id)
	if off.is_empty():
		return _rej("OFFICIAL_NOT_FOUND", "未知官员: " + official_id)
	var office := _office_by_id(office_id)
	if office.is_empty():
		return _rej("OFFICE_NOT_FOUND", "未知官职: " + office_id)
	if str(off.get("office_id", "")) != "":
		return _rej("OFFICIAL_ALREADY_APPOINTED", "官员已在任: " + official_id)

	var year := _current_year()
	if _year_change_count(year) >= YEAR_CHANGE_LIMIT:
		return _rej("OFFICIAL_CHANGE_LIMIT", "本年任免已达上限 %d 次" % YEAR_CHANGE_LIMIT)

	var before: Dictionary = {"official_id": official_id, "office_id": office_id, "prior_holder": str(_appointments.get(office_id, ""))}
	var replaced_official := str(_appointments.get(office_id, ""))
	# 同官可替换：目标官职已有任职者则其转为无职。
	if replaced_official != "":
		var ro := _official_by_id(replaced_official)
		if not ro.is_empty():
			ro["office_id"] = ""
	off["office_id"] = office_id
	_appointments[office_id] = official_id
	_bump_year_change(year, "appoint")
	_log({"kind": "official_appoint", "official_id": official_id, "office_id": office_id, "replaced_official_id": replaced_official, "year": year})

	var result := {"official_id": official_id, "office_id": office_id, "replaced_official_id": replaced_official, "year": year}
	var effect := {"kind": "official_appoint", "official_id": official_id, "office_id": office_id, "replaced_official_id": replaced_official}
	_set_idem("official_appoint", client_key, digest, result)
	return {"ok": true, "code": "OK", "message": "任命成功", "status": "effective", "effect": effect, "before": before, "after": {"office_id": office_id, "holder": official_id}, "result": result}


func _h_dismiss(actor, payload: Dictionary, context) -> Dictionary:
	var official_id := str(payload.get("official_id", ""))
	var reason := str(payload.get("reason", ""))
	var client_key := str(payload.get("client_key", ""))
	if client_key == "" or client_key.length() > MAX_CLIENT_KEY:
		return _rej("OFFICIAL_BAD_CLIENT_KEY", "client_key 必须非空且≤%d 字符" % MAX_CLIENT_KEY)
	var digest := "dismiss\u001f" + official_id + "\u001f" + reason
	var idem := _check_idem("official_dismiss", client_key, digest)
	if idem.get("conflict", false):
		return _rej("OFFICIAL_IDEMPOTENCY_CONFLICT", "同 client_key 但内容与首次成功不一致")
	if idem.get("hit", false):
		var r: Dictionary = (idem["result"] as Dictionary).duplicate(true)
		return {"ok": true, "code": "OK", "message": "幂等回放", "status": "effective", "effect": r.get("effect", {}), "before": {}, "after": {}, "result": r}

	var off := _official_by_id(official_id)
	if off.is_empty():
		return _rej("OFFICIAL_NOT_FOUND", "未知官员: " + official_id)
	var office_id := str(off.get("office_id", ""))
	if office_id == "":
		return _rej("OFFICIAL_NOT_APPOINTED", "官员未任职: " + official_id)

	var year := _current_year()
	if _year_change_count(year) >= YEAR_CHANGE_LIMIT:
		return _rej("OFFICIAL_CHANGE_LIMIT", "本年任免已达上限 %d 次" % YEAR_CHANGE_LIMIT)

	var before: Dictionary = {"official_id": official_id, "office_id": office_id, "reason": reason}
	off["office_id"] = ""
	if _appointments.get(office_id, "") == official_id:
		_appointments.erase(office_id)
	_bump_year_change(year, "dismiss")
	_log({"kind": "official_dismiss", "official_id": official_id, "office_id": office_id, "reason": reason, "year": year})

	var result := {"official_id": official_id, "office_id": office_id, "reason": reason, "year": year}
	var effect := {"kind": "official_dismiss", "official_id": official_id, "office_id": office_id, "reason": reason}
	_set_idem("official_dismiss", client_key, digest, result)
	return {"ok": true, "code": "OK", "message": "罢免成功", "status": "effective", "effect": effect, "before": before, "after": {"office_id": "", "former_holder": official_id}, "result": result}


# ======================================================================================
# 每日钩子（确定性；不得用墙钟/无种子 RNG）
# ======================================================================================

func on_day(session) -> Dictionary:
	var clock: Dictionary = session.clock_snapshot()
	var year := int(clock["year"])
	var month := int(clock["month"])
	var ym := FiscalV1.ym_key(year, month)
	if ym == _last_monthly_ym:
		return {"ok": true}
	var fv: Dictionary = session.fiscal_view()
	var poll: Dictionary = fv.get("monthly_poll", {})
	if typeof(poll) != TYPE_DICTIONARY or poll.is_empty():
		# 本月征收日未到（尚无月税行），不动。
		return {"ok": true}
	# 本月征收已发生：做执行系数调整 + 贪墨检定，并去重。
	var r := _monthly_settle(session, year, month, poll)
	if not r.get("ok", false):
		return r
	_last_monthly_ym = ym
	return {"ok": true}


func _monthly_settle(session, year: int, month: int, poll: Dictionary) -> Dictionary:
	var ym := FiscalV1.ym_key(year, month)
	# 1) 税收执行落地调整（仅降不升）
	var adjustments: Array = []
	for rid in poll.keys():
		var row: Dictionary = poll[rid]
		var lead := _region_lead(str(rid))
		var bp := int(lead["bp"])
		if bp >= 10000:
			continue
		var own_today := int(row["own_due_qian"]) - int(row["deferred_qian"])
		var effective_own := mini(own_today, (own_today * bp) / 10000)
		var own_paid := mini(int(row["gross_paid_qian"]), own_today)
		var own_reduction := maxi(0, own_paid - effective_own)
		if own_reduction <= 0:
			continue
		var target_gross := int(row["gross_paid_qian"]) - own_reduction
		adjustments.append({"region_id": str(rid), "target_gross_qian": target_gross})
	if not adjustments.is_empty():
		var before_adj: Dictionary = session.fiscal_view()
		var ext1: Dictionary = session.w4_ext("officials", "tax_exec_adjust", {"year": year, "month": month, "adjustments": adjustments})
		if not ext1.get("ok", false):
			return {"ok": false, "code": str(ext1.get("code", "W4_EXT_FAILED")), "message": str(ext1.get("message", "税收执行调整失败"))}
		var after_adj: Dictionary = session.fiscal_view()
		_log({"kind": "tax_exec_adjust", "ym": ym, "year": year, "month": month, "regions_changed": int(ext1.get("regions_changed", 0)), "total_delta_qian": int(ext1.get("total_delta_qian", 0))})
		session.record_rule_receipt("official_tax_exec", "OK", "官员执行系数调整本月实征（差额退民户现金并记欠项）",
			{"kind": "official_tax_exec", "ym": ym, "total_delta_qian": int(ext1.get("total_delta_qian", 0)), "regions_changed": int(ext1.get("regions_changed", 0))},
			before_adj, after_adj, ext1.duplicate(true), "rule")

	# 2) 贪墨检定（经手主官=finance_minister）
	var fm_id := str(_appointments.get("finance_minister", ""))
	if fm_id != "":
		var fm := _official_by_id(fm_id)
		if not fm.is_empty() and int(fm["traits"].get("integrity", 0)) < 50:
			if _will_misappropriate(fm, year, month):
				var total_collectible := 0
				for rid in poll.keys():
					total_collectible += int((poll[rid] as Dictionary)["collectible_due_qian"])
				var siphon := mini((total_collectible * MISAPPROPRIATION_CAP_BP) / 10000, int(session.fiscal_view()["treasury_cash_qian"]))
				if siphon > 0:
					var before_c: Dictionary = session.fiscal_view()
					var ext2: Dictionary = session.w4_ext("officials", "misappropriate", {"siphon_qian": siphon, "official_id": fm_id, "year": year, "month": month})
					if not ext2.get("ok", false):
						return {"ok": false, "code": str(ext2.get("code", "W4_EXT_FAILED")), "message": str(ext2.get("message", "贪墨截留失败"))}
					var after_c: Dictionary = session.fiscal_view()
					_log({"kind": "official_misappropriate", "ym": ym, "year": year, "month": month, "official_id": fm_id, "siphon_qian": siphon, "loss_account": "official_misappropriation"})
					session.record_rule_receipt("official_misappropriate", "OK", "主官 %s 截留 %d 钱入官囊（国库→官囊/吏弊损失）" % [fm_id, siphon],
						{"kind": "official_misappropriate", "official_id": fm_id, "siphon_qian": siphon, "ym": ym},
						before_c, after_c, ext2.duplicate(true), "official_mistake")
	return {"ok": true}


func _will_misappropriate(official: Dictionary, year: int, month: int) -> bool:
	var tr: Dictionary = official.get("traits", {})
	var integrity := int(tr.get("integrity", 0))
	var diligence := int(tr.get("diligence", 0))
	if integrity >= 50:
		return false
	var chance_bp := (50 - integrity) * 50
	chance_bp = (chance_bp * (6000 + 40 * diligence)) / 10000
	var seed_text := "%s|%d|%d|%d|%d" % [str(official["id"]), year, month, integrity, diligence]
	var roll := _fnv1a32(seed_text) % 10000
	return roll < chance_bp


## 32-bit FNV-1a（确定性哈希，禁止无种子 RNG / 墙钟）。
func _fnv1a32(s: String) -> int:
	var h: int = 2166136261
	for i in range(s.length()):
		h = (h ^ s.unicode_at(i)) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return h


# ======================================================================================
# 快照
# ======================================================================================

func snapshot_state() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"officials": _officials.duplicate(true),
		"offices": _offices.duplicate(true),
		"factions": _factions.duplicate(true),
		"appointments": _appointments.duplicate(true),
		"change_count_by_year": _change_count_by_year.duplicate(true),
		"idempotency": _idem.duplicate(true),
		"ledger": _ledger.duplicate(true),
		"last_monthly_ym": _last_monthly_ym,
	}


# ======================================================================================
# 读模型片段（深拷贝，不改内部状态）
# ======================================================================================

func read_model_fragment(sections: Array = []) -> Dictionary:
	var officials_frag := {
		"available": true,
		"source": "real_rules",
		"schema_version": SCHEMA_VERSION,
		"officials": _officials.duplicate(true),
		"appointments": _appointments.duplicate(true),
		"offices": _offices_view(),
		"factions": _factions_view(),
		"execution_modifiers": _execution_modifiers(),
		"recent_events": _recent_events(6),
	}
	var out: Dictionary = {}
	if sections.is_empty() or sections.has("officials"):
		out["officials"] = officials_frag
	if sections.is_empty() or sections.has("headline_extra"):
		out["headline_extra"] = {"officials_dynamic": _headline()}
	return out


func _offices_view() -> Array:
	var out: Array = []
	for o in _offices:
		var od: Dictionary = (o as Dictionary).duplicate(true)
		var oid := str(od.get("id", ""))
		od["holder_official_id"] = str(_appointments.get(oid, ""))
		od["vacant"] = not _appointments.has(oid)
		out.append(od)
	return out


func _factions_view() -> Array:
	var counts: Dictionary = {}
	for o in _officials:
		var fid := str((o as Dictionary).get("faction_id", ""))
		counts[fid] = int(counts.get(fid, 0)) + 1
	var out: Array = []
	for f in _factions:
		var fd: Dictionary = (f as Dictionary).duplicate(true)
		fd["member_count"] = int(counts.get(str(fd.get("id", "")), 0))
		out.append(fd)
	return out


func _execution_modifiers() -> Dictionary:
	var out: Dictionary = {}
	for rid in _region_ids:
		var lead := _region_lead(str(rid))
		out[str(rid)] = {
			"bp": int(lead["bp"]),
			"multiplier": float(lead["bp"]) / 10000.0,
			"source_official_id": str(lead["official_id"]),
			"reason": str(lead["reason"]),
		}
	return out


func _recent_events(n: int) -> Array:
	var out: Array = []
	var start := maxi(0, _ledger.size() - n)
	for i in range(start, _ledger.size()):
		out.append((_ledger[i] as Dictionary).duplicate(true))
	return out


func _headline() -> String:
	if _ledger.is_empty():
		return "官员初立，朝堂待命。"
	var last: Dictionary = _ledger[_ledger.size() - 1]
	match str(last.get("kind", "")):
		"official_appoint":
			return "任命 %s 为 %s。" % [str(last.get("official_id", "")), _office_name(str(last.get("office_id", "")))]
		"official_dismiss":
			return "罢免 %s（%s）。" % [str(last.get("official_id", "")), str(last.get("reason", ""))]
		"official_misappropriate":
			return "主官 %s 被查出截留 %d 钱。" % [str(last.get("official_id", "")), int(last.get("siphon_qian", 0))]
		"tax_exec_adjust":
			return "本月税收执行因吏治偏差调整。"
		_:
			return "官员动态更新。"
	return "官员动态更新。"


# ======================================================================================
# 内部工具
# ======================================================================================

func _official_by_id(id: String) -> Dictionary:
	for o in _officials:
		if str((o as Dictionary).get("id", "")) == id:
			return o
	return {}


func _office_by_id(id: String) -> Dictionary:
	for o in _offices:
		if str((o as Dictionary).get("id", "")) == id:
			return o
	return {}


func _office_name(id: String) -> String:
	var o := _office_by_id(id)
	if o.is_empty():
		return id
	return str(o.get("name", id))


func _exec_bp_of(official: Dictionary) -> int:
	var cap: Dictionary = official.get("capability", {})
	var tr: Dictionary = official.get("traits", {})
	var finance := int(cap.get("finance", 0))
	var diligence := int(tr.get("diligence", 0))
	var integrity := int(tr.get("integrity", 0))
	var ambition := int(tr.get("ambition", 0))
	var bp := BASE_BP + finance * 30 + diligence * 10 + integrity * 10
	if ambition > 70:
		bp -= 500
	return clampi(bp, CAP_MIN, CAP_MAX)


## 地区主官解析：region_governor 管其 regions；其余地区由 finance_minister 直辖；皆缺→缺员 0.80。
func _region_lead(region_id: String) -> Dictionary:
	var gov := _office_by_id("region_governor")
	if not gov.is_empty() and (gov.get("regions", []) as Array).has(region_id):
		var hid := str(_appointments.get("region_governor", ""))
		if hid != "":
			var ho := _official_by_id(hid)
			if not ho.is_empty():
				return {"bp": _exec_bp_of(ho), "official_id": hid, "reason": "郡守主官"}
	var fid := str(_appointments.get("finance_minister", ""))
	if fid != "":
		var fo := _official_by_id(fid)
		if not fo.is_empty():
			return {"bp": _exec_bp_of(fo), "official_id": fid, "reason": "治粟内史主官"}
	return {"bp": VACANT_BP, "official_id": "", "reason": "缺员(默认0.80)"}


func _current_year() -> int:
	if _session != null and _session.has_method("clock_snapshot"):
		return int((_session.clock_snapshot() as Dictionary).get("year", 0))
	return 0


func _year_change_count(year: int) -> int:
	var d: Dictionary = _change_count_by_year.get(str(year), {})
	return int(d.get("appoint", 0)) + int(d.get("dismiss", 0))


func _bump_year_change(year: int, kind: String) -> void:
	var key := str(year)
	var d: Dictionary = _change_count_by_year.get(key, {})
	if d.is_empty():
		d = {"appoint": 0, "dismiss": 0}
	d[kind] = int(d.get(kind, 0)) + 1
	_change_count_by_year[key] = d


func _log(detail: Dictionary) -> void:
	var entry: Dictionary = detail.duplicate(true)
	entry["seq"] = _ledger.size() + 1
	_ledger.append(entry)


static func _deep_intify(value):
	match typeof(value):
		TYPE_DICTIONARY:
			for k in (value as Dictionary).keys():
				(value as Dictionary)[k] = _deep_intify((value as Dictionary)[k])
			return value
		TYPE_ARRAY:
			for i in range((value as Array).size()):
				(value as Array)[i] = _deep_intify((value as Array)[i])
			return value
		TYPE_FLOAT:
			if ValueUtils.is_integral(value):
				return int(value)
			return value
		_:
			return value
