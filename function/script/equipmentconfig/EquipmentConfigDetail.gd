class_name EquipmentConfigDetail
extends RefCounted

const Style = preload("res://function/script/equipmentconfig/EquipmentConfigStyle.gd")

## ★ v7.68：防具部位化展示名
const ATTR_DISPLAY_NAMES : Dictionary = {
	"max_hp": "生命", "vitality": "体质", "strength": "力量",
	"dexterity": "敏捷", "intelligence": "智力", "faith": "信仰",
	"physical_defense": "物防", "magic_defense": "魔防",
}
const PART_DISPLAY_NAMES : Dictionary = {
	"head": "头部", "chest": "胸甲", "gloves": "手套", "boots": "靴子", "accessory": "饰品"
}

var panel = null
var _info_ui : Control = null
var _hover_ref : Dictionary = {}   # {"kind": "item/relic/talent/aura/unit", "id": "..."}

func _init(p):
	panel = p
	_info_ui = panel.get_node_or_null("VBoxContainer/MainHBox/LeftInfoColumn/DetailZone/ItemInfoPanel")

func has_hover() -> bool:
	return not _hover_ref.is_empty()

func get_hover_ref() -> Dictionary:
	return _hover_ref.duplicate()

func refresh():
	if _hover_ref.is_empty():
		clear_zone()
		return
	var kind : String = _hover_ref.get("kind", "")
	var id : String = _hover_ref.get("id", "")
	match kind:
		"item":   show_item(id)
		"relic":  on_relic_hover_entered(id)
		"talent": on_talent_hover_entered(id)
		"aura":   show_aura(id)
		"unit":   
			var u_data = _hover_ref.get("unit_data", null)
			if u_data: show_unit(u_data)
		_: clear_zone()

func clear_zone():
	_hover_ref.clear()
	if _info_ui and _info_ui.has_method("clear_info"):
		_info_ui.clear_info()


func show_unit(unit : UnitData):
	_hover_ref = {"kind": "unit", "unit_data": unit}
	if FlavorManager.is_narrative_mode():
		var flavor : String = FlavorManager.get_flavor("units", unit.unit_name)
		if flavor == "": flavor = "（暂无叙事）"
		_show_raw("", "", "", flavor, "")
		return

	var display : String = unit.display_name if unit.display_name != "" else unit.unit_name
	var type_name : String = UnitDataManager.get_unit_type_display_name(unit.unit_name)
	
	if unit.advanced_class != "":
		type_name = AdvancedClassManager.get_display_name(unit.advanced_class)

	var desc = ""
	if unit.is_dead: desc += "【已冻结】可通过英灵殿或复活圣油解冻\n"
	
	# 获取 1 级基础数据用于对比
	var base_dict = UnitDataManager.get_unit_data(unit.unit_name)
	var base_hp = int(base_dict.get("max_hp", 0))
	var base_str = int(base_dict.get("strength", 0))
	var base_dex = int(base_dict.get("dexterity", 0))
	var base_int = int(base_dict.get("intelligence", 0))
	var base_fai = int(base_dict.get("faith", 0))
	var base_mov = int(base_dict.get("move_range", 0))

	var stats : Array = []
	
	var fmt_attr = func(base_v, cur_v):
		var diff = cur_v - base_v
		if diff > 0:
			return "%d(+%d)" % [cur_v, diff]
		return str(cur_v)

	# ★ v6.58：等级与经验进度（当前/最大 LV + 当前经验/所需经验）
	if unit.level >= BuildManager.LEVEL_CAP:
		stats.append("等级: Lv%d/%d  MAX" % [unit.level, BuildManager.LEVEL_CAP])
	else:
		stats.append("等级: Lv%d/%d  经验%d/%d" % [
			unit.level, BuildManager.LEVEL_CAP, unit.experience,
			BuildManager.exp_to_next_level(unit.level)])

	# 精简字段名，压缩宽度
	stats.append("HP: %s" % fmt_attr.call(base_hp, unit.max_hp))
	stats.append("力:%s  灵:%s" % [
		fmt_attr.call(base_str, unit.strength), 
		fmt_attr.call(base_dex, unit.dexterity)
	])
	stats.append("智:%s  信:%s" % [
		fmt_attr.call(base_int, unit.intelligence), 
		fmt_attr.call(base_fai, unit.faith)
	])
	stats.append("移动: %s" % fmt_attr.call(base_mov, unit.move_range))

	if unit.weapon_name != "":
		stats.append("武器: %s" % unit.weapon_name)

	# ★ v6.22：单位详情里列出已装备的技能词条名字（hover 单位卡时一眼看清）
	#   技能词条按钮只显示 2 字缩写/图标，这里补全名为 descriptor。
	var skill_names : Array = []
	for slot in unit.talent_slots:
		var inst: TalentInstance = slot as TalentInstance
		if inst and inst.is_active and inst.talent_id != "":
			var td: TalentData = TalentManager.get_talent_data(inst.talent_id)
			if td:
				skill_names.append(td.display_name)
	var adv_inst: TalentInstance = unit.advanced_talent_inst as TalentInstance
	if adv_inst and adv_inst.is_active and adv_inst.talent_id != "":
		var adv_td: TalentData = TalentManager.get_talent_data(adv_inst.talent_id)
		if adv_td:
			skill_names.append(adv_td.display_name)
	if skill_names.is_empty():
		stats.append("技能: 无")
	else:
		stats.append("技能: " + " / ".join(skill_names))

	_show_raw(display, type_name, desc, "", "\n".join(stats))


