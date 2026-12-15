class_name DataValidator
extends RefCounted

const UNIT_DATA_PATH : String = "res://content/data/unit_data.json"
const ITEM_DATA_PATH : String = "res://content/data/item_data.json"
const TALENT_DATA_PATH : String = "res://content/data/talents.json"
const RELIC_DATA_PATH : String = "res://content/data/relic_data.json"
const AFFIX_DATA_PATH : String = "res://content/data/affixes.json"
const SET_BONUS_PATH : String = "res://content/data/set_bonuses.json"
const MECHANIC_REACTION_PATH : String = "res://content/data/mechanic_reactions.json"
const AURA_DATA_PATH : String = "res://content/data/auras.json"
const RECIPE_PATH : String = "res://content/data/recipes.json"
const STORY_PATH : String = "res://content/data/stories.json"
const EVENT_PATH : String = "res://content/data/events.json"
const DIALOGUE_PATH : String = "res://content/data/dialogues.json"
const UNIT_UNLOCK_PATH : String = "res://content/data/unit_unlock.json"
const NARRATIVE_PATH : String = "res://content/data/narrative.json"

const VALID_UNIT_TAGS : Array = ["物理", "法术", "暴击", "吸血", "冰冻", "灼烧", "中毒", "守护"]
const VALID_SET_TAGS : Array = ["暴击", "吸血", "冰冻", "灼烧", "中毒", "守护"]
## ★ v7.68：防具部位化模板
const VALID_ARMOR_PARTS : Array = ["head", "chest", "gloves", "boots", "accessory"]
const VALID_ARMOR_ATTR_KEYS : Array = [
	"max_hp", "vitality", "strength", "dexterity", "intelligence", "faith",
	"physical_defense", "magic_defense"
]
## ★ v7.68：三件套行为型效果白名单
const VALID_SCHOOL_SET_EFFECTS : Array = [
	"spread_slow_to_adjacent", "spread_burn_to_adjacent", "poison_burst_on_death",
	"lifesteal_bonus", "crit_damage_bonus_and_pierce", "slow_and_counter"
]
# v5.1 套装 tier1/tier2 效果白名单
const VALID_SET_EFFECTS : Array = [
	"attack_percent", "defense_flat", "move_flat",
	"crit_damage", "turn_regen", "damage_lifesteal",
	# ★ v8.x：单位级 Build 效果（队伍级 soul_fire_max / kill_soul_fire 已移除）
	"burn_target_damage", "burn_damage", "poison_target_damage",
	"poison_debuff_rounds", "poison_slow_rounds", "poison_duration_bonus", "poison_dot_bonus",
	"move_and_defense",
	# ★ v7.52：指定组合套装 / 机制反应 handler
	"apply_attr_share", "soul_zero_recover",
	"steam_burst", "poison_proliferation", "frost_seal", "blood_shield",
	"crit_shatter"
]

const VALID_CORE_TRAITS : Array = ["charge", "dragon_might", "bulwark"]
const VALID_CAP_ATTRS : Array = ["vitality", "strength", "dexterity", "intelligence", "faith"]
const VALID_AFFIX_TYPES : Array = [
	# ★ v8.x：词条不再提供基础数值（attack_flat / hp_flat / defense_flat / flame_damage 已移除）：
	#   锋锐→attack_percent、余温→kill_heal_percent、铁壁→damage_reduction、焚身→burn_target_damage、
	#   蚀骨→poison_target_damage。
	"attack_percent", "damage_reduction", "kill_heal_percent", "crit_chance", "crit_damage",
	"lifesteal", "counter", "soul_fire_gain", "heal_boost",
	"burn_target_damage", "poison_target_damage", "move_flat", "turn_regen", "start_shield",
	# ★ v8.x：旧 physical_penetration / magic_penetration 已改为真实伤害（物理/魔法）
	"physical_true_damage", "magic_true_damage", "anti_crit",
	# ★ v6.68：异常类词条——真正生效字段是 abnormal 子字典（AbnormalManager.get_profile），
	#   顶层 type 只用于 AffixManager 分组/去重，校验器白名单需同步收录。
	"abnormal_burn_apply", "abnormal_burn_consume",
	"abnormal_frost_apply", "abnormal_frost_consume",
	"abnormal_poison_apply", "abnormal_poison_consume",
	# ★ v7.64：被赋予状态施加词条（防具 build 触发，改由 StatusBuildupManager 累积）
	"vulnerable_apply", "stun_apply", "no_heal_apply", "slow_apply",
	# ★ v7.68：部位化 build 新增词条
	"frost_target_damage", "burn_spread", "bleed_apply", "poison_damage"
]
const VALID_UNLOCK_TYPES : Array = ["unit", "relic", "aura", "route", "talent", "transform_branch"]
const VALID_ACTION_TYPES : Array = [
	"dialog", "give_item", "heal", "damage", "wait",
	"complete", "unlock_unit", "unlock_talent",
	"unlock_equipment", "unlock_relics",
	"gold", "soul", "unlock_avatar", "unlock_npc_avatar"
]
const VALID_QUALITIES : Array = ["common", "rare", "epic", "legendary"]
const MAX_CAP_LEVEL : int = 5

