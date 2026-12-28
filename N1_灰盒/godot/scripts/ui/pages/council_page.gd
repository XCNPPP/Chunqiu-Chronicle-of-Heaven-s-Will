extends "res://godot/scripts/ui/pages/structure_page_base.gd"
## W2-04 国策与议政只读占位页：只列未来国策包/祭议结构；不提供选择、占卜、托梦或祭祀按钮。


func _ribbon_text() -> String:
	return "占位页 · 国策包、四时祭祀、议政纪要与天意交互待 W6/W7 接入 · 本页不展示真实国策或纪要"


func _structure_title() -> String:
	return "国策与议政占位结构"


func _structure_subtitle() -> String:
	return "国君带着百官议政、取舍、留档；天意可托梦密谈与批注，但不直接替代规则。"


func _structure_rows() -> Array:
	return [
		["国君年度目标", "待 W6 接入（占位）"],
		["季度国策包", "待 W6 接入（占位）"],
		["四时祭祀", "待 W6/W7 接入（占位）"],
		["议政纪要 / 公开史册", "待 W6 接入（占位）"],
		["天意占卜 / 托梦 / 批注", "待 W7 接入（占位）"],
		["言行核对与后果", "待 W6 接入（占位）"],
	]


func _boundary_rows() -> Array:
	return [
		["数据来源", "占位夹具未提供国策表、纪要或对话正文"],
		["展示规则", "只列占位结构；不编造国策、祭辞或议政文本"],
		["禁止入口", "无国策选择、祭祀、占卜、托梦、批注或降灾按钮"],
		["操作边界", "无模型调用、无论文/纪要把关入口、无状态写回"],
	]
