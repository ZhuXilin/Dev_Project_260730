class_name UnitDataManager
extends RefCounted

## ★ v6.62p：献祭赋能单位的统一图片/动画资源——所有显示入口都用它替换原单位资源
const EMPOWERED_FRAMES_PATH : String = "res://content/images/characters/unit_overlord_frames.tres"

static var GROWTH_HP_PER_POINT : int = 1
static var _growth_loaded : bool = false

static func _ensure_growth_config():
	if _growth_loaded: return
	_growth_loaded = true
	GROWTH_HP_PER_POINT = int(GameConfigManager.get_value("progression_config.json", "growth_hp_per_point", 1))

static var _weapon_category_display: Dictionary = {
	"sword": "剑", "spear": "枪", "axe": "斧", "bow": "弓",
	"shield": "盾", "crossbow": "弩", "staff": "法杖",
	"spellbook": "魔法书", "dragonstone": "龙石"
}

static var _unit_display_name: Dictionary = {
	"swordsman": "剑士", "spearman": "枪兵", "axeman": "斧兵",
	"archer": "弓兵", "pegasus": "飞马", "mage": "法师",
	"cleric": "修女", "dragonborn": "龙人", "armored": "重甲兵"
}

static var _cn_to_en_unit: Dictionary = {
	"剑士": "swordsman", "枪兵": "spearman", "斧兵": "axeman",
	"弓兵": "archer", "飞马": "pegasus", "法师": "mage",
	"修女": "cleric", "龙人": "dragonborn", "重甲兵": "armored"
}

static var _unit_data_cache: Dictionary = {}
static var _data_loaded: bool = false

static func _load_unit_data():
	if _data_loaded: return
	_data_loaded = true
	var path = Config.PATHS.UNIT_DATA
	if not FileAccess.file_exists(path):
		push_error("单位数据 JSON 文件不存在: ", path)
		return
	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	file.close()
	var data = JSON.parse_string(content)
	if data == null or not data is Dictionary:
		push_error("JSON 解析失败")
		return
	_unit_data_cache = data

static func reload_all() -> void:
	_data_loaded = false
	_unit_data_cache.clear()
	_load_unit_data()
	print("[UnitDataManager] 数据已重载，共 %d 个单位" % _unit_data_cache.size())
	if TalentManager:
		TalentManager.reload_all()

static func _normalize_unit_key(unit_name: String) -> String:
	return _cn_to_en_unit.get(unit_name, unit_name)

static func normalize_unit_key(unit_name: String) -> String:
	return _normalize_unit_key(unit_name)

static func get_unit_data(unit_name: String) -> Dictionary:
	_load_unit_data()
	var key = _normalize_unit_key(unit_name)
	return _unit_data_cache.get(key, {})

static func get_all_unit_data() -> Dictionary:
	_load_unit_data()
	return _unit_data_cache

static func get_sprite_frames_path(unit_name: String) -> String:
	return get_unit_data(unit_name).get("sprite_frames_path", "")