# ★ 步 5：新增机制白名单
const VALID_LEVEL_MECHANICS : Array = [
	"range_plus_1", "move_plus_1"
]

enum Level { ERROR, WARN }

var _results : Array = []

var _unit_db : Dictionary = {}
var _item_db : Dictionary = {}
var _talent_db : Dictionary = {}
var _relic_db : Dictionary = {}
var _affix_db : Dictionary = {}
var _set_bonus_db : Dictionary = {}
var _reaction_db : Dictionary = {}
var _aura_db : Dictionary = {}
var _recipe_db : Dictionary = {}
var _story_db : Dictionary = {}
var _event_db : Dictionary = {}
var _dialogue_db : Dictionary = {}
var _unit_unlock_db : Dictionary = {}


func validate_all() -> Array:
	_results.clear()
	_load_all()
	_validate_units()
	_validate_unit_unlock()
	_validate_items()
	_validate_talents()
	_validate_relics()
	_validate_affixes()
	_validate_set_bonuses()
	_validate_mechanic_reactions()
	_validate_auras()
	_validate_recipes()
	_validate_stories()
	_validate_events()
	return _results


func get_error_count() -> int:
	var n : int = 0
	for r in _results:
		if r["level"] == Level.ERROR: n += 1
	return n


func get_warn_count() -> int:
	var n : int = 0
	for r in _results:
		if r["level"] == Level.WARN: n += 1
	return n


func _load_all():
	_unit_db = _load_json(UNIT_DATA_PATH)
	_item_db = _load_json(ITEM_DATA_PATH)
	_talent_db = _load_json(TALENT_DATA_PATH)
	_relic_db = _load_json(RELIC_DATA_PATH)
	_affix_db = _load_json(AFFIX_DATA_PATH)
	_set_bonus_db = _load_json(SET_BONUS_PATH)
	_reaction_db = _load_json(MECHANIC_REACTION_PATH)
	_aura_db = _load_json(AURA_DATA_PATH)
	_recipe_db = _load_json(RECIPE_PATH)
	_event_db = _load_json(EVENT_PATH)
	_unit_unlock_db = _load_json(UNIT_UNLOCK_PATH)

	var narrative : Dictionary = _load_json(NARRATIVE_PATH)
	_story_db = narrative.get("npcs", {})
	_dialogue_db = narrative.get("standalone", {})


