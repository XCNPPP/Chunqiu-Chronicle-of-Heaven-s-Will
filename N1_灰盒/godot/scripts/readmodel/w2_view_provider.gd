extends RefCounted
## W2 只读视图提供者：读取 data/fixtures/w2_*_view.json，按 W2 自有 schema 严格校验后返回。
## 这里没有规则、存档、网络、系统时间、随机数或隐藏状态；错误只带文件/字段路径，不回显绝对磁盘路径。

const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const SchemaValidator = preload("res://godot/scripts/core/schema_validator.gd")

const SCHEMA_PATH := "res://data/schema/w2_view_model.schema.json"
const NORMAL_FIXTURE_PATH := "res://data/fixtures/w2_demo_view.json"
const STRESS_FIXTURE_PATH := "res://data/fixtures/w2_stress_view.json"

const MAX_ENTITIES: int = 260

## 渲染器的固定层序与 schema/夹具语义契约（provider 拒绝乱序/缺项/重复的夹具）。
const LAYER_ORDER: Array[String] = [
	"terrain", "water", "roads", "factions", "economy", "settlements",
	"projects", "flows", "military", "season", "labels",
]
const EXPECTED_KINDS: Array[String] = [
	"region", "town", "village", "field", "project", "mine",
	"workshop", "pasture", "convoy", "caravan", "army", "official",
]
const KIND_TO_LAYER := {
	"region": "factions",
	"town": "settlements",
	"village": "settlements",
	"official": "settlements",
	"field": "economy",
	"mine": "economy",
	"workshop": "economy",
	"pasture": "economy",
	"project": "projects",
	"convoy": "flows",
	"caravan": "flows",
	"army": "military",
}
const PAGE_IDS: Array[String] = [
	"overview", "map", "granary", "finance", "officials", "council", "history", "settings",
]
const SEASON_KEYS: Array[String] = ["spring", "summer", "autumn", "winter"]


static func load_normal() -> Dictionary:
	return load_fixture(NORMAL_FIXTURE_PATH)


static func load_stress() -> Dictionary:
	return load_fixture(STRESS_FIXTURE_PATH)


static func load_fixture(path: String) -> Dictionary:
	var raw: Dictionary = DataCatalog.read_json(path)
	if not bool(raw.get("ok", false)):
		return {"ok": false, "error": str(raw.get("error", "读取视图夹具失败"))}
	var schema_raw: Dictionary = DataCatalog.read_json(SCHEMA_PATH)
	if not bool(schema_raw.get("ok", false)):
		return {"ok": false, "error": "读取 W2 视图 schema 失败：%s" % str(schema_raw.get("error", "未知错误"))}
	var validator: SchemaValidator = SchemaValidator.new()
	var errors: Array = validator.validate(schema_raw["data"], raw["data"])
	if not errors.is_empty():
		return {"ok": false, "error": "视图夹具不符合 w2_view_model.schema.json：%s" % str(errors[0]), "errors": errors}
	var data: Dictionary = raw["data"]
	if (data["entities"] as Array).size() > MAX_ENTITIES:
		return {"ok": false, "error": "视图夹具实体数超过上限 %d" % MAX_ENTITIES}
	var semantic_error: String = _semantic_error(data)
	if not semantic_error.is_empty():
		return {"ok": false, "error": "视图夹具语义校验失败：%s" % semantic_error}
	# 相对 README 路径的短名用于错误/状态展示（不暴露绝对路径）。
	var short_path: String = path.trim_prefix("res://")
	return {"ok": true, "data": data, "fixture": true, "source_path": short_path}


static func validate_fixture(path: String) -> Dictionary:
	# 测试/诊断别名：与 load_fixture 等价。
	return load_fixture(path)