static func get_default_stats(unit_name: String) -> UnitData:
	var dict = get_unit_data(unit_name)
	var data = UnitData.new()
	data.max_hp = dict.get("max_hp", 20)
	data.hit_points = data.max_hp
	data.strength = dict.get("strength", 5)
	data.dexterity = dict.get("dexterity", 5)
	data.intelligence = dict.get("intelligence", 3)
	data.faith = dict.get("faith", 3)
	data.move_range = dict.get("move_range", 5)
	data.ignore_terrain_cost = dict.get("ignore_terrain_cost", false)
	data.hidden_from_roster = bool(dict.get("hidden_from_roster", false))
	data.is_boss = bool(dict.get("is_boss", false))
	# ★ v6.58：击杀提供经验（来自 unit_data.json 的 exp，按敌人强度配置）
	data.kill_exp = int(dict.get("exp", 0))
	data.boss_mechanic_id = str(dict.get("boss_mechanic_id", ""))
	data.avatar = str(dict.get("avatar", ""))

	var bmp_data = dict.get("boss_mechanic_params", {})
	if bmp_data is Dictionary:
		data.boss_mechanic_params = bmp_data.duplicate(true)
	var bdh_data = dict.get("boss_dialogue_hooks", {})
	if bdh_data is Dictionary:
		data.boss_dialogue_hooks = bdh_data.duplicate(true)

	data.phases = UnitData.normalize_phases(dict.get("phases", []))

	# ★ v4.8：武器数值直接内联（无 arcane 字段）
	data.weapon_name = str(dict.get("weapon_name", ""))
	data.attack = 0.0  # ★ v7.67：基础值已移除，加载末尾由 compute_attack() 派生填入
	data.attack_style = str(dict.get("attack_style", "standard"))
	data.attack_range = int(dict.get("attack_range", 1))
	data.min_attack_range = int(dict.get("min_attack_range", 1))
	data.weapon_category = str(dict.get("weapon_category", ""))
	var wm_raw = dict.get("modifier", {})
	data.modifier = (wm_raw as Dictionary).duplicate(true) if wm_raw is Dictionary else {}
	var wh_raw = dict.get("heavy_attack", {})
	data.heavy_attack = (wh_raw as Dictionary).duplicate(true) if wh_raw is Dictionary else {}
	var wma_raw = dict.get("magic_attack", {})
	data.magic_attack = (wma_raw as Dictionary).duplicate(true) if wma_raw is Dictionary else {}
	var whe_raw = dict.get("heal_effect", {})
	data.heal_effect = (whe_raw as Dictionary).duplicate(true) if whe_raw is Dictionary else {}
	# ★ v7.67：攻击力由属性×modifier 派生（属性/modifier 均已就位）
	data.attack = data.compute_attack()

	# ★ 攻击特效：普攻 + 按技能 id 映射（随单位配置，战斗表现层读取）
	var ae_raw = dict.get("attack_effects", {})
	data.attack_effects = (ae_raw as Dictionary).duplicate(true) if ae_raw is Dictionary else {}

	return data

static func create_unit_data(unit_name: String, _for_boss: bool = false) -> UnitData:
	var key = _normalize_unit_key(unit_name)
	var dict = get_unit_data(key)
	var data = get_default_stats(key)
	data.unit_name = key
	data.display_name = dict.get("display_name", "")
	if data.display_name == "":
		data.display_name = _unit_display_name.get(key, key)
	data.faction = dict.get("faction", "")
	data.team_id = 0
	data.experience = 0
	data.level = 1

	data.core_trait = dict.get("core_trait", "")
	data.avatar = dict.get("avatar", "")

	# 防具槽
	data.max_armor_slots = int(dict.get("max_armor_slots", 2))
	data.armor_slots.clear()
	for i in range(data.max_armor_slots):
		data.armor_slots.append(null)
	var default_armors: Array = dict.get("default_armors", [])
	for aid in default_armors:
		if not (aid is String) or aid == "": continue
		var armor_inst := ItemInstance.new()
		armor_inst.item_id = aid
		armor_inst.count = 1
		for i in range(data.armor_slots.size()):
			if data.armor_slots[i] == null:
				data.armor_slots[i] = armor_inst
				break

	# ★ v7.19：基础魂火技能作为【技能词条】默认装备在 slot0；默认被动天赋放 slot1。
	data.base_soul_skill = str(dict.get("base_soul_skill", ""))
	data.talent_slots.clear()
	# slot0：固定魂火技能词条（单位自带，默认装备）
	if data.base_soul_skill != "" and TalentManager.get_talent_data(data.base_soul_skill) != null:
		var base_inst := TalentInstance.new()
		base_inst.talent_id = data.base_soul_skill
		base_inst.current_stack = 0
		base_inst.is_active = true
		base_inst.is_ready = true
		base_inst.cooldown_remaining = 0
		base_inst.is_base = true
		data.talent_slots.append(base_inst)
	else:
		data.talent_slots.append(null)
	# slot1：默认被动天赋（crit/block/parry 等）
	var default_talents = dict.get("default_talents", [])
	for talent_id in default_talents:
		if talent_id == data.base_soul_skill: continue
		var talent_inst = TalentInstance.new()
		talent_inst.talent_id = talent_id
		talent_inst.current_stack = 0
		talent_inst.is_active = true
		talent_inst.is_ready = false  # 被动靠 accumulate 充能
		data.talent_slots.append(talent_inst)
		break  # 目前只留 1 个被动位
	# 固定 2 槽：技能 + 被动
	while data.talent_slots.size() < 2:
		data.talent_slots.append(null)
	data.max_talent_slots = 2
	return data

static func get_sacrifice_buff(unit_name: String) -> Dictionary:
	return get_unit_data(unit_name).get("sacrifice_buff", {})

