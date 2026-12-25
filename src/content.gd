extends RefCounted
## 第一版固定内容：不随时间、模型或界面改变。
## 规则层只读取这里的数据；AI 只能从这些合法条目里选 ID。

const DIRECTIONS: Array[String] = ["military", "diplomacy", "economy", "education"]

const DIRECTION_INFO := {
	"military": {
		"label": "军事",
		"glyph": "武",
		"motto": "缮甲固圉",
		"color": Color("#8f3b2f"),
	},
	"diplomacy": {
		"label": "外交",
		"glyph": "交",
		"motto": "结信诸侯",
		"color": Color("#3d6270"),
	},
	"economy": {
		"label": "经济",
		"glyph": "仓",
		"motto": "阜财足食",
		"color": Color("#8b6a2f"),
	},
	"education": {
		"label": "教育",
		"glyph": "教",
		"motto": "化民成俗",
		"color": Color("#42634d"),
	},
}

## 龟卜五档，下标 0..4；花费 = 1..5，增长加持 = 0..20%，约束强度 = 20%..100%。
const TIER_NAMES: Array[String] = ["凶", "不吉", "小吉", "中吉", "大吉"]
const TIER_COSTS: Array[int] = [1, 2, 3, 4, 5]
const TOTAL_MANDATE_POINTS := 15
const MAX_RESOURCE := 100
## 年份沿用中国历史教材的带符号写法：公元前为负数，公元后为正数。
## 界面与导出统一显示绝对值，规则里的先后比较则直接按年份大小判断。
const START_YEAR := -518
const FINAL_YEAR := -516

const POWER_WEIGHTS := {"grain": 0.30, "military": 0.35, "support": 0.35}
const BOOST_FIELD := {
	"military": "military",
	"diplomacy": "support",
	"economy": "grain",
	"education": "support",
}

## 岁计常量。预测与实际使用同一套规则，唯一差别是国君是否按“天意所料”的方式行事。
const BASE_HARVEST := 18
const CONSUMPTION_BASE := 10
const CONSUMPTION_PER_MILITARY := 8
const MILITARY_ATTRITION := 2
const SUPPORT_FATIGUE := 1
const BASE_RIVAL_GROWTH := 5
const REFORM_INCOME_PER_LEVEL := 2
const MAX_REFORM_LEVEL := 3

## 天意所料与岁末实录之间，三项资源绝对偏差之和达到此数即记作“乌龙事件”。
const WULONG_THRESHOLD := 19

const NATIONS := {
	"qin": {
		"name": "秦",
		"ruler": "秦哀公",
		"epithet": "西陲耕战之国",
		"persona": "务实果决 · 以耕战为本",
		"intro": "偏居西陲，地薄而民悍。不慕虚礼，最重仓廪与甲兵。",
		"grain": 46,
		"military": 34,
		"support": 50,
		"rival_name": "晋国",
		"rival_score": 50,
		"brain": {
			"weights": {"grain": 1.15, "military": 0.95, "support": 0.82, "rival": 0.95},
			"ideal_ambition": 3.1,
			"turtle_respect": 0.32,
			"shibu_respect": 0.30,
			"ambition_penalty": 0.55,
		},
	},
	"jin": {
		"name": "晋",
		"ruler": "晋顷公",
		"epithet": "中原旧霸之邦",
		"persona": "老成持重 · 重盟守信",
		"intro": "霸业余威尚在，然六卿掣肘。国君谨慎，不欲轻举，尤畏内外失衡。",
		"grain": 54,
		"military": 46,
		"support": 42,
		"rival_name": "楚国",
		"rival_score": 51,
		"brain": {
			"weights": {"grain": 1.00, "military": 1.05, "support": 1.05, "rival": 1.25},
			"ideal_ambition": 2.5,
			"turtle_respect": 0.42,
			"shibu_respect": 0.34,
			"ambition_penalty": 0.65,
		},
	},
	"qi": {
		"name": "齐",
		"ruler": "齐景公",
		"epithet": "海岱富庶之邦",
		"persona": "富而重礼 · 爱民恶战",
		"intro": "鱼盐之利甲于诸侯，国人安乐。国君好文饰，重民心而轻兵革。",
		"grain": 52,
		"military": 34,
		"support": 54,
		"rival_name": "晋国",
		"rival_score": 51,
		"brain": {
			"weights": {"grain": 0.95, "military": 0.72, "support": 1.28, "rival": 0.90},
			"ideal_ambition": 2.0,
			"turtle_respect": 0.48,
			"shibu_respect": 0.40,
			"ambition_penalty": 0.80,
		},
	},
	"chu": {
		"name": "楚",
		"ruler": "楚平王",
		"epithet": "江汉雄阔之邦",
		"persona": "好大喜功 · 尚武而疏民",
		"intro": "地广人众，甲兵犀利。国君志在中原，然赋役烦重，民多怨声。",
		"grain": 50,
		"military": 44,
		"support": 38,
		"rival_name": "晋国",
		"rival_score": 52,
		"brain": {
			"weights": {"grain": 0.90, "military": 1.25, "support": 0.76, "rival": 1.15},
			"ideal_ambition": 3.6,
			"turtle_respect": 0.33,
			"shibu_respect": 0.22,
			"ambition_penalty": 0.45,
		},
	},
}

