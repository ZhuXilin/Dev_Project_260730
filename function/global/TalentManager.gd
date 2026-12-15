extends RefCounted
class_name TalentManager

static var _talent_db: Dictionary = {}
static var _talent_data_loaded: bool = false

static var EXP_THRESHOLDS : Array = [0, 100, 300, 600]
static var MAX_TALENT_LEVEL : int = 3
static var MAX_TALENT_EXP : int = 600
static var _exp_thresholds_loaded : bool = false


static func _ensure_exp_thresholds():
	if _exp_thresholds_loaded: return
	_exp_thresholds_loaded = true
	var cfg : Dictionary = GameConfigManager.get_file("progression_config.json")
	EXP_THRESHOLDS = cfg.get("talent_exp_thresholds", [0, 100, 300, 600]).duplicate()
	MAX_TALENT_LEVEL = int(cfg.get("talent_max_level", 3))
	MAX_TALENT_EXP = int(cfg.get("talent_max_exp", 600))


static func load_talent_data():
	if _talent_data_loaded:
		return
	_talent_data_loaded = true
	var path = Config.PATHS.TALENT_DATA
	if not FileAccess.file_exists(path):
		push_error("词条数据文件不存在: ", path)
		return
	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	file.close()
	var data = JSON.parse_string(content)
	if data == null or not data is Dictionary:
		push_error("词条 JSON 解析失败")
		return
	for key in data:
		var dict = data[key]
		var talent = TalentData.new()
		talent.id = dict.get("id", key)
		talent.display_name = dict.get("display_name", key)
		talent.description = dict.get("description", "")
		talent.flavor = dict.get("flavor", "")
		talent.school = dict.get("school", "")
		talent.rarity = dict.get("rarity", "common")
		talent.accumulation_threshold = dict.get("accumulation_threshold", 3)
		talent.cooldown_after_trigger = int(dict.get("cooldown_after_trigger", 0))
		talent.effect_type = dict.get("effect_type", "attack")
		talent.effect_params = dict.get("effect_params", {})
		talent.icon_path = dict.get("icon", "")
		talent.compatible_units = dict.get("compatible_units", [])
		talent.unlock_type = dict.get("unlock_type", "default")
		talent.soul_cost = int(dict.get("soul_cost", 0))
		talent.is_active_skill = bool(dict.get("is_active_skill", false))
		talent.skill_cooldown = int(dict.get("skill_cooldown", 0))
		# ★ v6.72：共鸣字段改名 school_affinity（纯流派倾向数据，不再加 Lv）
		talent.school_affinity = str(dict.get("school_affinity", dict.get("resonance_school", "")))
		talent.tutorial_stage = int(dict.get("tutorial_stage", 3))
		# ★ v6.71：技能池三层新字段
		talent.anchor = str(dict.get("anchor", ""))
		talent.unit_type_scaling = dict.get("unit_type_scaling", {})
		talent.tags = dict.get("tags", [])
		talent.scaling = str(dict.get("scaling", ""))
		talent.cost = int(dict.get("cost", 0))
		talent.cooldown = int(dict.get("cooldown", 0))
		_talent_db[talent.id] = talent
	print("成功加载 ", _talent_db.size(), " 个词条")


## ★ v6.63：体系「1 主动 + 1 转职被动」——转职不得给第二个主动攻击技能。
## 若转职配置授予的是主动技能，转成通用残响被动 `combo`（普攻追加伤害，自动结算、不占按钮）。
## 原主动的流派标签由防具词条承载，残响只保留一个小自动效果，不写第二个 active。
const ECHO_PASSIVE_ID: String = "combo"

static func resolve_granted_talent(talent_id: String) -> String:
	if talent_id == "":
		return ""
	var d := get_talent_data(talent_id)
	if d != null and d.is_active_skill:
		return ECHO_PASSIVE_ID
	return talent_id


static func reload_all() -> void:
	_talent_data_loaded = false
	_talent_db.clear()
	load_talent_data()
	print("[TalentManager] 数据已重载，共 %d 个词条" % _talent_db.size())


static func get_talent_data(talent_id: String) -> TalentData:
	load_talent_data()
	return _talent_db.get(talent_id)


## ★ v7.99：取技能 effect_params（供属性升降状态标记等展示逻辑读取，无副作用）
static func get_effect_params(talent_id: String) -> Dictionary:
	var data : TalentData = get_talent_data(talent_id)
	return data.effect_params if data != null else {}


static func get_talent_icon(talent_id: String) -> Texture2D:
	if talent_id == "":
		return null
	var data = get_talent_data(talent_id)
	if data and data.icon_path != "":
		return IconManager.get_icon(data.icon_path)
	return null


static func get_talents_by_school(school: String) -> Array[TalentData]:
	load_talent_data()
	var result = []
	for talent in _talent_db.values():
		if talent.school == school:
			result.append(talent)
	return result


