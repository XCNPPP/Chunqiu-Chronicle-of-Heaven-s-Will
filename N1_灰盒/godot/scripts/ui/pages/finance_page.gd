extends "res://godot/scripts/ui/pages/structure_page_base.gd"
## W2-04 财政只读占位页：只列未来财政/预算/市场结构；不展示真实收支或价格。


func _ribbon_text() -> String:
	return "占位页 · 赋役、预算、工料、工程与价格待 W4 接入 · 本页不展示真实收支"


func _structure_title() -> String:
	return "财政与预算占位结构"


func _structure_subtitle() -> String:
	return "钱的来路、去处与对应的劳役/工料，将来都要能追到来源。"


func _structure_rows() -> Array:
	return [
		["收入结构", "田租 / 口赋 / 关市 / 其他（待 W4）"],
		["支出结构", "官俸 / 军费 / 工程 / 祭祀 / 赈济（待 W4/W5）"],
		["国库与仓廪", "待 W3/W4 接入（占位）"],
		["预算与欠俸", "待 W4/W5 接入（占位）"],
		["工料与工程", "待 W4 接入（占位）"],
		["物价与市场", "待 W4 接入（占位）"],
	]


func _boundary_rows() -> Array:
	return [
		["数据来源", "占位夹具未提供财政数值或价格序列"],
		["展示规则", "只列预算结构；不编造税入、支出或盈亏数字"],
		["关联读数", "地图页；设置页的只读启动诊断"],
		["只读边界", "无加税、征役、拨款或任何治理操作"],
	]