## 语义约束（schema 难以表达的跨字段规则）：返回空串表示通过。
static func _semantic_error(data: Dictionary) -> String:
	var legend: Dictionary = data.get("legend", {}) as Dictionary
	var layers: Array = legend.get("layers", []) as Array
	if layers.size() != LAYER_ORDER.size():
		return "图例 layers 必须按固定顺序包含 %d 个图层" % LAYER_ORDER.size()
	for i in range(LAYER_ORDER.size()):
		var entry: Dictionary = layers[i] as Dictionary
		if str(entry.get("id", "")) != LAYER_ORDER[i]:
			return "图例 layers 必须按固定顺序排列（第 %d 项应为 %s，实际 %s）" % [i + 1, LAYER_ORDER[i], str(entry.get("id", ""))]
	var kinds: Array = legend.get("kinds", []) as Array
	if kinds.size() != EXPECTED_KINDS.size():
		return "图例 kinds 必须唯一且覆盖 %d 类标记" % EXPECTED_KINDS.size()
	var seen_kinds: Dictionary = {}
	for item in kinds:
		var kd: Dictionary = item as Dictionary
		var kind: String = str(kd.get("kind", ""))
		if not EXPECTED_KINDS.has(kind):
			return "图例 kinds 含未知类别：%s" % kind
		if seen_kinds.has(kind):
			return "图例 kinds 必须唯一且覆盖 12 类标记（重复：%s）" % kind
		seen_kinds[kind] = true
	if seen_kinds.size() != EXPECTED_KINDS.size():
		return "图例 kinds 必须唯一且覆盖 12 类标记"
	var pages_obj: Dictionary = data.get("pages", {}) as Dictionary
	var pages: Array = pages_obj.get("items", []) as Array
	if pages.size() != PAGE_IDS.size():
		return "pages 必须恰好包含 %d 个页面" % PAGE_IDS.size()
	var seen_pages: Dictionary = {}
	for item in pages:
		var pg: Dictionary = item as Dictionary
		var pid: String = str(pg.get("id", ""))
		if not PAGE_IDS.has(pid):
			return "pages 含未知页面 id：%s" % pid
		if seen_pages.has(pid):
			return "pages 页面 id 重复：%s" % pid
		seen_pages[pid] = true
	if seen_pages.size() != PAGE_IDS.size():
		return "pages 必须恰好包含 8 个唯一页面"
	var map: Dictionary = data.get("map", {}) as Dictionary
	var seasons: Dictionary = map.get("seasons", {}) as Dictionary
	for sk in SEASON_KEYS:
		if not seasons.has(sk) or not (seasons[sk] is Dictionary):
			return "map.seasons 缺少季节：%s" % sk
	var faction_ids: Dictionary = {}
	for item in map.get("factions", []) as Array:
		var fd: Dictionary = item as Dictionary
		var fid: String = str(fd.get("id", ""))
		if not fid.is_empty():
			faction_ids[fid] = true
	var entities: Array = data.get("entities", []) as Array
	var entity_by_id: Dictionary = {}
	for item in entities:
		var ent: Dictionary = item as Dictionary
		var eid: String = str(ent.get("id", ""))
		if entity_by_id.has(eid):
			return "实体 id 重复：%s" % eid
		entity_by_id[eid] = ent
	for item in entities:
		var ent: Dictionary = item as Dictionary
		var eid: String = str(ent.get("id", ""))
		var kind: String = str(ent.get("kind", ""))
		if not KIND_TO_LAYER.has(kind):
			return "实体 %s 的 kind 未知：%s" % [eid, kind]
		var expected_layer: String = str(KIND_TO_LAYER[kind])
		var actual_layer: String = str(ent.get("layer", ""))
		if actual_layer != expected_layer:
			return "实体 %s 的 layer 与 kind 不匹配：kind=%s 应为 %s，实际 %s" % [eid, kind, expected_layer, actual_layer]
		var anchor: String = str(ent.get("anchor_id", ""))
		if not anchor.is_empty():
			if anchor == eid:
				return "实体 %s 的 anchor_id 不能指向自身" % eid
			if not entity_by_id.has(anchor):
				return "实体 %s 的 anchor_id 引用未知实体：%s" % [eid, anchor]
		var owner: String = str(ent.get("owner_id", ""))
		if not owner.is_empty() and not faction_ids.has(owner):
			return "实体 %s 的 owner_id 引用未知势力：%s" % [eid, owner]
	return ""
