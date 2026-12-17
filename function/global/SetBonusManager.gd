extends Node

# ============================================================
#  SetBonusManager — 标签套装 + 三件套行为型词条
#  ★ v8.x 口径（单位级 Build）：
#   - 同标签套装 = 单位内 3 件生效（tier1 基础）
#   - 3 件中 ≥1 件 epic+ → 质变（tier2 强化）
#   - 所有套装效果都只作用于【单个单位】，不存在队伍级效果；
#     单位之间的配合靠机制（异常/反应/三件套）而非数值相互增益
#  所有套装效果统一从 get_unit_set_effects() 出口读取，tier 判定只做一次
# ============================================================

## 品质档位（用于质变门槛）
const QUALITY_ORDER : Dictionary = {
	"common": 0, "rare": 1, "epic": 2, "legendary": 3,
}
## 套装生效件数（单位内）——★ v7.68：3 件同流派激活
const SET_THRESHOLD : int = 3
## 触发质变所需的最低品质档（epic = 2）
const TIER2_QUALITY : int = 2
## ★ v8.x：流派主属性缩放——流派套装/三件套的「数值型」加成与词条同口径：
##   实际值 = 基础值 × 属性 ÷ 10（属性 10 = 基准 100%，与词条 scale_by_attr 一致）。
##   流派 → 主属性映射读 BuildManager.SCHOOLS[school].attr：
##     暴击/守护 → 力量；吸血/中毒 → 信仰；冰冻/灼烧 → 智力。
##   不缩放：格数/回合数/层数/半径（move_flat、poison_*_rounds、poison_duration_bonus 等）。
## ★ v8.x（第19条）：套装层全部改为百分比增益/减益，不再出现单位数值（移动/防御/攻击点数）。
##   不缩放：回合数/层数/半径（poison_debuff_rounds 等）。
const SCALED_SET_EFFECTS : Array = [
	"crit_damage", "damage_lifesteal", "damage_reduction",
	"burn_target_damage", "burn_damage", "poison_dot_bonus", "turn_regen",
]
## 三件套里需要按主属性缩放的数值字段（比例型）；层数/回合数/半径不缩放
const SCALED_SCHOOL_SET_KEYS : Array = [
	"lifesteal_bonus", "damage_bonus", "defense_ignore", "counter_ratio",
]

var _bonuses : Dictionary = {}
## ★ v7.68：三件套行为型词条（霜链/燎原/疫核/血契/处刑/壁垒）
var _school_sets : Dictionary = {}


func _ready():
	load_bonuses()


