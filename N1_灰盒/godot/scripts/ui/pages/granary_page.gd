extends "res://godot/scripts/ui/pages/structure_page_base.gd"
## W2-04 粮仓/田亩只读占位页：只显示 W3/W4 将接入的账目结构，不展示任何真实粮产或库存数值。


func _ribbon_text() -> String:
	return "占位页 · 粮仓/田亩明细、损耗与账面解释待 W3/W4 接入 · 本页不展示真实数值"


func _structure_title() -> String:
	return "粮仓与田亩占位结构"


func _structure_subtitle() -> String:
	return "从人、地、粮到损耗与分账，后续都应当可以逐项解释。"


func _structure_rows() -> Array:
	return [
		["库存与仓容", "待 W3/W4 接入（占位）"],
		["田亩与地力", "待 W3/W4 接入（占位）"],
		["作物与口粮", "待 W3 接入（占位）"],
		["水利与岁修", "待 W3 接入（占位）"],
		["损耗与陈粮", "待 W3 接入（占位）"],
		["种粮/赈济/军粮", "待 W3/W4 分账接入（占位）"],
	]


func _boundary_rows() -> Array:
	return [
		["数据来源", "占位夹具未提供田地、仓廪或户口明细"],
		["展示规则", "只列账目结构；不编造亩产、库存或损耗数字"],
		["对应工作包", "W3（人、地、粮、畜）与 W4（财政、工程）"],
		["只读边界", "不出现征收、开仓、调配或任何治理按钮"],
	]