func _load_json(path : String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var text := f.get_as_text()
	f.close()
	var data = JSON.parse_string(text)
	if not (data is Dictionary): return {}
	return data


func _error(file : String, path : String, message : String):
	_results.append({"level": Level.ERROR, "file": file, "path": path, "message": message})


func _warn(file : String, path : String, message : String):
	_results.append({"level": Level.WARN, "file": file, "path": path, "message": message})


func _normalize_unit_key(unit_name : String) -> String:
	return UnitDataManager.normalize_unit_key(unit_name)


func _validate_units():
	var fname := "unit_data.json"
	for unit_key in _unit_db:
		var u : Dictionary = _unit_db[unit_key]
		if not (u is Dictionary): continue

		var armors : Array = u.get("default_armors", [])
		for i in range(armors.size()):
			var aid : String = str(armors[i])
			if not _item_db.has(aid):
				_error(fname, "%s.default_armors[%d]" % [unit_key, i], "防具不存在: %s" % aid)
			elif _item_db[aid].get("type", "") != "armor":
				_error(fname, "%s.default_armors[%d]" % [unit_key, i], "不是防具: %s" % aid)

		var talents : Array = u.get("default_talents", [])
		for i in range(talents.size()):
			var tid : String = str(talents[i])
			if not _talent_db.has(tid):
				_error(fname, "%s.default_talents[%d]" % [unit_key, i], "词条不存在: %s" % tid)

		# ★ v6.75：单位 tags 已移除，不再校验
		var ct : String = str(u.get("core_trait", ""))
		if ct != "" and ct not in VALID_CORE_TRAITS:
			_warn(fname, "%s.core_trait" % unit_key, "未知核心特性: %s" % ct)

		var cap : Variant = u.get("attr_cap_levels", [])
		if cap is Array:
			var cap_arr : Array = cap
			if cap_arr.size() > MAX_CAP_LEVEL:
				_error(fname, "%s.attr_cap_levels" % unit_key,
					"级数超过 %d（当前 %d）" % [MAX_CAP_LEVEL, cap_arr.size()])
			elif cap_arr.size() < MAX_CAP_LEVEL:
				_warn(fname, "%s.attr_cap_levels" % unit_key,
					"级数不足 %d（当前 %d），部分等级无加成" % [MAX_CAP_LEVEL, cap_arr.size()])

			for lv_idx in range(cap_arr.size()):
				var lv_dict : Variant = cap_arr[lv_idx]
				if not (lv_dict is Dictionary):
					_warn(fname, "%s.attr_cap_levels[%d]" % [unit_key, lv_idx],
						"该级不是 Dictionary（跳过）")
					continue
				var d : Dictionary = lv_dict
				if d.is_empty():
					continue
				for k in d:
					if k not in VALID_CAP_ATTRS:
						_warn(fname, "%s.attr_cap_levels[%d].%s" % [unit_key, lv_idx, k],
							"未知属性 key: %s" % k)
					var v : Variant = d[k]
					if not (v is int) and not (v is float):
						_warn(fname, "%s.attr_cap_levels[%d].%s" % [unit_key, lv_idx, k],
							"值不是数字：%s" % str(v))

		# ★ 步 5：level_mechanics 校验
		var mech : Variant = u.get("level_mechanics", [])
		if mech is Array:
			var mech_arr : Array = mech
			if mech_arr.size() > MAX_CAP_LEVEL:
				_error(fname, "%s.level_mechanics" % unit_key,
					"级数超过 %d（当前 %d）" % [MAX_CAP_LEVEL, mech_arr.size()])
			for lv_idx in range(mech_arr.size()):
				var lv_dict2 : Variant = mech_arr[lv_idx]
				if not (lv_dict2 is Dictionary):
					_warn(fname, "%s.level_mechanics[%d]" % [unit_key, lv_idx],
						"该级不是 Dictionary（跳过）")
					continue
				for mk in (lv_dict2 as Dictionary):
					if mk not in VALID_LEVEL_MECHANICS:
						_warn(fname, "%s.level_mechanics[%d].%s" % [unit_key, lv_idx, mk],
							"未知机制 key: %s" % mk)
					var mv : Variant = (lv_dict2 as Dictionary)[mk]
					if not (mv is bool):
						_warn(fname, "%s.level_mechanics[%d].%s" % [unit_key, lv_idx, mk],
							"机制值应为 bool（当前：%s）" % str(mv))

		var branches : Array = u.get("advanced_branches", [])
		var seen_bid : Dictionary = {}
		for i in range(branches.size()):
			var b : Variant = branches[i]
			if not (b is Dictionary): continue
			var bid : String = str((b as Dictionary).get("id", ""))
			if bid == "":
				_error(fname, "%s.advanced_branches[%d].id" % [unit_key, i], "分支 id 为空")
			elif seen_bid.has(bid):
				_error(fname, "%s.advanced_branches[%d].id" % [unit_key, i], "分支 id 重复: %s" % bid)
			else:
				seen_bid[bid] = true
				var expected_prefix : String = unit_key + "_"
				if not bid.begins_with(expected_prefix):
					_warn(fname, "%s.advanced_branches[%d].id" % [unit_key, i],
						"命名不规范，建议以 '%s' 开头（当前 '%s'）" % [expected_prefix, bid])

			var bname : String = str((b as Dictionary).get("name", ""))
			if bname == "":
				_warn(fname, "%s.advanced_branches[%d].name" % [unit_key, i], "分支 name 为空")

			var gt : String = str((b as Dictionary).get("granted_talent", ""))
			if gt != "" and not _talent_db.has(gt):
				_error(fname, "%s.advanced_branches[%d].granted_talent" % [unit_key, i],
					"特技不存在: %s" % gt)

			var stat_bonus : Variant = (b as Dictionary).get("stat_bonus", {})
			if stat_bonus is Dictionary:
				for k in (stat_bonus as Dictionary):
					if k not in VALID_CAP_ATTRS and k != "max_hp" and k != "move_range":
						_warn(fname, "%s.advanced_branches[%d].stat_bonus.%s" % [unit_key, i, k],
							"未知属性 key: %s" % k)

			var sp : String = str((b as Dictionary).get("sprite_frames_path", ""))
			if sp != "" and not ResourceLoader.exists(sp):
				_warn(fname, "%s.advanced_branches[%d].sprite_frames_path" % [unit_key, i],
					"资源文件不存在: %s" % sp)

			# ★ v6.75：转职分支 tags 已移除，不再校验

		_validate_boss_phases(fname, unit_key, u)


func _validate_unit_unlock():
	var fname := "unit_unlock.json"
	if _unit_unlock_db.is_empty():
		_error(fname, "root", "文件无法解析或为空")
		return

	var lists_to_check := {
		"default_unlocked": "默认解锁",
		"initial_candidates": "初始候选",
		"map_unlock_units": "地图解锁池"
	}

	var valid_map_units : Dictionary = {}

	for key in lists_to_check:
		var arr : Variant = _unit_unlock_db.get(key, [])
		if not (arr is Array): continue
		for i in range(arr.size()):
			var raw_id : String = str(arr[i])
			var ukey : String = _normalize_unit_key(raw_id)
			if not _unit_db.has(ukey):
				_error(fname, "%s[%d]" % [key, i], "单位不存在: %s" % raw_id)

			if key == "map_unlock_units" and _unit_db.has(ukey):
				if valid_map_units.has(ukey):
					_error(fname, "%s[%d]" % [key, i], "地图解锁池出现重复单位: %s" % ukey)
				valid_map_units[ukey] = true

	var costs : Variant = _unit_unlock_db.get("unlock_costs", {})
	if costs is Dictionary:
		for raw_key in costs:
			var ukey2 : String = _normalize_unit_key(raw_key)
			if not _unit_db.has(ukey2):
				_error(fname, "unlock_costs.%s" % raw_key, "单位不存在")
			var c : int = int(costs[raw_key])
			if c <= 0:
				_warn(fname, "unlock_costs.%s" % raw_key, "解锁价格 <= 0")

	var mapping : Variant = _unit_unlock_db.get("map_unlock_mapping", {})
	var assigned_targets : Dictionary = {}

	if mapping is Dictionary:
		for src_raw in mapping:
			var src_key : String = _normalize_unit_key(src_raw)
			if not valid_map_units.has(src_key):
				_error(fname, "map_unlock_mapping.%s" % src_raw, "源单位不在 map_unlock_units 列表中")

			var targets : Variant = mapping[src_raw]
			if targets is Array:
				for i in range(targets.size()):
					var tgt_raw : String = str(targets[i])
					var tgt_key : String = _normalize_unit_key(tgt_raw)

					if not _unit_db.has(tgt_key):
						_error(fname, "map_unlock_mapping.%s[%d]" % [src_raw, i], "目标单位不存在: %s" % tgt_raw)
						continue

					if assigned_targets.has(tgt_key):
						var old_src : String = assigned_targets[tgt_key]
						_warn(fname, "map_unlock_mapping.%s[%d]" % [src_raw, i],
							"单位 %s 已经被 %s 分配，可能引发覆盖" % [tgt_key, old_src])
					else:
						assigned_targets[tgt_key] = src_key


func _validate_items():
	var fname := "item_data.json"
	for item_id in _item_db:
		var d : Variant = _item_db[item_id]
		if not (d is Dictionary): continue
		var dd : Dictionary = d

		var q : String = str(dd.get("quality", ""))
		if q != "" and q not in VALID_QUALITIES:
			_warn(fname, "%s.quality" % item_id, "未知品质: %s" % q)

		var t : String = str(dd.get("type", ""))
		# ★ v5.1：武器概念已移除，合法物品类型只剩 armor / relic
		if t != "" and t not in ["armor", "relic"]:
			_warn(fname, "%s.type" % item_id, "未知类型: %s" % t)

		# ★ v6.76：防具基础防御统一整数点；旧百分比字段已删除，写回视为错误
		if t == "armor":
			if not dd.has("physical_defense") or not dd.has("magic_defense"):
				_warn(fname, "%s.defense" % item_id, "防具缺少 physical_defense/magic_defense 整数字段")
			for legacy in ["defense", "physical_reduction", "magic_reduction"]:
				if dd.has(legacy):
					_error(fname, "%s.%s" % [item_id, legacy], "旧防御字段已废弃，请改用 physical_defense/magic_defense（整数点）")
			# ★ v7.90：6 流派 × 5 部位模板，部位与 attrs（任意数量属性）必须合法
			var part : String = str(dd.get("equipment_part", ""))
			if part == "":
				_warn(fname, "%s.equipment_part" % item_id, "防具缺少 equipment_part")
			elif part not in VALID_ARMOR_PARTS:
				_warn(fname, "%s.equipment_part" % item_id, "未知装备部位: %s" % part)
			var attr_v : Variant = dd.get("attrs", {})
			if not (attr_v is Dictionary):
				_warn(fname, "%s.attrs" % item_id, "防具属性必须是 Dictionary")
			else:
				var has_plus : bool = false
				var has_minus : bool = false
				for ak in (attr_v as Dictionary):
					if str(ak) not in VALID_ARMOR_ATTR_KEYS:
						_warn(fname, "%s.attrs.%s" % [item_id, ak], "未知防具属性 key: %s" % str(ak))
					var av : Variant = (attr_v as Dictionary)[ak]
					if not (av is int) and not (av is float):
						_warn(fname, "%s.attrs.%s" % [item_id, ak], "防具属性值必须是数字")
					elif int(av) > 0:
						has_plus = true
					elif int(av) < 0:
						has_minus = true
				# ★ v8.x 防具数值口径：有增益必有减益（同一件防具不能全是正面属性）
				if not has_minus:
					_warn(fname, "%s.attrs" % item_id, "防具 attrs 没有任何减益项（设计口径：增益一个方向的同时减益另一个方向）")

		var tags : Array = dd.get("tags", [])
		for i in range(tags.size()):
			var tag : String = str(tags[i])
			if tag not in VALID_UNIT_TAGS:
				_warn(fname, "%s.tags[%d]" % [item_id, i], "未知标签: %s" % tag)


func _validate_talents():
	var fname := "talents.json"
	for tid in _talent_db:
		var t : Variant = _talent_db[tid]
		if not (t is Dictionary): continue
		var td : Dictionary = t

		var cu : Array = td.get("compatible_units", [])
		for i in range(cu.size()):
			var ukey : String = _normalize_unit_key(str(cu[i]))
			if not _unit_db.has(ukey):
				_error(fname, "%s.compatible_units[%d]" % [tid, i], "单位不存在: %s" % str(cu[i]))

		var ut : String = str(td.get("unlock_type", "default"))
		if ut not in ["default", "soul", "story"]:
			_warn(fname, "%s.unlock_type" % tid, "未知解锁类型: %s" % ut)

		if bool(td.get("is_active_skill", false)):
			# ★ v7.34：允许无冷却主动技能（如砥石），0 表示每回合可用，不再是警告
			if int(td.get("skill_cooldown", 0)) < 0:
				_warn(fname, "%s.skill_cooldown" % tid, "主动技能冷却为负")

		if ut == "soul" and int(td.get("soul_cost", 0)) <= 0:
			_warn(fname, "%s.soul_cost" % tid, "soul 类型词条 soul_cost ≤ 0")


const VALID_RELIC_EFFECTS : Array = [
	"first_attack_crit", "low_hp_damage_reduce", "kill_grants_extra_move",
	"first_spell_free", "turn_first_hit_regen", "strength_scale_damage",
	"counter_damage_bonus", "heal_bonus", "auto_revive_once",
	# ★ v6.70 钩子型遗物（方案A）
	"cycle_kill_burn", "counter_frost",
	# ★ v6.59/v6.62k：老虎机经济遗物 + 出售返还遗物，运行时均已消费
	"roll_cost_discount", "roll_spin_slower", "roll_spin_floor",
	"roll_high_quality_boost", "roll_school_boost", "roll_school_target",
	"roll_gold_rebate", "roll_no_price_growth", "relic_sell_rate_bonus",
	# ★ v8.x：光环并入遗物池（aura_* 条目的 effects，TurnController/CombatManager 消费）
	"attack_percent", "damage_reduction", "physical_reduction", "magic_reduction",
	"kill_heal_percent"
]

func _validate_relics():
	var fname := "relic_data.json"
	for rid in _relic_db:
		var r : Variant = _relic_db[rid]
		if not (r is Dictionary): continue
		var rd : Dictionary = r
		var effects : Dictionary = rd.get("effects", {})
		for key in effects:
			if key not in VALID_RELIC_EFFECTS:
				_warn(fname, "%s.effects.%s" % [rid, key], "未知效果 key: %s" % key)
		# ★ v8.x：精炼后效果（数据驱动覆盖 effects），同样校验 key 白名单并要求配 refined_description
		var refined_e : Variant = rd.get("refined_effects", null)
		if refined_e is Dictionary:
			for key in (refined_e as Dictionary):
				if key not in VALID_RELIC_EFFECTS:
					_warn(fname, "%s.refined_effects.%s" % [rid, key], "未知效果 key: %s" % key)
			if str(rd.get("refined_description", "")) == "":
				_warn(fname, "%s.refined_description" % rid, "存在 refined_effects 但缺少 refined_description")


func _validate_affixes():
	var fname := "affixes.json"
	for aid in _affix_db:
		var a : Variant = _affix_db[aid]
		if not (a is Dictionary): continue
		var ad : Dictionary = a

		var t : String = str(ad.get("type", ""))
		if t != "" and t not in VALID_AFFIX_TYPES:
			_warn(fname, "%s.type" % aid, "未知词条类型: %s" % t)

		var q : String = str(ad.get("min_quality", ""))
		if q != "" and q not in VALID_QUALITIES:
			_warn(fname, "%s.min_quality" % aid, "未知品质: %s" % q)

		var tags : Array = ad.get("tags", [])
		for i in range(tags.size()):
			var tag : String = str(tags[i])
			if tag not in VALID_SET_TAGS:
				_warn(fname, "%s.tags[%d]" % [aid, i], "未知标签: %s" % tag)

		var vmin : int = int(ad.get("value_min", 0))
		var vmax : int = int(ad.get("value_max", 0))
		if vmin > vmax:
			_error(fname, "%s" % aid, "value_min (%d) > value_max (%d)" % [vmin, vmax])


func _validate_set_bonuses():
	var fname := "set_bonuses.json"
	for tag in _set_bonus_db:
		if tag == "cross_bonuses":
			var cb : Variant = _set_bonus_db[tag]
			if cb is Dictionary:
				for cid in (cb as Dictionary):
					var c : Variant = (cb as Dictionary)[cid]
					if not (c is Dictionary): continue
					var tags : Array = (c as Dictionary).get("tags", [])
					for i in range(tags.size()):
						var t2 : String = str(tags[i])
						if t2 not in VALID_SET_TAGS:
							_warn(fname, "cross_bonuses.%s.tags[%d]" % [cid, i], "未知标签: %s" % t2)
					_validate_set_effect_list(fname, "cross_bonuses.%s" % cid, [c.get("effect", "")])
		elif tag == "school_sets":
			# ★ v7.68：三件套是独立分组，不是套装标签，不能按 tag 校验；交给专门函数处理。
			continue
		else:
			if tag not in VALID_SET_TAGS:
				_warn(fname, tag, "未知标签: %s" % tag)
			var sb : Dictionary = _set_bonus_db[tag]
			# v5.1：tier1（effects）与 tier2（tier2_effects）效果枚举校验
			_validate_set_effect_list(fname, "%s.effects" % tag, _collect_effect_ids(sb.get("effects", [])))
			_validate_set_effect_list(fname, "%s.tier2_effects" % tag, _collect_effect_ids(sb.get("tier2_effects", [])))
	_validate_school_sets()


## ★ v7.68：三件套行为型配置校验
func _validate_school_sets() -> void:
	var fname := "set_bonuses.json"
	var school_sets_v : Variant = _set_bonus_db.get("school_sets", {})
	if not (school_sets_v is Dictionary):
		_error(fname, "school_sets", "school_sets 必须是 Dictionary")
		return
	var school_sets : Dictionary = school_sets_v
	for sid in school_sets:
		var raw : Variant = school_sets[sid]
		if not (raw is Dictionary):
			_warn(fname, "school_sets.%s" % sid, "三件套配置必须是 Dictionary")
			continue
		var sd : Dictionary = raw
		if str(sd.get("name", "")) == "":
			_warn(fname, "school_sets.%s.name" % sid, "三件套缺少名称")
		var school : String = str(sd.get("school", ""))
		if school == "" or school not in VALID_SET_TAGS:
			_warn(fname, "school_sets.%s.school" % sid, "未知/空流派: %s" % school)
		if int(sd.get("pieces", 0)) != 3:
			_warn(fname, "school_sets.%s.pieces" % sid, "v7.68 三件套 pieces 必须为 3")
		if str(sd.get("trigger", "")) == "":
			_warn(fname, "school_sets.%s.trigger" % sid, "缺少触发事件")
		var effect : String = str(sd.get("effect", ""))
		if effect == "":
			_warn(fname, "school_sets.%s.effect" % sid, "缺少行为效果")
		elif effect not in VALID_SCHOOL_SET_EFFECTS:
			_warn(fname, "school_sets.%s.effect" % sid, "未知三件套效果: %s" % effect)
		for k in ["value", "radius", "lifesteal_bonus",
				"damage_bonus", "defense_ignore", "slow_rounds", "counter_ratio", "no_heal_rounds"]:
			if not sd.has(k): continue
			var v : Variant = sd[k]
			if not (v is int) and not (v is float):
				_warn(fname, "school_sets.%s.%s" % [sid, k], "该字段必须是数字")


## ★ v7.52：机制反应表——trigger / handler 必填，handler 在白名单内
func _validate_mechanic_reactions() -> void:
	var fname := "mechanic_reactions.json"
	# ★ v8.x：requires_affix 必须对应真实存在的词条 type（旧写 burn_apply/poison_apply 恒为 0）
	var affix_types : Dictionary = {}
	for aid in _affix_db:
		var a : Variant = _affix_db[aid]
		if a is Dictionary:
			affix_types[str((a as Dictionary).get("type", ""))] = true
	for rid in _reaction_db:
		var r : Variant = _reaction_db[rid]
		if not (r is Dictionary): continue
		if str((r as Dictionary).get("trigger", "")) == "":
			_warn(fname, "%s.trigger" % rid, "缺少触发事件")
		var req_affix : String = str((r as Dictionary).get("requires_affix", ""))
		if req_affix != "" and not affix_types.has(req_affix):
			_error(fname, "%s.requires_affix" % rid, "requires_affix 不是任何词条的 type: %s" % req_affix)
		_validate_set_effect_list(fname, "%s.handler" % rid,
			[str((r as Dictionary).get("handler", ""))])


## v5.1：从效果字典数组里抽出 effect 字符串列表
func _collect_effect_ids(arr: Array) -> Array:
	var out : Array = []
	for e in arr:
		if e is Dictionary:
			out.append(str((e as Dictionary).get("effect", "")))
	return out


## v5.1：校验一组套装效果 id 是否都在白名单内
func _validate_set_effect_list(fname: String, path: String, ids: Array) -> void:
	for i in range(ids.size()):
		var eid : String = str(ids[i])
		if eid == "":
			continue
		if eid not in VALID_SET_EFFECTS:
			_warn(fname, "%s[%d]" % [path, i], "未知套装效果: %s" % eid)


func _validate_auras():
	var fname := "auras.json"
	for aid in _aura_db:
		var a : Variant = _aura_db[aid]
		if not (a is Dictionary): continue
		var ad : Dictionary = a
		var tag : String = str(ad.get("tag", ""))
		if tag != "" and tag not in VALID_SET_TAGS:
			_warn(fname, "%s.tag" % aid, "未知标签: %s" % tag)
		var bc : int = int(ad.get("buy_cost", 0))
		if bc <= 0:
			_warn(fname, "%s.buy_cost" % aid, "缺少有效的购买价格 buy_cost（应为 4-8）")
		elif bc < 4 or bc > 8:
			_warn(fname, "%s.buy_cost" % aid, "购买价格 %d 超出建议范围（4-8）" % bc)


func _validate_recipes():
	var fname := "recipes.json"
	for product_id in _recipe_db:
		if not _item_db.has(product_id):
			_error(fname, product_id, "产物不存在: %s" % product_id)
			continue
		var pd : Variant = _item_db[product_id]
		if pd is Dictionary and (pd as Dictionary).get("type", "") != "armor":
			_warn(fname, product_id, "产物不是防具")

		var r : Variant = _recipe_db[product_id]
		if not (r is Dictionary): continue
		var inputs : Array = (r as Dictionary).get("inputs", [])
		if inputs.is_empty():
			_warn(fname, product_id, "配方没有输入")
		for i in range(inputs.size()):
			var iid : String = str(inputs[i])
			if not _item_db.has(iid):
				_error(fname, "%s.inputs[%d]" % [product_id, i], "输入不存在: %s" % iid)


func _validate_stories():
	var fname := "stories.json"
	for npc_id in _story_db:
		var npc : Variant = _story_db[npc_id]
		if not (npc is Dictionary): continue
		var nd : Dictionary = npc

		var dlg_ids : Dictionary = {}
		var dlg_defs : Array = []
		var dialogues : Array = nd.get("dialogues", [])
		for i in range(dialogues.size()):
			var d : Variant = dialogues[i]
			if not (d is Dictionary): continue
			var did : String = str((d as Dictionary).get("id", ""))
			if did == "":
				_error(fname, "%s.dialogues[%d].id" % [npc_id, i], "对话 id 为空")
				continue
			if dlg_ids.has(did):
				_error(fname, "%s.dialogues[%d].id" % [npc_id, i], "对话 id 重复: %s" % did)
				continue
			var pri : int = int((d as Dictionary).get("priority", 0))
			dlg_ids[did] = pri
			dlg_defs.append({"id": did, "priority": pri, "idx": i})

		for entry in dlg_defs:
			var my_pri : int = entry["priority"]
			var di : int = entry["idx"]
			var d2 : Dictionary = dialogues[di]
			var cond : Dictionary = d2.get("condition", {})
			var ad : String = str(cond.get("after_dialogue", ""))
			if ad == "":
				continue
			if not dlg_ids.has(ad):
				_error(fname, "%s.dialogues[%d].condition.after_dialogue" % [npc_id, di],
					"after_dialogue 指向不存在的对话: %s" % ad)
				continue
			var ref_pri : int = int(dlg_ids[ad])
			if my_pri <= ref_pri:
				_warn(fname, "%s.dialogues[%d].condition.after_dialogue" % [npc_id, di],
					"引用方 priority(%d) 未高于被引用方 %s 的 priority(%d)，可能导致解锁顺序异常"
						% [my_pri, ad, ref_pri])

		var unlocks : Array = nd.get("unlocks", [])
		for i in range(unlocks.size()):
			var u : Variant = unlocks[i]
			if not (u is Dictionary): continue
			var ud : Dictionary = u
			var utype : String = str(ud.get("type", ""))
			var uid : String = str(ud.get("id", ""))

			if uid == "":
				_error(fname, "%s.unlocks[%d].id" % [npc_id, i], "unlock id 为空")
				continue

			match utype:
				"unit":
					var nkey : String = _normalize_unit_key(uid)
					if not _unit_db.has(nkey):
						_error(fname, "%s.unlocks[%d]" % [npc_id, i], "单位不存在: %s" % uid)
				"relic":
					if not _relic_db.has(uid):
						_error(fname, "%s.unlocks[%d]" % [npc_id, i], "遗物不存在: %s" % uid)
				"aura":
					if not _aura_db.has(uid):
						_error(fname, "%s.unlocks[%d]" % [npc_id, i], "光环不存在: %s" % uid)
				"talent":
					if not _talent_db.has(uid):
						_error(fname, "%s.unlocks[%d]" % [npc_id, i], "词条不存在: %s" % uid)
				"route":
					if not DispatchManager.ROUTES.has(uid):
						_error(fname, "%s.unlocks[%d]" % [npc_id, i], "派遣路线不存在: %s" % uid)
				"transform_branch":
					if not _branch_exists(uid):
						_error(fname, "%s.unlocks[%d]" % [npc_id, i], "转职分支不存在: %s" % uid)
				_:
					_warn(fname, "%s.unlocks[%d].type" % [npc_id, i], "未知解锁类型: %s" % utype)

			var ucond : Dictionary = ud.get("conditions", {})
			var uad : String = str(ucond.get("after_dialogue", ""))
			if uad != "" and not dlg_ids.has(uad):
				_error(fname, "%s.unlocks[%d].conditions.after_dialogue" % [npc_id, i],
					"after_dialogue 指向不存在的对话: %s" % uad)


func _branch_exists(branch_id : String) -> bool:
	for ukey in _unit_db:
		var u : Variant = _unit_db[ukey]
		if not (u is Dictionary): continue
		var branches : Array = (u as Dictionary).get("advanced_branches", [])
		for b in branches:
			if b is Dictionary and str((b as Dictionary).get("id", "")) == branch_id:
				return true
	return false


func _has_dialogue_id(did : String) -> bool:
	if did == "":
		return false
	if _dialogue_db.has(did):
		return true
	for npc_id in _story_db:
		var npc : Dictionary = _story_db[npc_id]
		for d in npc.get("dialogues", []):
			if d is Dictionary and str((d as Dictionary).get("id", "")) == did:
				return true
	return false


func _validate_events():
	var fname := "events.json"
	for eid in _event_db:
		var e : Variant = _event_db[eid]
		if not (e is Dictionary): continue
		var ed : Dictionary = e
		var actions : Array = ed.get("actions", [])
		if actions.is_empty():
			_warn(fname, eid, "事件没有 actions")

		for i in range(actions.size()):
			var a : Variant = actions[i]
			if not (a is Dictionary): continue
			var ad : Dictionary = a
			var atype : String = str(ad.get("type", ""))

			if atype == "":
				_error(fname, "%s.actions[%d].type" % [eid, i], "action type 为空")
				continue

			if atype not in VALID_ACTION_TYPES:
				_warn(fname, "%s.actions[%d].type" % [eid, i], "未知 action 类型: %s" % atype)
				continue

			match atype:
				"dialog":
					var did : String = str(ad.get("dialog_id", ""))
					if did == "":
						_error(fname, "%s.actions[%d].dialog_id" % [eid, i], "dialog_id 为空")
					elif not _has_dialogue_id(did):
						_error(fname, "%s.actions[%d].dialog_id" % [eid, i], "对话不存在: %s" % did)
				"give_item":
					var iid : String = str(ad.get("item_id", ""))
					if iid == "":
						_error(fname, "%s.actions[%d].item_id" % [eid, i], "item_id 为空")
					elif not _item_db.has(iid) and not _relic_db.has(iid):
						_error(fname, "%s.actions[%d].item_id" % [eid, i], "物品不存在: %s" % iid)
				"unlock_unit":
					var us : Array = ad.get("units", [])
					if us.is_empty():
						_warn(fname, "%s.actions[%d].units" % [eid, i], "unlock_unit 没有 units")
					for j in range(us.size()):
						var raw_name : String = str(us[j])
						var ukey3 : String = _normalize_unit_key(raw_name)
						if not _unit_db.has(ukey3):
							_error(fname, "%s.actions[%d].units[%d]" % [eid, i, j],
								"单位不存在: %s" % raw_name)
				"unlock_talent":
					var tid2 : String = str(ad.get("talent_id", ""))
					if tid2 != "" and not _talent_db.has(tid2):
						_error(fname, "%s.actions[%d].talent_id" % [eid, i], "词条不存在: %s" % tid2)
				"unlock_equipment":
					var eid2 : String = str(ad.get("item_id", ""))
					if eid2 != "" and not _item_db.has(eid2) and not _relic_db.has(eid2):
						_error(fname, "%s.actions[%d].item_id" % [eid, i], "物品不存在: %s" % eid2)
				"unlock_relics":
					_warn(fname, "%s.actions[%d]" % [eid, i],
						"unlock_relics action 已废弃（遗物统一走 BOSS 节点）")

func _validate_boss_phases(fname: String, unit_key: String, u: Dictionary) -> void:
	var raw: Variant = u.get("phases", [])
	if not (raw is Array) or (raw as Array).is_empty():
		return
	var arr: Array = raw
	var valid_triggers: Array = ["initial", "hp_below", "on_death"]
	var valid_hp_modes: Array = ["full", "keep_ratio", "keep_absolute", "custom_ratio"]
	var seen_trigger: Dictionary = {}

	for i in range(arr.size()):
		var p: Variant = arr[i]
		if not (p is Dictionary):
			_error(fname, "%s.phases[%d]" % [unit_key, i], "不是 Dictionary")
			continue
		var d: Dictionary = p
		var trig: String = str(d.get("trigger", ""))
		if trig not in valid_triggers:
			_error(fname, "%s.phases[%d].trigger" % [unit_key, i], "未知触发: %s" % trig)
		if i == 0 and trig != "initial":
			_error(fname, "%s.phases[0].trigger" % unit_key, "第一阶段必须是 initial")
		if i > 0 and trig == "initial":
			_error(fname, "%s.phases[%d].trigger" % [unit_key, i], "initial 只能出现在第一阶段")
		if trig in seen_trigger and trig != "hp_below":
			_warn(fname, "%s.phases[%d].trigger" % [unit_key, i], "重复触发类型: %s" % trig)
		seen_trigger[trig] = true

		var hm: String = str(d.get("hp_mode", "full"))
		if hm not in valid_hp_modes:
			_error(fname, "%s.phases[%d].hp_mode" % [unit_key, i], "未知 HP 模式: %s" % hm)
		if trig == "hp_below":
			var th: float = float(d.get("threshold", 0.5))
			if th <= 0.0 or th >= 1.0:
				_error(fname, "%s.phases[%d].threshold" % [unit_key, i], "阈值必须在 (0,1) 内")

		var form_id: String = str(d.get("form_unit_id", d.get("form", "")))
		if form_id != "" and form_id != "self":
			if not _unit_db.has(form_id):
				_error(fname, "%s.phases[%d].form_unit_id" % [unit_key, i], "形态单位不存在: %s" % form_id)

		var mid: String = str(d.get("mechanic_id", ""))
		if mid != "" and mid not in ["ash_shield", "soul_drain"]:
			_warn(fname, "%s.phases[%d].mechanic_id" % [unit_key, i], "未注册的机制: %s" % mid)