func load_bonuses():
	var path : String = Config.PATHS.SET_BONUS_DATA
	if not FileAccess.file_exists(path):
		push_error("套装数据不存在: " + path)
		return
	var f := FileAccess.open(path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not (data is Dictionary):
		return
	_bonuses.clear()
	_school_sets.clear()
	for key in data:
		if key == "school_sets":
			var ss : Dictionary = data[key]
			for sid in ss:
				_school_sets[sid] = ss[sid]
		elif key == "cross_bonuses":
			# ★ v8.x：队伍级交叉套装已移除；旧文件若残留该键直接忽略
			continue
		else:
			_bonuses[key] = data[key]
	print("[SetBonusManager] 加载 %d 个套装 + %d 个三件套" % [
		_bonuses.size(), _school_sets.size()])


## ★ v7.68：该单位激活的三件套行为词条列表（同流派 ≥3 件）
##   [{id, name, school, effect, ...}, ...]
func get_active_school_sets(unit) -> Array:
	var result : Array = []
	var tags : Dictionary = _collect_unit_tags(unit)
	for sid in _school_sets:
		var s : Dictionary = _school_sets[sid]
		var school : String = str(s.get("school", ""))
		var need : int = int(s.get("pieces", 3))
		if school == "" or not tags.has(school): continue
		if int(tags[school]["count"]) < need: continue
		result.append(s)
	return result


## 该单位是否激活指定三件套（供战斗层事件触发判定）
func has_school_set(unit, set_id: String) -> bool:
	if not _school_sets.has(set_id): return false
	var s : Dictionary = _school_sets[set_id]
	var school : String = str(s.get("school", ""))
	var tags : Dictionary = _collect_unit_tags(unit)
	return tags.has(school) and int(tags[school]["count"]) >= int(s.get("pieces", 3))


## 取三件套配置（供战斗层读取 value/radius/limit 等参数）
func get_school_set(set_id: String) -> Dictionary:
	return _school_sets.get(set_id, {})


## 取某流派对应的三件套配置（UI 展示/提示用，没有则空字典）
func get_school_set_by_school(school: String) -> Dictionary:
	for sid in _school_sets:
		var s : Dictionary = _school_sets[sid]
		if str(s.get("school", "")) == school:
			return s
	return {}


func get_bonus(tag: String) -> Dictionary:
	return _bonuses.get(tag, {})


## ★ v8.x：流派主属性名（读 BuildManager.SCHOOLS；未知流派返回 ""）
func get_school_attr(school: String) -> String:
	return str(BuildManager.SCHOOLS.get(school, {}).get("attr", ""))


## ★ v8.x：该单位在某流派上的属性缩放倍率（属性 10 = 1.0；未知流派/无单位 = 1.0）
func get_school_attr_scale(unit, school: String) -> float:
	var attr : String = get_school_attr(school)
	if attr == "" or unit == null:
		return 1.0
	var ud : UnitData = BuildManager._unit_data_of(unit)
	if ud == null:
		return 1.0
	return float(ud.get_effective_attr(attr)) / 10.0


## ★ v8.x（第20条）：三件套数值字段读取（比例型字段按该三件套流派的主属性缩放，并吃流派词条「平均倍率」）
func get_school_set_value(unit, set_id: String, key: String, default_value: float = 0.0) -> float:
	var cfg : Dictionary = get_school_set(set_id)
	var val : float = float(cfg.get(key, default_value))
	if key in SCALED_SCHOOL_SET_KEYS:
		var school : String = str(cfg.get("school", ""))
		val *= get_school_attr_scale(unit, school)
		val *= BuildManager.get_school_avg_multiplier(unit, school)
	return val


# ============================================================
#  单位内标签统计：件数 + 最高品质档
# ============================================================
func _collect_unit_tags(unit) -> Dictionary:
	var result : Dictionary = {}
	if unit == null:
		return result
	# ★ v7.68：槽位保持原样，流派件数取「同流派并入计数」mechs.count；
	#   物理 armor_slots 只用于取最高品质档，不再累加流派件数。
	# ★ v7.69 修复：调用方可能是 Unit(Area2D) 或 UnitData，mechanisms 只存在于 UnitData，
	#   先统一解析到 unit_stats，避免直接访问 Unit.mechanisms 报错。
	var ud : UnitData = null
	if unit is UnitData:
		ud = unit as UnitData
	else:
		var stats_v : Variant = unit.get("unit_stats")
		if stats_v is UnitData:
			ud = stats_v as UnitData
	var mechs : Dictionary = {}
	if ud != null and ud.get("mechanisms") is Dictionary:
		mechs = ud.get("mechanisms")
	var counted_schools : Dictionary = {}
	for school in mechs:
		var m : Variant = mechs[school]
		if not (m is Dictionary): continue
		# ★ v8.x（第19条）：件数统一取「该流派真实词条数」（合并保留词条后 = 件数）；
		#   旧档/无词条防具（真实词条数为 0）才回退到 mechanisms.count。
		var count : int = BuildManager.get_school_affix_count(ud, str(school))
		if count <= 0:
			count = int((m as Dictionary).get("count", 0))
		if count <= 0: continue
		# ★ v8.x：并入计数时同时记录过的最高品质档（max_quality）参与质变判定
		result[school] = {"count": count, "max_quality": int((m as Dictionary).get("max_quality", 0))}
		counted_schools[school] = true
	# Object.get() 只接受 1 个参数（Resource/Area2D 都不是 Dictionary），不能传默认值。
	var slots_v : Variant = unit.get("armor_slots")
	if not (slots_v is Array):
		return result
	for slot in (slots_v as Array):
		if slot == null: continue
		var data : ItemData = ItemManager.get_item_data(slot.item_id)
		if not data: continue
		# ★ v8.x：品质读实例自带（roll 写入），缺省回退模板 data.quality
		var inst_q : int = 0
		if slot is ItemInstance:
			inst_q = int(QUALITY_ORDER.get((slot as ItemInstance).get_quality(), 0))
		else:
			inst_q = int(QUALITY_ORDER.get(data.quality, 0))
		for tag in data.tags:
			if not result.has(tag):
				result[tag] = {"count": 0, "max_quality": 0}
			if not counted_schools.has(str(tag)):
				result[tag]["count"] = int(result[tag]["count"]) + 1
			var q : int = inst_q
			if q > int(result[tag]["max_quality"]):
				result[tag]["max_quality"] = q
	return result


## 返回某标签在该单位身上的 tier：0 未激活 / 1 基础 / 2 质变
func get_unit_set_tier(unit, tag: String) -> int:
	var tags : Dictionary = _collect_unit_tags(unit)
	if not tags.has(tag): return 0
	if int(tags[tag]["count"]) < SET_THRESHOLD: return 0
	return 2 if int(tags[tag]["max_quality"]) >= TIER2_QUALITY else 1


# ============================================================
#  单位内 2 件套装列表（兼容旧接口，新增 tier 字段）
# ============================================================
func get_active_sets_for_unit(unit) -> Array:
	var tags : Dictionary = _collect_unit_tags(unit)
	var active : Array = []
	for tag in tags:
		if int(tags[tag]["count"]) < SET_THRESHOLD: continue
		var b : Dictionary = get_bonus(tag)
		if b.is_empty(): continue
		var tier : int = 2 if int(tags[tag]["max_quality"]) >= TIER2_QUALITY else 1
		active.append({
			"tag": tag, "bonus": b, "count": int(tags[tag]["count"]), "tier": tier,
		})
	return active


## ★ 统一出口：返回该单位所有已按 tier 选好的效果
##   [{effect: String, value: float, tag: String, tier: int}, ...]
func get_unit_set_effects(unit) -> Array:
	var result : Array = []
	for entry in get_active_sets_for_unit(unit):
		var b : Dictionary = entry["bonus"]
		var tier : int = int(entry["tier"])
		var effects : Array = []
		if tier >= 2 and not b.get("tier2_effects", []).is_empty():
			effects = b.get("tier2_effects", [])
		elif not b.get("effects", []).is_empty():
			effects = b.get("effects", [])
		else:
			# 兜底：兼容旧版单 effect 结构
			effects = [{"effect": b.get("effect", ""), "value": b.get("value", 0)}]
		for e in effects:
			if not (e is Dictionary): continue
			var eff_name : String = str(e.get("effect", ""))
			var eff_val : float = float(e.get("value", 0.0))
			# ★ v8.x：流派数值型套装效果按主属性缩放（属性 10 = 基准）
			if eff_name in SCALED_SET_EFFECTS:
				eff_val *= get_school_attr_scale(unit, str(entry["tag"]))
			result.append({
				"effect": eff_name,
				"value": eff_val,
				"tag": entry["tag"],
				"tier": tier,
			})
	return result


## 取某单位某类套装效果值之和（消费点统一读这里，免得各写一遍 tier 判定）
func get_unit_set_effect_value(unit, effect : String) -> float:
	var total : float = 0.0
	for e in get_unit_set_effects(unit):
		if str(e.get("effect", "")) == effect:
			total += float(e.get("value", 0.0))
	return total


# ============================================================
#  队伍防具标签统计（仅用于商店刷货 / 地图节点 / 任务条件权重，不是 Build 效果）
# ============================================================
## ★ v6.75：队伍流派标签统一来源——单位不再带 tags，流派改由防具决定。
##   商店刷货 / 地图节点 / 任务目标 / 对话条件都走这里，保证 build 方向由装备驱动。
## ★ v8.x：这里按实际防具实例统计（队伍维度权重用），不参与任何套装/词条结算。
func get_team_armor_tag_counts() -> Dictionary:
	var counts : Dictionary = {}
	for u in GameState.party:
		if u.is_dead: continue
		for slot in u.armor_slots:
			if slot == null: continue
			var data : ItemData = ItemManager.get_item_data(slot.item_id)
			if not data: continue
			for tag in data.tags:
				counts[tag] = counts.get(tag, 0) + 1
	return counts