static func get_all_talent_ids() -> Array:
	load_talent_data()
	var ids : Array = []
	for key in _talent_db:
		ids.append(key)
	ids.sort()
	return ids


static func get_default_unlocked_talents() -> Array:
	load_talent_data()
	var result : Array = []
	for tid in _talent_db:
		if _talent_db[tid].unlock_type == "default":
			result.append(tid)
	return result


static func get_soul_unlockable_talents() -> Dictionary:
	load_talent_data()
	var result : Dictionary = {}
	for tid in _talent_db:
		if _talent_db[tid].unlock_type == "soul":
			result[tid] = _talent_db[tid].soul_cost
	return result


static func get_story_locked_talents() -> Array:
	load_talent_data()
	var result : Array = []
	for tid in _talent_db:
		if _talent_db[tid].unlock_type == "story":
			result.append(tid)
	return result


static func get_soul_cost(talent_id: String) -> int:
	var data = get_talent_data(talent_id)
	if not data:
		return -1
	if data.unlock_type != "soul":
		return -1
	return data.soul_cost


static func get_talent_instance(unit, talent_id: String):
	if unit == null: return null
	if unit is UnitData:
		for inst in unit.talent_slots:
			if inst and inst.talent_id == talent_id and inst.is_active:
				return inst
		if unit.advanced_talent_inst and unit.advanced_talent_inst.talent_id == talent_id and unit.advanced_talent_inst.is_active:
			return unit.advanced_talent_inst
		return null
	else:
		return unit.get_talent_instance(talent_id)

## ★ v7.22：持续型被动判定——只看单位是否装备该词条，不看充能/就绪状态。
##   用于斩杀(暴击率)/披甲(物减)/狙击(距离伤害)/反击/击溃/圣伤等常驻被动。
static func has_passive(unit, talent_id: String) -> bool:
	var inst = get_talent_instance(unit, talent_id)
	return inst != null and inst.is_active


## 取被动词条的 effect_params（未装备返回空字典）
static func get_passive_params(unit, talent_id: String) -> Dictionary:
	if not has_passive(unit, talent_id):
		return {}
	var data = get_talent_data(talent_id)
	return data.effect_params if data else {}


## ★ v8.x：初始魂火技能的「常驻被动」参数（slot0 固定装配即生效，不看魂火就绪/爆发）。
##   同时兼容 Unit（读 unit_stats.base_soul_skill）与 UnitData（直接读 base_soul_skill），
##   战场 / 竞技场 / 模拟器 / 装备面板同源。未装备初始技能时返回空字典。
static func get_initial_skill_params(unit) -> Dictionary:
	if unit == null:
		return {}
	var skill_id : String = ""
	if unit is UnitData:
		skill_id = str((unit as UnitData).base_soul_skill)
	else:
		var us_v : Variant = unit.get("unit_stats")
		if us_v is UnitData:
			skill_id = str((us_v as UnitData).base_soul_skill)
		else:
			var bs : Variant = unit.get("base_soul_skill")
			skill_id = str(bs) if bs != null else ""
	if skill_id == "":
		return {}
	return get_passive_params(unit, skill_id)


## 初始技能常驻被动里的数值字段（如 passive_physical_reduction / passive_crit_chance），缺省返回 default_value
static func get_initial_passive_float(unit, key: String, default_value: float = 0.0) -> float:
	var p : Dictionary = get_initial_skill_params(unit)
	return float(p.get(key, default_value))


## 初始技能常驻被动的面板文案（effect_params.passive_desc）
static func get_initial_passive_desc(unit) -> String:
	var p : Dictionary = get_initial_skill_params(unit)
	return str(p.get("passive_desc", ""))


static func is_talent_ready(unit, talent_id: String) -> bool:
	var inst = get_talent_instance(unit, talent_id)
	return inst != null and inst.is_ready and inst.is_active

static func reset_talent(unit, talent_id: String):
	if unit == null: return
	var inst = get_talent_instance(unit, talent_id)
	if not inst: return
	inst.reset()
	# ★ v6.72：优先读新字段 cooldown（兼容旧 cooldown_after_trigger），
	#   让 v6.71 全量迁移的字段真正生效；否则改 JSON 的 cooldown 不起作用。
	var cd = get_cooldown_after_trigger(talent_id)
	var data = get_talent_data(talent_id)
	if data:
		cd = data.get_cooldown()   # 新字段优先，内部回退 cooldown_after_trigger
		var reduction : int = int(data.effect_params.get("cooldown_reduction", 0))
		cd = maxi(0, cd - reduction)
	if cd > 0:
		inst.cooldown_remaining = cd
	else:
		# ★ v6.24：零冷却主动技能显式归零，避免残留上次冷却值；
		#   就绪态交给每回合 accumulate_talents 恢复，不能在这里置 true
		#   （本函数也被 cd=0 的被动词条调用，置 true 会导致其每回合反复触发）。
		inst.cooldown_remaining = 0


static func get_cooldown_after_trigger(talent_id: String) -> int:
	var data = get_talent_data(talent_id)
	if not data:
		return 0
	return data.cooldown_after_trigger


