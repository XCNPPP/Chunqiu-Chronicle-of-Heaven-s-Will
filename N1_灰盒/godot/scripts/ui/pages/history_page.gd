extends "res://godot/scripts/ui/pages/structure_page_base.gd"
## W2-04 国史/秘录只读占位页：只列未来史册/秘录结构；不编造历史正文。


func _ribbon_text() -> String:
	return "占位页 · 国史、秘录、占卜批注与因果链待 W6/W7 接入 · 本页不展示真实史册内容"


func _structure_title() -> String:
	return "国史与秘录占位结构"


func _structure_subtitle() -> String:
	return "对外有公开史册，对内留国君真迹与密录；两相对照，才看得出变化。"


func _structure_rows() -> Array:
	return [
		["编年 / 大事年表", "待 W6/W7 接入（占位）"],
		["国君议政纪要", "待 W6 接入（占位）"],
		["占卜与天意批注", "待 W7 接入（占位）"],
		["国君密谈 / 密录", "待 W7 接入（占位）"],
		["因果链与偏差事件", "待 W6/W7 接入（占位）"],
		["人物列传 / 卷宗", "待 W5 之后接入（占位）"],
	]


func _boundary_rows() -> Array:
	return [
		["数据来源", "占位夹具未提供任何历史记录或对话文本"],
		["展示规则", "只列未来卷宗结构；不生成或编造史记正文"],
		["只读边界", "不能改写历史、不可回退事件或修改记录"],
		["对应工作包", "W5（人物与官员）、W6（议政纪要）、W7（国史）"],
	]
