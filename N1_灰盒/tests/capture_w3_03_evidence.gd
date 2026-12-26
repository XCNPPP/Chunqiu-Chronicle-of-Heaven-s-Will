extends SceneTree
## W3-03 实测证据采集（只读表/全内存会话）。
## 无头运行：Godot…console.exe --headless --path N1_灰盒 --script res://tests/capture_w3_03_evidence.gd
## 只写 docs/W3_经济核心A_人地粮畜/evidence/w3_03_evidence.json 与 w3_03_evidence.md。
## 数值全部来自真实 EconomyLoader v3 / EconomySession v3 运行；不写存档、不手填业务结果。

const EconomyLoader = preload("res://godot/scripts/economy/economy_loader.gd")
const EconomySession = preload("res://godot/scripts/economy/economy_session.gd")
const DataCatalog = preload("res://godot/scripts/core/data_catalog.gd")
const DIR := "res://docs/W3_经济核心A_人地粮畜/evidence/"


func _initialize() -> void:
	var lr: Dictionary = EconomyLoader.load_tables_v3()
	if not bool(lr.get("ok", false)):
		print("FAIL loader: ", lr)
		quit(1)
		return
	var tables: Dictionary = lr["tables"]
	var clock: Dictionary = DataCatalog.load_clock_config()["data"]
	var reg: Dictionary = DataCatalog.load_state_registry()["data"]

	# 1) 对照：未追肥，满 365 日后收获。
	var rc: Dictionary = EconomySession.create_v3(42, clock, reg, "QIN", tables)
	if not bool(rc.get("ok", false)):
		print("FAIL create control: ", rc)
		quit(1)
		return
	var s: RefCounted = rc["session"]
	var run_ok: bool = bool(s.run_days(365).get("ok", false))
	var hr: Dictionary = s.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	var hfact: Dictionary = {}
	for f in s._core._ledger:
		if str(f.get("kind", "")) == "harvest_yield":
			hfact = f
	var snap: Dictionary = s.snapshot()
	var rr: Dictionary = EconomySession.from_snapshot(snap, reg, tables)
	var roundtrip_ok: bool = bool(rr.get("ok", false)) and EconomyLoader.canonical_text(rr["session"].snapshot()) == EconomyLoader.canonical_text(snap)

	# 2) 追肥处理：同 seed42，第 11 日对同一地块追肥，同法推进到第 365 日收获。
	var rf: Dictionary = EconomySession.create_v3(42, clock, reg, "QIN", tables)
	var sf: RefCounted = rf["session"]
	sf.run_days(11)
	var area: int = int(sf.get_plot("qin_qixi_p02")["plot"]["sown_area_mu"])
	var days_bp: int = int(tables["operation_params"]["operations_by_crop"]["wheat"]["fertilize_apply"]["days_per_mu_bp"])
	var need: int = (area * days_bp + 9999) / 10000
	var fert_req: Dictionary = {"kind": "labor_allocate", "region_id": "qin_qixi", "demands": [{"demander": "field:fertilize_apply", "use": "farm_fertility", "priority": 4, "days_needed": need, "plot_id": "qin_qixi_p02", "operation": "fertilize_apply", "area_mu": area, "crop_id": "wheat"}]}
	var fr: Dictionary = sf.economy_request(fert_req)
	var frun: bool = bool(sf.run_days(353).get("ok", false))
	var hfr: Dictionary = sf.economy_request({"kind": "harvest", "region_id": "qin_qixi", "plot_id": "qin_qixi_p02"})
	var hff: Dictionary = {}
	for f in sf._core._ledger:
		if str(f.get("kind", "")) == "harvest_yield":
			hff = f

	# 3) W3-02 v2 哈希仍可取（旧路径只读）。
	var v2: Dictionary = EconomyLoader.load_tables_v2()
	var data: Dictionary = {
		"step": "W3-03",
		"evidence_kind": "real_headless_run",
		"loader_ok": true,
		"v3_table_keys": tables.keys(),
		"v3_table_hash": str(lr.get("table_hash", "")),
		"v2_table_hash": str(v2.get("table_hash", "")),
		"seed": 42,
		"nation": "QIN",
		"control": {"run_days_365_ok": run_ok, "harvest_ok": bool(hr.get("ok", false)), "harvest_error": str(hr.get("error", "")), "yield_breakdown": hfact, "snapshot_roundtrip_ok": roundtrip_ok, "snapshot_roundtrip_error": str(rr.get("error", ""))},
		"fertilized": {"fertilize_req_ok": bool(fr.get("ok", false)), "fertilize_req_code": str(fr.get("code", "")), "run_days_353_ok": frun, "harvest_ok": bool(hfr.get("ok", false)), "yield_breakdown": hff},
		"ledger_kind_counts": {},
	}
	var counts: Dictionary = {}
	for f in s._core._ledger:
		var k: String = str(f.get("kind", ""))
		counts[k] = int(counts.get(k, 0)) + 1
	data["ledger_kind_counts"] = counts
	var jf: FileAccess = FileAccess.open(DIR + "w3_03_evidence.json", FileAccess.WRITE)
	if jf == null:
		print("FAIL open json")
		quit(1)
		return
	jf.store_string(JSON.stringify(data, "\t") + "\n")
	jf.close()

	var lines: Array = []
	lines.append("# W3-03 实测证据（由 capture_w3_03_evidence.gd 真实运行生成）")
	lines.append("")
	lines.append("- 生成方式：Godot 4.7.2 headless，`res://tests/capture_w3_03_evidence.gd`；数值不手填。")
	lines.append("- 装载：`EconomyLoader.load_tables_v3()`；共有表：%s。" % ", ".join(PackedStringArray(tables.keys())))
	lines.append("- **v3 table_hash**：`%s`" % str(lr.get("table_hash", "")))
	lines.append("- v2 table_hash（旧路径，只读校验）：`%s`" % str(v2.get("table_hash", "")))
	lines.append("- 种子 42 / 国 QIN；对照与处理各是独立新会话，仅处理组在播后第 11 日加一次小麦 `fertilize_apply`。")
	lines.append("")
	lines.append("## 1. 对照（无追肥）YieldBreakdown（完整事实见 JSON）")
	lines.append("")
	lines.append("```json")
	lines.append(JSON.stringify(hfact.get("yield_breakdown", {}), "\t"))
	lines.append("```")
	lines.append("")
	lines.append("- run_days(365) ok=%s；harvest ok=%s；快照恢复并逐规范文本相等=%s。" % [str(run_ok), str(hr.get("ok", false)), str(roundtrip_ok)])
	lines.append("")
	lines.append("## 2. 追肥单变量对照")
	lines.append("")
	var bc: Dictionary = hfact.get("yield_breakdown", {})
	var bf: Dictionary = hff.get("yield_breakdown", {})
	lines.append("| 字段 | 对照（无追肥） | 处理（追肥一次） |")
	lines.append("|---|---:|---:|")
	for k in ["fertility_factor_bp", "water_bp", "management_bp", "disaster_bp_remain", "potential_output_per_mu", "gross_candidate_he", "field_harvest_loss_he", "net_harvest_he", "net_output_per_mu"]:
		lines.append("| %s | %s | %s |" % [k, str(bc.get(k, "-")), str(bf.get(k, "-"))])
	lines.append("")
	lines.append("- 处理组追肥请求 ok=%s（code=%s）；推进到第 365 日 ok=%s；harvest ok=%s。" % [str(fr.get("ok", false)), str(fr.get("code", "")), str(frun), str(hfr.get("ok", false))])
	var duel_ok: bool = run_ok and bool(hr.get("ok", false)) and bool(fr.get("ok", false)) and frun and bool(hfr.get("ok", false))
	var only_fertility_changed: bool = duel_ok and int(bf.get("fertility_factor_bp", -1)) > int(bc.get("fertility_factor_bp", -1)) and int(bf.get("water_bp", -1)) == int(bc.get("water_bp", -1)) and int(bf.get("management_bp", -1)) == int(bc.get("management_bp", -1)) and int(bf.get("disaster_bp_remain", -1)) == int(bc.get("disaster_bp_remain", -1))
	if only_fertility_changed:
		lines.append("- 实测判定（由上面两次真实运行的字段自动比较）：两次完整运行和追肥均成功；处理组仅 fertility_factor_bp 提高，water_bp / management_bp / disaster_bp_remain 均与对照相同，随后的单产差可由该链复算。")
	else:
		lines.append("- 实测判定：对照/追肥链未全部成功或未满足单变量条件，**不得**据本表宣称追肥只改变 fertility；请查看 JSON 里的 ok/code 与字段。")
	lines.append("")
	lines.append("## 3. 对照会话事实计数")
	lines.append("")
	for k in counts.keys():
		lines.append("- `%s`: %s" % [k, str(counts[k])])
	lines.append("")
	lines.append("> 全量自动测试与回归结果见 `w3_03_test_output.txt` / `w3_03_regression_summary.txt`；本文件只记上面这一组真实运行的可重放数值。")
	var mf: FileAccess = FileAccess.open(DIR + "w3_03_evidence.md", FileAccess.WRITE)
	if mf == null:
		print("FAIL open md")
		quit(1)
		return
	mf.store_string("\n".join(PackedStringArray(lines)) + "\n")
	mf.close()
	print("W3-03 evidence written: control_net=", int(bc.get("net_harvest_he", -1)), " fertilized_net=", int(bf.get("net_harvest_he", -1)), " roundtrip=", roundtrip_ok)
	quit(0)