static func get_sacrifice_buff_display(unit_name: String) -> String:
	var buff : Dictionary = get_sacrifice_buff(unit_name)
	return buff.get("display", "")

static func get_display_name(unit_name: String) -> String:
	var key = _normalize_unit_key(unit_name)
	var data = get_unit_data(key)
	if data.is_empty(): return _unit_display_name.get(key, key)
	var display = data.get("display_name", "")
	return display if display != "" else _unit_display_name.get(key, key)

static func get_display_name_full(unit_name: String) -> String:
	var key = _normalize_unit_key(unit_name)
	var data = get_unit_data(key)
	if data.is_empty():
		return "%s|无|%s" % [_unit_display_name.get(key, key), key]
	var display = data.get("display_name", "")
	if display == "": display = _unit_display_name.get(key, key)
	return "%s|%s|%s" % [display, data.get("faction", "无"), _unit_display_name.get(key, key)]

static func get_faction(unit_name: String) -> String:
	return get_unit_data(unit_name).get("faction", "")

static func get_description(unit_name: String) -> String:
	return get_unit_data(unit_name).get("description", "")

static func get_weapon_category_display(category: String) -> String:
	return _weapon_category_display.get(category, category)

static func get_all_unit_ids() -> Array:
	_load_unit_data()
	var ids : Array = []
	for key in _unit_data_cache.keys(): ids.append(key)
	ids.sort()
	return ids

static func get_attr_cap_levels(unit_type: String) -> Array:
	var levels = get_unit_data(unit_type).get("attr_cap_levels", [])
	if levels is Array:
		return (levels as Array).duplicate(true)
	return []

static func has_attr_cap_levels(unit_type: String) -> bool:
	return not get_attr_cap_levels(unit_type).is_empty()

static func get_attr_cap_total_bonus(unit_type: String, cur_lv: int) -> Dictionary:
	var levels : Array = get_attr_cap_levels(unit_type)
	var total : Dictionary = {}
	# ★ v8.x：用 float 累加——取消 modifier 后成长值带小数（如枪兵力量 0.95 / 1.18），
	#   旧的 int() 会把每档小数逐个抹零，敌方等级成长就和玩家 apply_level_up 的曲线对不上。
	for i in range(cur_lv):
		var lv_dict : Dictionary = {}
		if i < levels.size(): lv_dict = levels[i]
		for k in lv_dict: total[k] = float(total.get(k, 0)) + float(lv_dict[k])
	return total

static func get_attr_cap_level_bonus(unit_type: String, level_idx: int) -> Dictionary:
	var levels : Array = get_attr_cap_levels(unit_type)
	if level_idx >= 0 and level_idx < levels.size() and levels[level_idx] is Dictionary:
		return (levels[level_idx] as Dictionary).duplicate(true)
	return {}

static func get_level_mechanics(unit_type: String, level_idx: int) -> Dictionary:
	var arr : Variant = get_unit_data(unit_type).get("level_mechanics", [])
	if arr is Array and level_idx >= 0 and level_idx < (arr as Array).size() and (arr as Array)[level_idx] is Dictionary:
		return ((arr as Array)[level_idx] as Dictionary).duplicate(true)
	return {}

static func get_attr_cap(unit_key: String) -> int:
	const LEVELS : Array[int] = [0, 2, 5, 8, 12, 16, 20, 25]
	var lv : int = int(GameState.unit_attr_cap.get(unit_key, 0))
	return LEVELS[clampi(lv, 0, LEVELS.size() - 1)]

static func get_display_name_from_unit(unit: Unit) -> String:
	var display_name = unit.unit_stats.display_name if unit.unit_stats.display_name != "" else unit.unit_stats.unit_name
	var faction = unit.unit_stats.faction if unit.unit_stats.faction != "" else "无"
	return "%s|%s|%s" % [display_name, faction, unit.unit_stats.unit_name]

static func get_unit_type_display_name(unit_name: String) -> String:
	return _unit_display_name.get(_normalize_unit_key(unit_name), unit_name)

static func apply_growth(stats: UnitData, unit_type: String) -> void:
	if GameState.unit_growth.is_empty() or not GameState.unit_growth.has(unit_type): return
	var g = GameState.unit_growth[unit_type]
	stats.max_hp += int(g.get("vitality", 0)) * GROWTH_HP_PER_POINT
	# ★ v8.x：四维是 float，这里用 float 取值——配置写 1.5 就该给 1.5，不再被 int() 抹成 1。
	stats.strength += float(g.get("strength", 0))
	stats.dexterity += float(g.get("dexterity", 0))
	stats.intelligence += float(g.get("intelligence", 0))
	stats.faith += float(g.get("faith", 0))

