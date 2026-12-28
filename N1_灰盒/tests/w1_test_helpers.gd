extends RefCounted
## W1 测试辅助：纯函数式夹具，不参与游戏运行。


static func test_registry() -> Dictionary:
	return {
		"schema_version": 1,
		"resources": {
			"grain": {"initial": 10, "min": 0, "max": 20},
			"coin": {"initial": 5, "min": 0, "max": 100},
		},
		"flags": {
			"seeded": {"initial": false},
		},
	}


static func clock_cfg(start_year: int = -770, end_year: int = -768) -> Dictionary:
	return {"schema_version": 1, "start_year": start_year, "end_year": end_year, "days_per_month": 30, "months_per_year": 12}


static func tick() -> Dictionary:
	return {
		"start_year": -770,
		"end_year": -768,
		"year": -770,
		"month": 1,
		"day": 1,
		"days_elapsed": 0,
		"finished": false,
	}


static func make_core(seed_v: int = 42, raw_registry: Dictionary = {}, start_year: int = -770, end_year: int = -768, nation_id: String = "TEST") -> Dictionary:
	var registry: Dictionary = test_registry() if raw_registry.is_empty() else raw_registry
	return {"seed": seed_v, "registry": registry, "start_year": start_year, "end_year": end_year, "nation_id": nation_id}


static func record_handler(order: Array, calls: Array, stage_name: String) -> Callable:
	return func(_rules: RefCounted, ctx: Dictionary) -> Dictionary:
		order.append(stage_name)
		calls.append({
			"stage": stage_name,
			"clock": (ctx["clock"] as Dictionary).duplicate(true),
			"is_month_end": ctx["is_month_end"],
			"is_season_end": ctx["is_season_end"],
			"is_year_end": ctx["is_year_end"],
		})
		return {"ok": true}


static func fail_handler(order: Array, stage_name: String) -> Callable:
	return func(_rules: RefCounted, _ctx: Dictionary) -> Dictionary:
		order.append(stage_name)
		return {"ok": false, "error": "boom"}


static func write_text(abs_path: String, text: String) -> int:
	var f: FileAccess = FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return ERR_CANT_OPEN
	f.store_string(text)
	f.close()
	return OK


static func remove_tree(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)
		return
	var d: DirAccess = DirAccess.open(abs_path)
	if d == null:
		return
	d.list_dir_begin()
	var name: String = d.get_next()
	while not name.is_empty():
		var full: String = abs_path.path_join(name)
		if d.current_is_dir():
			remove_tree(full)
		else:
			DirAccess.remove_absolute(full)
		name = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_path)


static func valid_samples() -> Dictionary:
	var t: Dictionary = tick()
	var samples: Dictionary = {}
	samples["region"] = {
		"id": "REG_ZHAO_01", "name": "测试邑", "nation_id": "QIN", "terrain": "plain",
		"arable_mu": 1000, "pasture_mu": 200, "forest_mu": 100, "water_access": 60,
		"mineral_tags": ["wood", "stone"], "tags": ["test"],
	}
	samples["plot"] = {
		"id": "PLOT_01", "region_id": "REG_ZHAO_01", "area_mu": 100, "soil_grade": 3,
		"initial_fertility": 60, "irrigation_source": "rainfed", "status": "arable", "tags": [],
	}
	samples["crop"] = {
		"id": "millet", "name": "粟", "category": "grain", "planting_months": [2, 3],
		"growing_months": 4, "yield_per_mu": 1.5, "seed_ratio": 0.1, "storage_months": 24,
		"satiety": 80, "nutrient": 55, "drought_tolerance": 70, "flood_tolerance": 30,
		"soil_fertility_cost": 30, "labor_per_mu": 3.5, "tags": [],
	}
	samples["livestock"] = {
		"id": "ox", "name": "牛", "category": "draught", "feed_demand": 20,
		"pasture_demand_mu": 3, "mature_months": 36, "lifespan_months": 180,
		"draft_power": 80, "manure_per_year": 300, "disease_resistance": 55,
		"cold_tolerance": 60, "tags": [],
	}
	samples["good"] = {
		"id": "grain", "name": "粮", "category": "grain", "unit": "石",
		"storable": true, "storage_months": 24, "tags": [],
	}
	samples["project"] = {
		"id": "PROJ_WELL", "name": "水井", "category": "water", "max_level": 2,
		"required_projects": [], "build_costs": {"wood": 10}, "annual_upkeep": {"wood": 1},
		"labor_days_per_level": 30, "allowed_seasons": ["春", "夏", "秋"], "tags": [],
	}
	samples["office"] = {
		"id": "SITU", "name": "司徒", "category": "court", "rank": 1,
		"max_holders": 1, "required_capability": "civil", "parent_office_id": "",
		"duties": ["民政"], "tags": [],
	}
	samples["official"] = {
		"id": "official_test", "name": "某", "age": 35, "origin": "shi",
		"office_id": "SITU", "faction_id": "faction_a",
		"capabilities": {"civil": 60, "finance": 50, "military": 40, "engineering": 45, "justice": 55, "diplomacy": 35, "culture": 50},
		"traits": {"integrity": 70, "diligence": 65, "courage": 50, "candor": 40, "ambition": 45},
		"initial_trust": 60, "health": 90, "salary_grade": 3, "tags": [],
	}
	samples["policy_atom"] = {
		"id": "ECO_TEST", "catalog_no": 1, "name": "测试策", "layer": "economic",
		"status": "available", "domains": ["agriculture"], "seasons_allowed": ["春", "全年"],
		"parameters": [
			{"key": "rate", "label": "幅度", "type": "integer", "min": 0, "max": 10, "default": 1},
		],
		"prerequisites": [], "description": "", "tags": [],
	}
	samples["event"] = {
		"id": "EVT_TEST", "name": "测试事件", "layer": "world", "scope": "nation",
		"trigger": "year_end", "conditions": ["grain < 10"], "weight": 1,
		"cooldown_days": 30, "effects": [{"kind": "resource_add", "target": "grain", "value": -2}],
		"narrative": "测试", "playable": true, "tags": [],
	}
	samples["minutes"] = {
		"id": "MIN_001", "nation_id": "QIN", "ruler_id": "ruler_test", "year": -770,
		"season": "春", "kind": "court", "goals": [], "judgments": [], "tradeoffs": [],
		"expectations": [], "actuals": [], "mood": [], "next_plans": [], "public_summary": "",
		"raw_summary": "", "discrepancies": [], "source_engine": "test", "model": "test", "tick": t.duplicate(true),
		"edited": false,
	}
	samples["state"] = {
		"schema_version": 1, "seed": 42, "nation_id": "TEST",
		"resources": {"grain": 10}, "flags": {"seeded": false},
	}
	samples["decision_record"] = {
		"seq": 1, "kind": "test", "source_id": "W1_TEST", "summary": "测试",
		"tick": t.duplicate(true), "payload": {},
	}
	samples["effect_record"] = {
		"effect_id": 1, "source_id": "W1_TEST", "source_kind": "rule", "bucket": "resource",
		"key": "grain", "op": "add", "requested": 5, "before": 10, "after": 15,
		"applied": 5, "clamped": false, "ok": true, "error": "",
		"tick": t.duplicate(true), "note": "",
	}
	return samples
