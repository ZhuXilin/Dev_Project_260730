extends RefCounted
class_name Palette

## ============================================================
##  Palette — 机制配色唯一来源（v8.x）
## ============================================================
##  数据源：content/data/config/status_icons.json → palette 段
##    · palette.schools        六流派色（冰冻/灼烧/中毒/吸血/暴击/守护）
##                             → 攻击/受击特效染色、防具垫底方块、流派徽标
##    · palette.mechanics      机制/状态色（流血/爆发/眩晕/死亡枯萎/易伤/禁疗/减速/护甲/蓄力/隐藏）
##                             → 异常与状态图标、后续可复用的机制提示色
##    · palette.default_effect 无流派单位的特效色（保留原黄色）
##
##  规则：改色只改 JSON，不改代码；读不到配置时回落到 UIConst.BUILD_TAG_COLORS。
##  本类只做「读表 + 查色 + 判定主流派」，不持有任何节点状态。
## ============================================================

const CONFIG_PATH : String = "res://content/data/config/status_icons.json"

static var _loaded : bool = false
static var _schools : Dictionary = {}
static var _mechanics : Dictionary = {}
static var _default_effect : Color = Color(1.0, 0.88, 0.30)

## 无染色标记：调用方据此「保留特效原色（黄）」，不叠加任何 tint
static func no_tint() -> Color:
	return Color(0, 0, 0, 0)


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(CONFIG_PATH):
		push_warning("[Palette] 找不到配色配置：%s，回落到 UIConst 默认色" % CONFIG_PATH)
		return
	var f : FileAccess = FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var pal = (parsed as Dictionary).get("palette", {})
	if not (pal is Dictionary):
		return
	var sc = (pal as Dictionary).get("schools", {})
	if sc is Dictionary:
		for k in sc:
			_schools[str(k)] = _to_color(sc[k])
	var mc = (pal as Dictionary).get("mechanics", {})
	if mc is Dictionary:
		for k in mc:
			_mechanics[str(k)] = _to_color(mc[k])
	var de = str((pal as Dictionary).get("default_effect", ""))
	if de != "":
		_default_effect = _to_color(de)


static func _to_color(v) -> Color:
	var s : String = str(v)
	if s.is_valid_html_color():
		return Color.from_string(s, Color.WHITE)
	return Color.WHITE


## 编辑器改完配置后可调用（GameDataEditor 保存状态图标配置时）
static func reload() -> void:
	_loaded = false
	_schools.clear()
	_mechanics.clear()
	_default_effect = Color(1.0, 0.88, 0.30)
	_ensure_loaded()


## 流派色；未配置的流派回落到 UIConst 常量，最后回落到无标签灰
static func school_color(school: String) -> Color:
	_ensure_loaded()
	if _schools.has(school):
		return _schools[school]
	return UIConst.BUILD_TAG_COLORS.get(school, UIConst.NO_TAG_COLOR)


## 机制/状态色（流血/爆发/眩晕/死亡枯萎/易伤/禁疗/减速/护甲/蓄力/隐藏）
static func mechanic_color(key: String) -> Color:
	_ensure_loaded()
	if _mechanics.has(key):
		return _mechanics[key]
	return UIConst.NO_TAG_COLOR


## 该 key 是否在 palette 里（mechanics 优先，其次 schools）。
## 供 UnitStatusIcons 等「配置里没写色值就回落 palette」的场景判断用。
static func has_color(key: String) -> bool:
	_ensure_loaded()
	return _mechanics.has(key) or _schools.has(key)


## 按 key 取色（mechanics 优先，其次 schools）；都没有返回白色，由调用方决定兜底。
static func lookup(key: String) -> Color:
	_ensure_loaded()
	if _mechanics.has(key):
		return _mechanics[key]
	if _schools.has(key):
		return _schools[key]
	return Color.WHITE


## 无流派单位保留的特效色（默认黄）
static func default_effect_color() -> Color:
	_ensure_loaded()
	return _default_effect


## 单位「当前激活的主流派」：按流派件数取最多；件数相同按 SCHOOL_ORDER 优先级。
## 无任何流派（没穿防具 / 敌方无 build）返回 ""。
static func primary_school(unit_or_data) -> String:
	var data = unit_or_data
	if unit_or_data is Unit:
		data = (unit_or_data as Unit).unit_stats
	if data == null:
		return ""
	var mechs = data.get("mechanisms")
	if not (mechs is Dictionary):
		return ""
	var dict : Dictionary = mechs as Dictionary
	if dict.is_empty():
		return ""
	var order : Array = BuildManager.SCHOOL_ORDER
	var best : String = ""
	var best_count : int = -1
	for school in order:
		var key : String = str(school)
		if not dict.has(key):
			continue
		var entry = dict[key]
		var cnt : int = 1
		if entry is Dictionary:
			cnt = int((entry as Dictionary).get("count", (entry as Dictionary).get("level", 1)))
		if cnt > best_count:
			best_count = cnt
			best = key
	return best


## 攻击/受击特效的染色值：
##   有激活流派 → 该流派色（alpha=1，调用方据此染色）
##   无激活流派 → no_tint()（全透明，调用方保留原黄色）
static func effect_tint_for(unit_or_data) -> Color:
	var school := primary_school(unit_or_data)
	if school == "":
		return no_tint()
	return school_color(school)