# ============================================================
#  show_item（v6.38：词条默认折叠，v5 连通组参数已移除）
# ============================================================
func show_item(item_id: String, affixes: Array = [], detailed: bool = false):
	_hover_ref = {"kind": "item", "id": item_id}

	var relic_data : Dictionary = RelicManager.get_relic_data(item_id)
	if not relic_data.is_empty():
		show_relic(relic_data, item_id)
		_hover_ref = {"kind": "relic", "id": item_id}
		return

	var data : ItemData = ItemManager.get_item_data(item_id)
	if not data:
		clear_zone()
		return

	if FlavorManager.is_narrative_mode():
		var flavor : String = FlavorManager.get_flavor("items", item_id)
		if flavor == "": flavor = "（暂无叙事）"
		_show_raw(data.name, "", "", flavor, "", data.icon)
		return

	var type_str = ""
	if data.quality: type_str += Style.get_quality_display_name(data.quality) + " "
	var desc = data.description if data.description else ""
	var name_color : Color = UIConst.QUALITY_COLORS.get(data.quality, Color.WHITE)

	var stats_arr : Array = []
	if data.type == "armor":
		# ★ v6.38（A1）：统一为 v6 口径——流派色 + 一句话机制，一眼看懂。
		#   移除 v5 遗留的连通组/词条列表/套装说明（与 v6 机制视图口径打架）。
		var schools : Array = []
		for tag in data.tags:
			if BuildManager.is_school(tag):
				schools.append(tag)
		if schools.size() > 0:
			var primary : String = str(schools[0])
			name_color = BuildManager.get_school_color(primary)
			var mech : String = str(BuildManager.SCHOOLS.get(primary, {}).get("mechanic", ""))
			stats_arr.append("【%s】%s" % [primary, mech])
			if schools.size() > 1:
				stats_arr.append("兼: " + "/".join(schools.slice(1)))
		else:
			stats_arr.append("无流派 · 仅属性")
		var pdef : int = int(data.get_defense_points(false))
		var mdef : int = int(data.get_defense_points(true))
		if pdef > 0 or mdef > 0:
			stats_arr.append("物防 +%d | 魔防 +%d" % [pdef, mdef])
		# ★ v7.68：部位 + 主副属性 + 三件套条件，不再展示旧「机制上限 Lv」
		var part_cn : String = str(PART_DISPLAY_NAMES.get(data.equipment_part, ""))
		if part_cn != "":
			stats_arr.append("部位: %s" % part_cn)
		var main_text : String = _format_attr_map(data.main_attr)
		if main_text != "":
			stats_arr.append("主属性: %s" % main_text)
		var sub_text : String = _format_attr_map(data.sub_attr)
		if sub_text != "":
			stats_arr.append("副属性: %s" % sub_text)
		stats_arr.append("三件套：同流派 3 件激活")
		# ★ v6.38（A3）：词条默认折叠；详细视图才展开，且隐藏 tag（tag 只用于抽取池不参与共鸣）
		if detailed and not affixes.is_empty():
			stats_arr.append("—— 词条详情 ——")
			for a in affixes:
				stats_arr.append("· " + AffixManager.format_description(a.get("id", ""), int(a.get("value", 0))))
		elif not affixes.is_empty():
			stats_arr.append("（含 %d 条词条，点击查看详细）" % affixes.size())

	_show_raw(data.name, type_str, desc, "", "\n".join(stats_arr), data.icon, name_color)


# ============================================================
#  兼容入口（v5 曾传连通组参数，v6.38 起连通组已从玩家层移除，忽略后两参）
# ============================================================
func on_button_hover_entered_with_link(item_id: String, _group_size: int, _unit_count: int, affixes: Array = []):
	show_item(item_id, affixes)


func show_relic(data: Dictionary, item_id: String = ""):
	_hover_ref = {"kind": "relic", "id": item_id}

	if FlavorManager.is_narrative_mode():
		var flavor : String = FlavorManager.get_flavor("relics", item_id)
		if flavor == "": flavor = "（暂无叙事）"
		if GameState.is_relic_refined(item_id): flavor = "★ 已精炼\n\n" + flavor
		_show_raw(data.get("name", ""), "", "", flavor, "")
		return

	var name_text : String = data.get("name", "未知遗物")
	if item_id != "" and GameState.is_relic_refined(item_id): name_text = "★ " + name_text
	var desc = data.get("description", "")
	if item_id != "" and GameState.is_relic_refined(item_id): desc += "\n（已精炼）"
	
	var icon : Texture2D = null
	var icon_data = data.get("icon", null)
	if icon_data is Texture2D:
		icon = icon_data
	elif icon_data is String and icon_data != "":
		icon = IconManager.get_icon_or_null(icon_data)
	
	_show_raw(name_text, "遗物", desc, "", "", icon, Color(1.0, 0.85, 0.3))