static var _sprite_frames_cache : Dictionary = {}
static var _idle_texture_cache : Dictionary = {}

static func get_sprite_frames(unit_name: String) -> SpriteFrames:
	var key := normalize_unit_key(unit_name)
	if _sprite_frames_cache.has(key): return _sprite_frames_cache[key]
	var path = get_sprite_frames_path(key)
	if path != "" and ResourceLoader.exists(path):
		var sf = load(path) as SpriteFrames
		if sf:
			_sprite_frames_cache[key] = sf
			return sf
	return null

## ★ 单位 UI 里显示的 spritesheet 统一染成我方主色（Config.SPRITESHEET_TEAM_COLORS[0]）
## 缓存 key 带 team_id，将来若需显示敌方单位可直接传参
static func get_idle_texture(unit_name: String, team_id: int = 0) -> Texture2D:
	var key := "%s|%d" % [normalize_unit_key(unit_name), team_id]
	if _idle_texture_cache.has(key): return _idle_texture_cache[key]
	var sf = get_sprite_frames(unit_name)
	if sf and sf.has_animation("idle") and sf.get_frame_count("idle") > 0:
		var tex = sf.get_frame_texture("idle", 0)
		var tinted : Texture2D = Config.get_tinted_texture(tex, team_id)
		_idle_texture_cache[key] = tinted
		return tinted
	return null


## ★ v6.62p：赋能单位的头像纹理（overlord frames 的 idle 首帧），带缓存
static var _empowered_idle_texture : Texture2D = null
static func get_empowered_idle_texture() -> Texture2D:
	if _empowered_idle_texture != null: return _empowered_idle_texture
	var sf := load(EMPOWERED_FRAMES_PATH) as SpriteFrames
	if sf and sf.has_animation("idle") and sf.get_frame_count("idle") > 0:
		# ★ 统一染成我方主色（源色不匹配时原样保留，不影响专属配色）
		_empowered_idle_texture = Config.get_tinted_texture(sf.get_frame_texture("idle", 0), 0)
	return _empowered_idle_texture

## ★ 统一染色：用 Config 的队伍色把 spritesheet 源色换掉（默认我方 team 0）
static func create_idle_texture_rect(unit_name: String, icon_size: Vector2 = Vector2(32, 32), override_path: String = "", team_id: int = 0) -> TextureRect:
	var rect := TextureRect.new()
	rect.custom_minimum_size = icon_size
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sf: SpriteFrames = null
	if override_path != "" and ResourceLoader.exists(override_path):
		sf = load(override_path) as SpriteFrames
	else:
		sf = get_sprite_frames(unit_name)

	if sf and sf.has_animation("idle") and sf.get_frame_count("idle") > 0:
		# ★ 整份 SpriteFrames 一次性染色并缓存，逐帧切换时直接取染色后的纹理
		var tinted_frames : SpriteFrames = Config.get_tinted_frames(sf, team_id)
		rect.texture = tinted_frames.get_frame_texture("idle", 0)
		var timer := Timer.new()
		timer.wait_time = 0.25
		timer.autostart = true
		rect.add_child(timer)
		var frame_count := tinted_frames.get_frame_count("idle")
		var idx := {"value": 0}
		timer.timeout.connect(func():
			if not is_instance_valid(rect): return
			idx["value"] = (idx["value"] + 1) % frame_count
			var t = tinted_frames.get_frame_texture("idle", idx["value"])
			if t: rect.texture = t
		)
	else:
		rect.visible = false
	return rect

static func create_unit_icon_button(unit_name: String, icon_size: Vector2 = Vector2(24, 24), override_path: String = "") -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = icon_size
	btn.focus_mode = Control.FOCUS_NONE
	var empty_sb := StyleBoxEmpty.new()
	empty_sb.content_margin_left = 0
	empty_sb.content_margin_right = 0
	empty_sb.content_margin_top = 0
	empty_sb.content_margin_bottom = 0
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)
	btn.add_theme_stylebox_override("focus", empty_sb)
	btn.add_theme_stylebox_override("disabled", empty_sb)
	var icon_rect = create_idle_texture_rect(unit_name, icon_size, override_path)
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_child(icon_rect)
	return btn

