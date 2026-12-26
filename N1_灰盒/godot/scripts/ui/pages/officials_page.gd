extends "res://godot/scripts/ui/pages/structure_page_base.gd"
## W2-04 官员只读占位页：只列未来官员/官署结构；不生成假人名、假能力或假派系。


func _ribbon_text() -> String:
	return "占位页 · 官员花名册、官署、举荐、考绩与党争待 W5 接入 · 本页不展示真实官员数据"


func _structure_title() -> String:
	return "官员与官署占位结构"


func _structure_subtitle() -> String:
	return "国君之下是一群会办事、也会办砸事的活人，而不是一组百分比加成。"


func _structure_rows() -> Array:
	return [
		["官员花名册", "待 W5 接入（占位）"],
		["官职与官署", "待 W5 接入（占位）"],
		["选才与举荐", "待 W5 接入（占位）"],
		["考绩与巡察", "待 W5 接入（占位）"],
		["贪墨与虚报", "待 W5 接入（占位）"],
		["派系与党争", "待 W5 接入（占位）"],
		["君心与官心", "待 W5/W6 接入（占位）"],
	]


func _boundary_rows() -> Array:
	var marker_count: int = int((shell_context.get("kind_counts", {}) as Dictionary).get("official", 0))
	return [
		["数据来源", "占位夹具未提供官员名册；仅有 %d 个地图官吏占位标记" % marker_count],
		["展示规则", "不编造任何人名、才具、品性或派系属性"],
		["操作边界", "无任免、赏罚、派系互动或任何治理按钮"],
		["对应工作包", "W5（官员与行政核心）、W6（国君与议政）"],
		["只读边界", "本页只读；地图上的官吏标记不等于官员名册"],
	]
