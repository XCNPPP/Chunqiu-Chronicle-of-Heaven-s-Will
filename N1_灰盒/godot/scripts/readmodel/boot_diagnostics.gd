extends RefCounted
## W2-04 启动自检的“纯数据”边界：真实读一次 W1 数据/内核做诊断，再把结果压成
## 只有字符串与数字的展示数据返回。调用方不持有任何对象引用，展示层也不认识内核类型。

const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const RulesCore = preload("res://godot/scripts/core/rules_core.gd")
const GameClock = preload("res://godot/scripts/core/game_clock.gd")
const RngStreams = preload("res://godot/scripts/core/rng_streams.gd")
const SaveStore = preload("res://godot/scripts/core/save_store.gd")

const DIAGNOSTIC_SEED: int = 20261226
const W1_SCHEMA_KEYS: Array[String] = [
	"region", "plot", "crop", "livestock", "good", "project", "office", "official",
	"policy_atom", "event", "minutes", "decision_record", "effect_record", "state",
]


static func year_label(year_value: int) -> String:
	var y: int = absi(year_value)
	if year_value < 0:
		return "公元前 %d 年" % y
	if year_value == 0:
		return "公元元年"
	return "公元 %d 年" % y


static func season_name(month_value: int) -> String:
	var m: int = clampi(month_value, 1, GameClock.MONTHS_PER_YEAR)
	return str(GameClock.SEASONS[(m - 1) / 3])


static func season_month_name(month_value: int) -> String:
	var m: int = clampi(month_value, 1, GameClock.MONTHS_PER_YEAR)
	return str(GameClock.SEASON_MONTH_NAMES[(m - 1) % 3])


static func _fail_row(label: String, message: String) -> Dictionary:
	return {
		"ok": false,
		"error": message,
		"seed": DIAGNOSTIC_SEED,
		"rows": [{"key": "error", "label": label, "value": message}],
		"counts": {},
	}


static func collect() -> Dictionary:
	var manifest_res: Dictionary = DataCatalog.load_schema_manifest()
	if not bool(manifest_res.get("ok", false)):
		return _fail_row("数据契约", "W1 schema 清单不可读：%s" % str(manifest_res.get("error", "未知错误")))
	var manifest: Dictionary = manifest_res["data"] as Dictionary
	var schemas: Dictionary = manifest["schemas"] as Dictionary
	var total_schemas: int = schemas.size()
	var w1_present: int = 0
	var w1_readable: int = 0
	for key in W1_SCHEMA_KEYS:
		if schemas.has(key):
			w1_present += 1
			if bool(DataCatalog.read_json(DataCatalog.SCHEMA_DIR + str(schemas[key])).get("ok", false)):
				w1_readable += 1
	if w1_readable != W1_SCHEMA_KEYS.size():
		return _fail_row("数据契约", "W1 契约 %d/%d 可读（清单缺项或文件损坏）" % [w1_readable, W1_SCHEMA_KEYS.size()])
	var total_readable: int = 0
	for key in schemas.keys():
		if bool(DataCatalog.read_json(DataCatalog.SCHEMA_DIR + str(schemas[key])).get("ok", false)):
			total_readable += 1
	if total_readable != total_schemas:
		return _fail_row("数据契约", "W1 契约 %d/%d 可读，但全量 schema 仅 %d/%d 可读" % [w1_readable, W1_SCHEMA_KEYS.size(), total_readable, total_schemas])

	var clock_res: Dictionary = DataCatalog.load_clock_config()
	if not bool(clock_res.get("ok", false)):
		return _fail_row("时钟", str(clock_res.get("error", "时钟配置不可读")))
	var clock_cfg: Dictionary = clock_res["data"] as Dictionary
	var registry_res: Dictionary = DataCatalog.load_state_registry()
	if not bool(registry_res.get("ok", false)):
		return _fail_row("状态写入闸", "状态登记表不可读：%s" % str(registry_res.get("error", "未知错误")))
	var registry: Dictionary = registry_res["data"] as Dictionary

	var created: Dictionary = RulesCore.create(DIAGNOSTIC_SEED, clock_cfg, registry, "N1_DIAGNOSTICS")
	if not bool(created.get("ok", false)):
		return _fail_row("启动自检", "N1 规则内核初始化失败：%s" % str(created.get("error", "未知错误")))
	var rules = created["rules"]
	var view: Dictionary = rules.get_view() as Dictionary
	var state_view: Dictionary = view.get("state", {}) as Dictionary
	var resources: Dictionary = state_view.get("resources", {}) as Dictionary
	var flags: Dictionary = state_view.get("flags", {}) as Dictionary
	var effect_count: int = int(view.get("ledger_count", view.get("effect_count", 0)))
	var clock: Dictionary = view.get("clock", {}) as Dictionary
	var year_value: int = int(clock.get("year", clock_cfg["start_year"]))
	var month_value: int = int(clock.get("month", 1))

	var rows: Array = [
		{
			"key": "data_contract",
			"label": "数据契约",
			"value": "W1 契约 %d/%d 可读 · 全量 %d/%d 可读 · 引擎不直接写状态" % [w1_readable, W1_SCHEMA_KEYS.size(), total_readable, total_schemas],
		},
		{
			"key": "clock",
			"label": "时钟",
			"value": "%s · %s%s月 · 每年 %d 日（%d 月 × %d 日）" % [year_label(year_value), season_name(month_value), season_month_name(month_value), GameClock.DAYS_PER_YEAR, GameClock.MONTHS_PER_YEAR, GameClock.DAYS_PER_MONTH],
		},
		{
			"key": "write_gate",
			"label": "状态写入闸",
			"value": "已生效 · 资源 %d 项 · 标记 %d 项 · 审计记录 %d 条" % [resources.size(), flags.size(), effect_count],
		},
		{
			"key": "rng",
			"label": "确定性随机",
			"value": "固定种子 · 天气/虫害/疫病/官员失误 等 %d 个分域独立" % RngStreams.DOMAINS.size(),
		},
		{
			"key": "save",
			"label": "存档",
			"value": "独立目录 %s/（与 v0.2 原型隔离）" % SaveStore.DEFAULT_DIR,
		},
		{
			"key": "scope",
			"label": "当前范围",
			"value": "N1 W2 灰盒 · 2D 只读地图与 8 页只读外壳 · 未做经济/官员/AI 国君玩法",
		},
	]
	return {
		"ok": true,
		"error": "",
		"seed": DIAGNOSTIC_SEED,
		"rows": rows,
		"counts": {
			"w1_schemas_readable": w1_readable,
			"w1_schemas_total": W1_SCHEMA_KEYS.size(),
			"all_schemas_readable": total_readable,
			"all_schemas_total": total_schemas,
			"year": year_value,
			"month": month_value,
			"days_per_year": GameClock.DAYS_PER_YEAR,
			"months_per_year": GameClock.MONTHS_PER_YEAR,
			"days_per_month": GameClock.DAYS_PER_MONTH,
			"rng_domains": RngStreams.DOMAINS.size(),
			"audit_count": effect_count,
			"save_dir": SaveStore.DEFAULT_DIR,
		},
	}