## 每个方向恰好 5 个合法候选；高力度条目有最低国力门槛，门槛不足时会被规则层剔除。
## ambition 1..5 与龟卜五档一一对应，供国君理解天意、供复盘比较偏离。
const OPTIONS := {
	"military": [
		{
			"id": "M1", "name": "整肃营伍", "ambition": 1,
			"desc": "不兴大役，只修军法、明部伍。",
			"effects": {"grain": -1, "military": 3, "support": 1, "rival_growth": 0},
		},
		{
			"id": "M2", "name": "缮甲练兵", "ambition": 2,
			"desc": "选卒练甲，兵在精而不在多。",
			"effects": {"grain": -2, "military": 5, "support": 0, "rival_growth": 0},
		},
		{
			"id": "M3", "name": "扩卒备战", "ambition": 3,
			"desc": "增募卒徒，以备诸侯之变。",
			"effects": {"grain": -4, "military": 8, "support": -2, "rival_growth": 0},
		},
		{
			"id": "M4", "name": "大兴甲兵", "ambition": 4,
			"desc": "倾府库以扩三军，耀武于境上。",
			"effects": {"grain": -6, "military": 11, "support": -3, "rival_growth": -1},
			"min_grain": 24,
		},
		{
			"id": "M5", "name": "倾国争霸", "ambition": 5,
			"desc": "举国征发，陈兵中原，以求一日之霸。",
			"effects": {"grain": -9, "military": 14, "support": -6, "rival_growth": -2},
			"min_grain": 30, "min_support": 24,
		},
	],
	"diplomacy": [
		{
			"id": "D1", "name": "谨守旧盟", "ambition": 1,
			"desc": "不轻启衅，守盟约以安民。",
			"effects": {"grain": 0, "military": 0, "support": 1, "rival_growth": 0},
		},
		{
			"id": "D2", "name": "遣使修好", "ambition": 2,
			"desc": "结好邻邦，以纾外部之压。",
			"effects": {"grain": -1, "military": 0, "support": 2, "rival_growth": -1},
		},
		{
			"id": "D3", "name": "会盟诸侯", "ambition": 3,
			"desc": "申明旧约，会诸侯于境上。",
			"effects": {"grain": -2, "military": 0, "support": 3, "rival_growth": -2},
		},
		{
			"id": "D4", "name": "合纵抑霸", "ambition": 4,
			"desc": "连结与国，共抑强邻之势。",
			"effects": {"grain": -3, "military": 0, "support": 4, "rival_growth": -3},
			"min_grain": 22,
		},
		{
			"id": "D5", "name": "尊王攘夷", "ambition": 5,
			"desc": "奉周室之名，号令诸侯，以争伯业。",
			"effects": {"grain": -4, "military": 0, "support": 5, "rival_growth": -4},
			"min_grain": 28, "min_support": 28,
		},
	],
	"economy": [
		{
			"id": "E1", "name": "轻徭薄赋", "ambition": 1,
			"desc": "省力役、薄赋敛，使民得休养生息。",
			"effects": {"grain": 4, "military": 0, "support": 3, "rival_growth": 0},
		},
		{
			"id": "E2", "name": "劝课农桑", "ambition": 2,
			"desc": "劝民耕织，修渠堰，务本而积粟。",
			"effects": {"grain": 7, "military": 0, "support": 1, "rival_growth": 0},
		},
		{
			"id": "E3", "name": "垦荒兴利", "ambition": 3,
			"desc": "发卒垦荒，兴修沟洫，以广田亩。",
			"effects": {"grain": 10, "military": 0, "support": -1, "rival_growth": 0},
		},
		{
			"id": "E4", "name": "盐铁官营", "ambition": 4,
			"desc": "尽收山海之利，官营盐铁以充府库。",
			"effects": {"grain": 13, "military": 0, "support": -3, "rival_growth": 0},
			"min_support": 24,
		},
		{
			"id": "E5", "name": "横征急敛", "ambition": 5,
			"desc": "急征厚敛，竭泽而渔，以实仓廪。",
			"effects": {"grain": 16, "military": 0, "support": -6, "rival_growth": 0},
			"min_support": 20,
		},
	],
	"education": [
		{
			"id": "A1", "name": "修明礼教", "ambition": 1,
			"desc": "教民孝悌，循旧礼以正风俗。",
			"effects": {"grain": 0, "military": 0, "support": 3, "rival_growth": 0},
		},
		{
			"id": "A2", "name": "广设乡校", "ambition": 2,
			"desc": "设乡校，听国人议政，导之以教化。",
			"effects": {"grain": -1, "military": 0, "support": 5, "rival_growth": 0},
		},
		{
			"id": "A3", "name": "举贤任能", "ambition": 3,
			"desc": "乡举里选，拔贤才于草野。",
			"effects": {"grain": -2, "military": 1, "support": 6, "rival_growth": 0},
		},
		{
			"id": "A4", "name": "广兴庠序", "ambition": 4,
			"desc": "立庠序、修礼乐，使教化行于国中。",
			"effects": {"grain": -3, "military": 0, "support": 8, "rival_growth": 0},
			"min_grain": 22,
		},
		{
			"id": "A5", "name": "变法立学", "ambition": 5,
			"desc": "改制立学，选贤任能，以求富国强兵。",
			"effects": {"grain": -5, "military": 2, "support": 10, "rival_growth": 0},
			"min_grain": 28, "min_support": 22,
		},
	],
}

