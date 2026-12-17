class_name EquipmentConfigDetail
extends RefCounted

const Style = preload("res://function/script/equipmentconfig/EquipmentConfigStyle.gd")

## ★ v8.x：属性中文名统一到 UIConst.ATTR_LABELS，本地只留别名，不再维护第二份
const ATTR_DISPLAY_NAMES : Dictionary = UIConst.ATTR_LABELS

## ★ v7.68：防具部位化展示名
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
		"item":
			show_item(id, _hover_ref.get("affixes", []), false, _hover_ref.get("unit", null))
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
	
	var stats : Array = []

	# ★ v7.91：汇总已穿防具的物防/魔防点数（与防具面板同一口径：get_defense_points）。
	var pdef_total : float = 0.0
	var mdef_total : float = 0.0
	for slot_v in unit.armor_slots:
		if slot_v == null: continue
		var d : ItemData = ItemManager.get_item_data(str(slot_v.item_id))
		if d == null: continue
		pdef_total += d.get_defense_points(false)
		mdef_total += d.get_defense_points(true)

	# ★ v6.58：等级与经验进度（当前/最大 LV + 当前经验/所需经验）
	if unit.level >= BuildManager.LEVEL_CAP:
		stats.append("等级: Lv%d/%d  MAX" % [unit.level, BuildManager.LEVEL_CAP])
	else:
		stats.append("等级: Lv%d/%d  经验%d/%d" % [
			unit.level, BuildManager.LEVEL_CAP, unit.experience,
			BuildManager.exp_to_next_level(unit.level)])

	# ★ v8.x：与战场单位信息面板**逐行对齐**（顺序 + 标签 + 口径都一致），
	#   玩家在装备界面和战场看到的是同一份数据，不会因为换界面而数字变样。
	#   战场面板顺序：HP → 物减/魔减 → 攻击 → 攻击范围 → 四维 → 移动 → 武器。
	stats.append("HP: %d" % int(unit.get_effective_attr("max_hp")))

	# 常驻减伤（初始技能自带物减/魔减、防具词条、守护自身减伤等），
	# 与战场信息面板同口径取 CombatManager 唯一入口。修女的「群体治愈」自带魔减 20% 在这里可见。
	var red_p : float = float(CombatManager.calculate_reduction(unit, false).get("total", 0.0))
	var red_m : float = float(CombatManager.calculate_reduction(unit, true).get("total", 0.0))
	if red_p > 0.001 or red_m > 0.001:
		stats.append("物减: %d%%  魔减: %d%%" % [int(red_p * 100.0), int(red_m * 100.0)])

	# ★ v8.x：「攻击 N」= 攻击属性 1:1 派生（物理=力量，魔法/治疗=智力），不再叫"派生攻击"。
	#   这里用 compute_attack() 而非 get_current_attack_base()——装备界面是纯数据预览，
	#   不叠战斗中的 buff/光环，战场上那些临时加成不该出现在这里。
	stats.append("攻击: %d" % int(unit.compute_attack()))
	stats.append("攻击范围: %d-%d" % [unit.min_attack_range, unit.attack_range])

	# 四维只给「基础(含升级/转职) + 防具/遗物」的**一段总和**，不再用 6+1 这种拆解写法。
	stats.append("力量: %d" % int(unit.get_effective_attr("strength")))
	stats.append("敏捷: %d" % int(unit.get_effective_attr("dexterity")))
	stats.append("智力: %d" % int(unit.get_effective_attr("intelligence")))
	stats.append("信仰: %d" % int(unit.get_effective_attr("faith")))
	stats.append("移动: %d" % int(unit.get_effective_attr("move_range")))

	# ★ v7.91：物防/魔防点数（与防具面板同口径），没有防具时不显示。
	if pdef_total > 0 or mdef_total > 0:
		stats.append("物防: +%d  魔防: +%d" % [int(pdef_total), int(mdef_total)])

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
## ★ v8.x：unit 非空（悬停已装备防具时传入该单位）→ 词条与套装数值按该单位属性换算并写出依赖关系
func show_item(item_id: String, affixes: Array = [], _detailed: bool = false, unit = null):
	_hover_ref = {"kind": "item", "id": item_id, "affixes": affixes, "unit": unit}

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
		# ★ v7.89：防具 description 是旧格式（"靴子，物防+4 魔防+3，dexterity+1, max_hp+2"），
		#   与下方结构化 stats（物防/属性）完全重复且夹带英文键名——防具不再显示它。
		desc = ""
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
		# ★ v7.68：部位 + 属性 + 三件套条件，不再展示旧「机制上限 Lv」
		var part_cn : String = str(PART_DISPLAY_NAMES.get(data.equipment_part, ""))
		if part_cn != "":
			stats_arr.append("部位: %s" % part_cn)
		# ★ v7.90：不再区分主/副属性，统一为「属性」一行（attrs 可含任意数量属性）。
		var attrs_text : String = _format_attr_map(data.attrs)
		if attrs_text != "":
			stats_arr.append("属性: %s" % attrs_text)
		stats_arr.append("流派激活：同流派词条 ≥2 条激活（每条词条自带独立倍率），3 件触发三件套")
		var set_hint : String = _build_set_hint(data, unit)
		if set_hint != "":
			stats_arr.append(set_hint)
		# ★ v7.91：词条直接展开显示（不再折叠成「点击查看详细」）——
		#   hover 时已装备防具会把实例词条传进来，玩家应能一眼看到实际数值。
		#   _detailed 参数保留兼容旧调用（下划线前缀表未使用），但不再影响展示。
		# ★ v8.x：带单位上下文时写出「词条名：描述（依赖属性 属性值：换算）」，实际生效值直接可见。
		if not affixes.is_empty():
			stats_arr.append("—— 词条 ——")
			for a in affixes:
				if not (a is Dictionary):
					continue
				stats_arr.append("· %s" % AffixManager.format_affix_line(a as Dictionary, unit))

	_show_raw(data.name, type_str, desc, "", "\n".join(stats_arr), data.icon, name_color)