static func accumulate_talents(talent_slots: Array) -> void:
	for inst in talent_slots:
		if not inst or not inst.is_active:
			continue
		var data = get_talent_data(inst.talent_id)
		if not data:
			continue
		if data.is_active_skill:
			if inst.cooldown_remaining >= 9999:
				continue
			if inst.cooldown_remaining > 0:
				inst.cooldown_remaining -= 1
			# ★ v6.24：冷却归零（含 cd=0 的零冷却技能）即恢复就绪。
			#   旧逻辑只在"递减到 0 的那一帧"置 ready，导致 0 冷却技能释放后永久锁死。
			if inst.cooldown_remaining <= 0:
				inst.is_ready = true
			continue
		if inst.cooldown_remaining >= 9999:
			continue
		if inst.cooldown_remaining > 0:
			inst.cooldown_remaining -= 1
			continue
		inst.current_stack += 1
		if inst.current_stack >= data.accumulation_threshold:
			inst.is_ready = true


static func is_active_skill_ready(unit, talent_id: String) -> bool:
	var data = get_talent_data(talent_id)
	if not data or not data.is_active_skill:
		return false
	if unit == null:
		return false
	var inst = unit.get_talent_instance(talent_id)
	if not inst or not inst.is_active:
		return false
	return inst.is_ready


static func consume_active_skill(unit, talent_id: String) -> void:
	reset_talent(unit, talent_id)
	# v6.73：爆发态标记只看魂火阈值、与技能冷却无关，无需在此刷新
	# （魂火变化由 SoulFireManager.soul_fire_changed 信号驱动 Unit._on_soul_fire_changed）。


static func get_ready_active_skills(unit) -> Array:
	var result : Array = []
	if unit == null:
		return result
	for inst in unit.talent_slots:
		if not inst or not inst.is_active:
			continue
		var data = get_talent_data(inst.talent_id)
		if not data or not data.is_active_skill:
			continue
		if inst.is_ready:
			result.append(inst.talent_id)
	var adv = unit.advanced_talent_inst
	if adv and adv.is_active:
		var data_adv = get_talent_data(adv.talent_id)
		if data_adv and data_adv.is_active_skill and adv.is_ready:
			result.append(adv.talent_id)
	return result


static func get_talent_compatible_units(talent_id: String) -> Array:
	load_talent_data()
	var data = _talent_db.get(talent_id)
	if not data:
		return []
	return data.compatible_units if data.compatible_units != null else []


static func is_talent_compatible_with_unit(talent_id: String, unit_name: String, adv_class: String = "") -> bool:
	var compatible = get_talent_compatible_units(talent_id)
	if compatible.is_empty():
		return true
	var key = UnitDataManager.normalize_unit_key(unit_name)
	if key in compatible:
		return true
	if adv_class != "" and adv_class in compatible:
		return true
	return false


static func get_talent_exp(unit_type: String, talent_id: String) -> int:
	var unit_dict = GameState.talent_exp.get(unit_type, {})
	return int(unit_dict.get(talent_id, 0))


static func _get_level_span(level: int) -> int:
	var i : int = clampi(level, 1, MAX_TALENT_LEVEL)
	return EXP_THRESHOLDS[i] - EXP_THRESHOLDS[i - 1]


static func get_talent_level(unit_type: String, talent_id: String) -> int:
	var cur_exp : int = get_talent_exp(unit_type, talent_id)
	var lv : int = 1
	for i in range(EXP_THRESHOLDS.size()):
		if cur_exp >= EXP_THRESHOLDS[i]:
			lv = i + 1
		else:
			break
	return mini(lv, MAX_TALENT_LEVEL)


static func get_talent_exp_in_level(unit_type: String, talent_id: String) -> int:
	var cur_exp : int = get_talent_exp(unit_type, talent_id)
	if cur_exp >= MAX_TALENT_EXP:
		return _get_level_span(MAX_TALENT_LEVEL)
	var lv : int = get_talent_level(unit_type, talent_id)
	return cur_exp - int(EXP_THRESHOLDS[lv - 1])


static func get_level_required_exp(unit_type: String, talent_id: String) -> int:
	return _get_level_span(get_talent_level(unit_type, talent_id))


static func is_talent_max_level(unit_type: String, talent_id: String) -> bool:
	return get_talent_exp(unit_type, talent_id) >= MAX_TALENT_EXP


static func add_talent_exp(unit_type: String, talent_id: String, amount: int) -> int:
	if amount <= 0:
		return 0
	var old_exp = get_talent_exp(unit_type, talent_id)
	var new_exp = mini(old_exp + amount, MAX_TALENT_EXP)
	var actual = new_exp - old_exp
	if actual <= 0:
		return 0
	if not GameState.talent_exp.has(unit_type):
		GameState.talent_exp[unit_type] = {}
	GameState.talent_exp[unit_type][talent_id] = new_exp
	return actual