func show_talent(data: TalentData):
	_hover_ref = {"kind": "talent", "id": data.id}

	if FlavorManager.is_narrative_mode():
		var flavor : String = FlavorManager.get_flavor("talents", data.id)
		if flavor == "": flavor = "（暂无叙事）"
		_show_raw(data.display_name, "", "", flavor, "")
		return

	# ★ v6.24：技能名显式拼进详情首行。name_label 在部分面板下渲染为空，
	#   把名字放到必定可见的 type_str 里，保证 hover 技能词条时一眼看到词条名。
	var type_str = data.display_name + "　|　稀有度: " + data.rarity + " | 流派: " + data.school
	var stats = "积累: %d回合" % data.accumulation_threshold
	if data.is_active_skill: stats = "主动技能 | 冷却: %d" % data.skill_cooldown
	
	var compatible_units : Array = data.compatible_units if data.compatible_units != null else []
	if not compatible_units.is_empty():
		var unit_names : Array = []
		for unit_key in compatible_units: unit_names.append(UnitDataManager.get_unit_type_display_name(unit_key))
		stats += "\n可装备: " + "/".join(unit_names)
	else:
		stats += "\n可装备: 全部"

	var icon : Texture2D = TalentManager.get_talent_icon(data.id)

	_show_raw(data.display_name, type_str, data.description, "", stats, icon, Style.get_rarity_color(data.rarity))

func show_aura(aura_id: String):
	_hover_ref = {"kind": "aura", "id": aura_id}

	var ad : Dictionary = AuraManager.get_aura(aura_id)
	if ad.is_empty():
		clear_zone()
		return

	if FlavorManager.is_narrative_mode():
		var flavor : String = FlavorManager.get_flavor("auras", aura_id)
		if flavor == "": flavor = "（暂无叙事）"
		_show_raw(ad.get("name", aura_id), "", "", flavor, "")
		return

	var type_str = "光环 [" + str(ad.get("tag", "")) + "]"
	var stats = "研究时长: %d 天\n购买价: %d 魂火" % [int(ad.get("research_time", 2)), int(ad.get("buy_cost", 6))]
	
	_show_raw(ad.get("name", aura_id), type_str, ad.get("description", ""), "", stats, null, Color(0.7, 0.9, 1.0))

func _show_raw(name: String, type_str: String, desc: String, flavor: String, stats: String, icon: Texture2D = null, name_color: Color = Color.WHITE):
	if not _info_ui: return
	
	var final_desc = flavor if flavor != "" else desc
	_info_ui.show_info({
		"name": name,
		"name_color": name_color,
		"type_str": type_str,
		"desc": final_desc,
		"stats": stats,
		"icon": icon
	})

func _format_attr_map(attr_map) -> String:
	if not (attr_map is Dictionary):
		return ""
	var parts : Array = []
	for k in (attr_map as Dictionary):
		var key : String = str(k)
		var label : String = str(ATTR_DISPLAY_NAMES.get(key, key))
		parts.append("%s+%s" % [label, str((attr_map as Dictionary)[k])])
	return " / ".join(parts)


func _build_set_hint(data : ItemData) -> String:
	if data.tags.is_empty(): return ""
	var parts : Array = []
	for tag in data.tags:
		var b : Dictionary = SetBonusManager.get_bonus(tag)
		if b.is_empty(): continue
		var line : String = "【%s】%s" % [tag, b.get("description", "")]
		# v5.1：质变条件提示（2 件中含史诗及以上即可触发强化）
		var t2_desc : String = str(b.get("tier2_description", ""))
		if t2_desc != "":
			line += "\n    ★ 质变（2件含史诗+）：" + t2_desc
		parts.append(line)
	if parts.is_empty(): return ""
	return "--- 套装（同单位 2 件激活）---\n" + "\n".join(parts)

func show_in_zone(text: String):
	if _info_ui: _info_ui.show_info({"name": "", "desc": text})

func on_button_hover_entered(item_id: String): show_item(item_id)
func on_button_hover_exited(): clear_zone()
func on_talent_hover_entered(talent_id: String):
	var data = TalentManager.get_talent_data(talent_id)
	if data: show_talent(data)
func on_talent_hover_exited(): clear_zone()
func on_relic_hover_entered(relic_id: String):
	var data = RelicManager.get_relic_data(relic_id)
	if not data.is_empty(): show_relic(data, relic_id)
func on_relic_hover_exited(): clear_zone()