# ============================================================
#  兼容入口（v5 曾传连通组参数，v6.38 起连通组已从玩家层移除，忽略后两参）
# ============================================================
func on_button_hover_entered_with_link(item_id: String, _group_size: int, _unit_count: int, affixes: Array = [], unit = null):
	show_item(item_id, affixes, false, unit)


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
		# ★ v8.x：防具属性可正可负（有增益也有减益），负数显示为「-N」
		var v : int = int((attr_map as Dictionary)[k])
		if v >= 0:
			parts.append("%s+%d" % [label, v])
		else:
			parts.append("%s-%d" % [label, absi(v)])
	return " / ".join(parts)


## ★ v8.x：unit 非空时在套装行末尾注明「当前属性 → 数值倍率」，玩家一眼看出哪些生效/生效多少
func _build_set_hint(data : ItemData, unit = null) -> String:
	if data.tags.is_empty(): return ""
	var parts : Array = []
	for tag in data.tags:
		var b : Dictionary = SetBonusManager.get_bonus(tag)
		if not b.is_empty():
			var line : String = "【%s】%s" % [tag, b.get("description", "")]
			line += _set_scale_note(str(tag), unit)
			# ★ v8.x：质变条件提示（3 件中含史诗及以上即可触发强化）
			var t2_desc : String = str(b.get("tier2_description", ""))
			if t2_desc != "":
				line += "\n    ★ 质变（3件含史诗+）：" + t2_desc
			parts.append(line)
		# ★ v8.x：三件套行为型词条（同流派 3 件激活）——名称 + 描述 + 限制
		var ss : Dictionary = SetBonusManager.get_school_set_by_school(str(tag))
		if not ss.is_empty():
			var line2 : String = "◆ 三件套【%s】%s" % [str(ss.get("name", "")), str(ss.get("description", ""))]
			var limit_txt : String = str(ss.get("limit", ""))
			if limit_txt != "":
				line2 += "（%s）" % limit_txt
			# ★ v8.x：只有带「比例型」数值的三件套（血契/处刑/壁垒）才受属性缩放，才标依赖备注
			for k in SetBonusManager.SCALED_SCHOOL_SET_KEYS:
				if ss.has(k):
					line2 += _set_scale_note(str(tag), unit)
					break
			parts.append(line2)
	if parts.is_empty(): return ""
	return "--- 套装（同单位 3 件激活；每条词条各自独立倍率，三件套按流派词条均倍率缩放）---\n" + "\n".join(parts)


## ★ v8.x：套装数值的依赖属性备注——「（当前信仰 5 → 数值 ×0.5）」
func _set_scale_note(school : String, unit) -> String:
	if unit == null:
		return ""
	var attr : String = SetBonusManager.get_school_attr(school)
	if attr == "":
		return ""
	var ud : UnitData = BuildManager._unit_data_of(unit)
	if ud == null:
		return ""
	var attr_val : int = ud.get_effective_attr(attr)
	var attr_cn : String = str(ATTR_DISPLAY_NAMES.get(attr, attr))
	return "（当前%s %d → 数值 ×%.1f）" % [attr_cn, attr_val, float(attr_val) / 10.0]

func show_in_zone(text: String):
	if _info_ui: _info_ui.show_info({"name": "", "desc": text})


## ★ v8.x（第20条）：左侧信息面板显示「已激活流派」详情（由装备配置单位头顶标签悬停触发）。
##   精简版：名称 = 流派 · 已激活；描述 = 流派机制一句话；数值区逐条列出该流派词条各自倍率 + 均倍率 + 三件套进度。
func show_activated_school(unit : UnitData, school : String) -> void:
	var n : int = BuildManager.get_school_affix_count(unit, school)
	var col : Color = BuildManager.get_school_color(school)
	var mech : String = BuildManager.get_school_mechanic(school)
	var stats : Array = []
	stats.append("%d 件 · 已激活" % n)
	for e in BuildManager.get_school_affix_entries(unit, school):
		var m : float = float(e.get("mult", 1.0))
		var m_txt : String = "1.0" if m <= 1.0 else BuildManager.fmt_multiplier(m)
		stats.append("· %s  ［%s ×%s］" % [str(e.get("name", e.get("id", ""))), str(e.get("tier_name", "普通")), m_txt])
	stats.append("词条均倍率 ×%s（三件套按此缩放）" % BuildManager.fmt_multiplier(BuildManager.get_school_avg_multiplier(unit, school)))
	if n >= 3:
		var ss : Dictionary = SetBonusManager.get_school_set_by_school(school)
		if not ss.is_empty():
			stats.append("三件套：%s" % str(ss.get("name", "")))
	else:
		stats.append("再叠 %d 件触发三件套" % (3 - n))
	_show_raw("%s · 已激活" % school, "", mech, "", "\n".join(stats), null, col)


## ★ v8.x（第20条）：悬停「未激活流派」标签时左侧信息面板的说明（只保留第一句）。
func show_no_activated_school(_unit : UnitData) -> void:
	_show_raw("未激活流派", "", "同流派词条 ≥2 条激活", "", "", null, Color(0.7, 0.7, 0.74))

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