static func bind_unit_icon_hover(btn: Button, unit_id: String, info_panel: Control, hover_manager: Node, click_cb: Callable = Callable()):
	if click_cb.is_valid():
		btn.pressed.connect(click_cb)
		btn.pressed.connect(func(): SoundManager.play_select_sound())
	if not hover_manager.has_method("_on_icon_hover_entered"):
		push_error("hover_manager 缺少 _on_icon_hover_entered 方法")
		return
	btn.mouse_entered.connect(func(): hover_manager._on_icon_hover_entered(unit_id, info_panel))
	btn.mouse_exited.connect(func(): hover_manager._on_icon_hover_exited(info_panel))
	btn.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			if info_panel and info_panel.visible:
				info_panel.toggle_mode()
				btn.get_viewport().set_input_as_handled()
	)

static func get_avatar_by_speaker(speaker: String) -> String:
	_load_unit_data()
	if speaker == "": return ""
	for key in _unit_data_cache:
		var d : Dictionary = _unit_data_cache[key]
		if str(d.get("display_name", "")) == speaker: return str(d.get("avatar", ""))
	if _unit_data_cache.has(speaker): return str(_unit_data_cache[speaker].get("avatar", ""))
	return ""


# ============================================================
#  ★ 统一生成带画框的单位 Avatar（比例一致，不缩放）
# ============================================================
static func create_unit_avatar_rect(unit_name: String, avatar_size: Vector2 = Vector2(48, 48), _empowered: bool = false) -> TextureRect:
	var rect := TextureRect.new()
	rect.custom_minimum_size = avatar_size
	rect.size = avatar_size
	# EXPAND_IGNORE_SIZE：忽略图片自带的尺寸，严格使用我们给的
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# KEEP_ASPECT_CENTERED：保持原图比例并居中（不会拉伸变形）
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# ★ v7.51：头像恒用该单位自己的头像；献祭/死亡单位的置灰由调用方 modulate 处理，
	#   超极化也不再在这里换成 overlord 纹理（战场形象与头像保持一致）。
	var avatar_id = GameState.get_unit_avatar(unit_name)
	var tex : Texture2D = IconManager.get_icon_or_null(avatar_id)
	if tex:
		rect.texture = tex
	else:
		# 兜底：如果没有配置头像，用序列帧的第一帧
		var fallback = get_idle_texture(unit_name)
		if fallback:
			rect.texture = fallback
		else:
			rect.modulate = Color(1, 1, 1, 0) # 全透明
	return rect

# 生成头像复合控件（★ v6.72z：移除垫底画框 Panel —— 头像图片不再垫 UI 块）
static func create_unit_avatar_with_frame(unit_name: String, frame_size: Vector2 = Vector2(54, 54), avatar_size: Vector2 = Vector2(48, 48), _empowered: bool = false) -> Control:
	var wrapper := Control.new()
	wrapper.custom_minimum_size = frame_size
	wrapper.size = frame_size
	wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	# ★ v6.72z：删除原垫底层（Panel + STYLEBOX_8BIT 画框）。
	#   用户要求头像图片下不垫任何 UI 块，只保留纯头像图。
	
	# 头像层（居中）
	var tex_rect = create_unit_avatar_rect(unit_name, avatar_size)
	tex_rect.position = (frame_size - avatar_size) / 2.0
	wrapper.add_child(tex_rect)
	
	return wrapper

# 生成带画框的按钮（供列表使用）
static func create_unit_avatar_button(unit_name: String, frame_size: Vector2 = Vector2(54, 54), avatar_size: Vector2 = Vector2(48, 48), _empowered: bool = false) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = frame_size
	btn.focus_mode = Control.FOCUS_NONE
	
	# 清除默认样式
	var empty_sb := StyleBoxEmpty.new()
	empty_sb.content_margin_left = 0
	empty_sb.content_margin_right = 0
	empty_sb.content_margin_top = 0
	empty_sb.content_margin_bottom = 0
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)
	btn.add_theme_stylebox_override("focus", empty_sb)
	btn.add_theme_stylebox_override("disabled", empty_sb)
	
	var framed_avatar = create_unit_avatar_with_frame(unit_name, frame_size, avatar_size)
	framed_avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	framed_avatar.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_child(framed_avatar)
	
	return btn