## 筮卜只保留“变法”一题。九档暂并三档：元吉 / 无咎 / 凶。
## 同一数组同时作为玩家给的“建议”和国君可选的“改革力度”，下标一一对应。
const REFORM_ADVICE := [
	{
		"grade": "元吉",
		"name": "力行新法",
		"meaning": "宜断然行之",
		"note": "上吉 · 建议大刀阔斧",
	},
	{
		"grade": "无咎",
		"name": "缓图徐进",
		"meaning": "宜渐次为之",
		"note": "中平 · 建议稳步推进",
	},
	{
		"grade": "凶",
		"name": "暂守旧章",
		"meaning": "宜静以待时",
		"note": "下凶 · 建议暂缓变法",
	},
]

const REFORM_OPTIONS := [
	{
		"id": "R1", "name": "力行新法", "ambition": 3, "reform_delta": 2,
		"desc": "雷厉风行，废旧立新。眼下耗费最重，然新法每级岁增粮二。",
		"effects": {"grain": -2, "military": 0, "support": -6, "rival_growth": 0},
	},
	{
		"id": "R2", "name": "缓图徐进", "ambition": 2, "reform_delta": 1,
		"desc": "择可行者渐次推行，不扰农时。",
		"effects": {"grain": -1, "military": 0, "support": -1, "rival_growth": 0},
	},
	{
		"id": "R3", "name": "暂守旧章", "ambition": 1, "reform_delta": 0,
		"desc": "暂缓新政，与民休息；变法进程不进。",
		"effects": {"grain": 0, "military": 0, "support": 2, "rival_growth": 0},
	},
]

const EFFECT_ORDER: Array[String] = ["grain", "military", "support", "rival_growth"]
const EFFECT_LABELS := {
	"grain": "粮",
	"military": "兵",
	"support": "民心",
	"rival_growth": "彼势增速",
}
