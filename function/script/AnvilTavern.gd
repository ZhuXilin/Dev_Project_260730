class_name AnvilTavern
extends CanvasLayer

signal closed
# ★ v8.x：光环研究已并入遗物（aura_* 即团队遗物），子标签为「防具图鉴 / 团队遗物 / 机会遗物」。
#   TEAM_RELIC=0 保持外部 setup(0)（Camp.gd / UIComponentTestPlugin）仍落到团队遗物页。
enum Tab { TEAM_RELIC, CHANCE_RELIC, ARMOR_CODEX }

const PART_DISPLAY_NAMES : Dictionary = EquipmentConfigDetail.PART_DISPLAY_NAMES
const ARMOR_CODEX_COLS : int = 8
const AFFIX_QUALITY_ORDER : Array = ["common", "rare", "epic", "legendary"]

var _entry_tab : int = 0
var _info_panel : Control = null
var _current_hover_data : Dictionary = {} # 记录悬停数据，供右键刷新

# 记录当前悬停的类型和ID
var _hover_type : String = ""
var _hover_id : String = ""

# 防具图鉴页签
var _armor_cells : Dictionary = {}      # item_id -> Button（选中高亮用）
var _selected_armor_id : String = ""

func setup(tab: int) -> void:
	_entry_tab = tab
	if is_node_ready():
		_switch_tab(tab as Tab)

var current_tab : Tab = Tab.TEAM_RELIC

@onready var title_label : Label = $Panel/VBox/TitleBar/TitleLabel
# ★ v6.72ay：魂数量统一由 SoulDisplayManager 显示，本界面不再自带魂标签。
@onready var content_container : VBoxContainer = $Panel/VBox/ContentScroll/ContentContainer

var _sub_tab_bar : HBoxContainer = null

func _ready():
	_ensure_layout()
	_ensure_sub_tab_bar()
	MusicManager.play_anvil_tavern_music()
	_refresh_resource_label()
	_switch_tab(_entry_tab as Tab)

# ★ 支持右键切换叙事
func _input(event: InputEvent):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if _info_panel and _hover_type != "":
			Globals.toggle_info_mode()
			_refresh_info_panel()
			get_viewport().set_input_as_handled()

func _ensure_layout():
	var vbox : VBoxContainer = $Panel/VBox
	var scroll : ScrollContainer = $Panel/VBox/ContentScroll
	if not scroll or not vbox: return
	if vbox.has_node("MainHBox"): return
	
	# 防止子节点过宽把父容器撑爆
	vbox.clip_contents = true
	# 增加一点全局间距
	vbox.add_theme_constant_override("separation", 8)
	
	var hbox := HBoxContainer.new()
	hbox.name = "MainHBox"
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 6)
	
	vbox.remove_child(scroll)
	
	hbox.add_child(scroll)
	
	# 中间列表自适应，禁止横向滚动
	scroll.custom_minimum_size = Vector2.ZERO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL 
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED 
	
	# 右侧信息面板
	var info_scene = load("res://content/scenes/ui/components/ItemInfoPanel.tscn")
	if info_scene:
		_info_panel = info_scene.instantiate()
		_info_panel.custom_minimum_size = Vector2(110, 0)
		_info_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
		_info_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		hbox.add_child(_info_panel)
		if _info_panel.has_method("clear_info"):
			_info_panel.clear_info()
	
	vbox.add_child(hbox)
	
	# ★ 核心修复：精准获取 BackButton 的索引，把 hbox 插在它前面
	var back_btn = vbox.get_node_or_null("BackButton")
	if back_btn:
		vbox.move_child(hbox, back_btn.get_index())
		# 让返回按钮沉底；尺寸统一由场景里的 64×24 决定，代码不再覆盖
		back_btn.size_flags_vertical = Control.SIZE_SHRINK_END
	else:
		vbox.move_child(hbox, 2) # 兜底

func _ensure_sub_tab_bar():
	if _sub_tab_bar and is_instance_valid(_sub_tab_bar): return
	_sub_tab_bar = HBoxContainer.new()
	_sub_tab_bar.name = "SubTabBar"
	_sub_tab_bar.add_theme_constant_override("separation", 4)
	var vbox : VBoxContainer = $Panel/VBox
	vbox.add_child(_sub_tab_bar)
	# 确保它永远在 TitleBar 下方（索引 1 的位置）
	vbox.move_child(_sub_tab_bar, 1)

func _clear_sub_tab_bar():
	if not _sub_tab_bar: return
	for child in _sub_tab_bar.get_children():
		_sub_tab_bar.remove_child(child)
		child.queue_free()

func _refresh_resource_label():
	# ★ v6.72ay：魂数量由 SoulDisplayManager 统一显示，这里不再维护本地标签。
	pass

func _switch_tab(tab: Tab):
	if tab != Tab.TEAM_RELIC and tab != Tab.CHANCE_RELIC and tab != Tab.ARMOR_CODEX:
		tab = Tab.TEAM_RELIC
	current_tab = tab
	_clear_content()
	_clear_sub_tab_bar()

	# ★ v6.72ax：抬头固定为「灰烬铁匠」，子标签（防具图鉴/团队遗物/机会遗物）由下方按钮体现，
	#   标题不再拼接 "灰烬铁匠 · XXX"，并在场景里居中对齐。
	title_label.text = "灰烬铁匠"

	# ★ v8.x：防具图鉴作为最左侧页签按钮（点击后才显示，不再常驻左侧列）
	_add_sub_tab_button("防具图鉴", Tab.ARMOR_CODEX, tab)
	_add_sub_tab_button("团队遗物", Tab.TEAM_RELIC, tab)
	_add_sub_tab_button("机会遗物", Tab.CHANCE_RELIC, tab)

	if tab == Tab.ARMOR_CODEX:
		_build_armor_codex()
	elif tab == Tab.TEAM_RELIC:
		_build_relic_refine_list(false)
	else:
		_build_relic_refine_list(true)

func _add_sub_tab_button(text: String, target: Tab, current: Tab):
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
	UIConst.style_button(btn)
	btn.modulate = Color.WHITE if target == current else Color(0.5, 0.5, 0.5, 1)
	btn.pressed.connect(func(): _switch_tab(target))
	_sub_tab_bar.add_child(btn)

# ============================================================
#  防具图鉴页签（全部已解锁防具；点击「防具图鉴」页签后才显示）
# ============================================================
func _build_armor_codex():
	var armors : Array = ItemManager.get_armors()

	var tip := Label.new()
	tip.text = "防具图鉴 %d 件 · 悬停/点击查看数值与可能词条" % armors.size()
	tip.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	tip.modulate = Color(0.65, 0.65, 0.65)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content_container.add_child(tip)

	if armors.is_empty():
		var hint := Label.new()
		hint.text = "（暂无已解锁防具）"
		hint.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
		hint.modulate = Color(0.6, 0.6, 0.6)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		content_container.add_child(hint)
		return

	var grid := GridContainer.new()
	grid.name = "ArmorGrid"
	grid.columns = ARMOR_CODEX_COLS
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content_container.add_child(grid)

	_armor_cells.clear()
	for data in armors:
		if data == null: continue
		grid.add_child(_make_armor_cell(data))

	# 默认展示上次选中（或第一件）防具的详情
	var focus_id : String = _selected_armor_id
	if focus_id == "" or not _armor_cells.has(focus_id):
		focus_id = str(armors[0].id)
	if _armor_cells.has(focus_id):
		if _selected_armor_id == "":
			_set_selected_armor(focus_id)
		_on_armor_hover_entered(focus_id)

func _make_armor_cell(data: ItemData) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(20, 20)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.clip_contents = false
	var empty_sb := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(st, empty_sb)

	# 流派色垫底 + 图标（与装备界面防具槽 _draw_build_tag_backdrop 同口径）
	var backdrop := ColorRect.new()
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.color = UIConst.NO_TAG_COLOR
	if not data.tags.is_empty():
		backdrop.color = BuildManager.get_school_color(str(data.tags[0]))
	backdrop.set_anchors_preset(Control.PRESET_CENTER)
	backdrop.offset_left = -10
	backdrop.offset_right = 10
	backdrop.offset_top = -10
	backdrop.offset_bottom = 10
	btn.add_child(backdrop)

	if data.icon:
		var icon_rect := TextureRect.new()
		icon_rect.texture = data.icon
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_SCALE
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.set_anchors_preset(Control.PRESET_CENTER)
		icon_rect.offset_left = -10
		icon_rect.offset_right = 10
		icon_rect.offset_top = -10
		icon_rect.offset_bottom = 10
		btn.add_child(icon_rect)

	var iid : String = data.id
	btn.mouse_entered.connect(_on_armor_hover_entered.bind(iid))
	btn.pressed.connect(_on_armor_pressed.bind(iid))
	_armor_cells[iid] = btn
	return btn

func _on_armor_hover_entered(item_id: String):
	_hover_type = "armor"
	_hover_id = item_id
	_current_hover_data = {"item_id": item_id}
	_refresh_info_panel()

func _on_armor_pressed(item_id: String):
	_set_selected_armor(item_id)
	_on_armor_hover_entered(item_id)

func _set_selected_armor(item_id: String):
	_selected_armor_id = item_id
	for iid in _armor_cells:
		var btn = _armor_cells[iid]
		if btn != null and is_instance_valid(btn):
			btn.modulate = Color(1.35, 1.35, 1.35, 1.0) if str(iid) == item_id else Color.WHITE

# ============================================================
#  信息面板与右键处理
# ============================================================
func _on_info_hover_exit():
	_hover_type = ""
	_hover_id = ""
	if _info_panel and _info_panel.has_method("clear_info"): _info_panel.clear_info()


func _refresh_info_panel():
	if not _info_panel or _hover_type == "": return

	var is_narrative = FlavorManager.is_narrative_mode()

	if _hover_type == "armor":
		_show_armor_info(str(_current_hover_data.get("item_id", "")))
	elif _hover_type == "relic":
		var rid : String = _current_hover_data.get("rid", "")
		var is_refined : bool = _current_hover_data.get("is_refined", false)
		var rd : Dictionary = RelicManager.get_relic_data(rid)
		if rd.is_empty(): return
		if is_narrative:
			var flavor = FlavorManager.get_flavor("relics", rid)
			_info_panel.show_info({"name": rd.get("name", rid), "desc": flavor, "icon": rd.get("icon")})
			return
		var desc : String = rd.get("description", "")
		var refined_desc : String = str(rd.get("refined_description", ""))
		if is_refined:
			desc += ("\n\n★ 已精炼：" + refined_desc) if refined_desc != "" else "\n\n★ 已精炼强化"
		elif refined_desc != "":
			# ★ v8.x：未精炼时预览精炼后的升级内容
			desc += "\n\n☆ 精炼后：" + refined_desc
		if not bool(_current_hover_data.get("available", true)):
			desc += "\n\n（未解锁：在魂栈购买后解锁并可精炼）"
		var type_str : String = "机会遗物（老虎机）" if bool(rd.get("slot_machine", false)) else "团队遗物"
		_info_panel.show_info({
			"name": rd.get("name", rid), "name_color": Color(1.0, 0.85, 0.3),
			"type_str": type_str, "desc": desc, "icon": rd.get("icon")
		})

# ============================================================
#  防具图鉴详情：数值 + 可能词条
# ============================================================
func _show_armor_info(item_id: String):
	var data : ItemData = ItemManager.get_item_data(item_id)
	if data == null: return
	if FlavorManager.is_narrative_mode():
		var flavor : String = FlavorManager.get_flavor("items", item_id)
		if flavor == "": flavor = "（暂无叙事）"
		_info_panel.show_info({"name": data.name, "desc": flavor, "icon": data.icon})
		return

	var name_color : Color = Color.WHITE
	var type_str : String = "防具"
	var stats_arr : Array = []
	var schools : Array = []
	for tag in data.tags:
		if BuildManager.is_school(tag):
			schools.append(tag)
	if not schools.is_empty():
		var primary : String = str(schools[0])
		name_color = BuildManager.get_school_color(primary)
		type_str = "防具 · %s流派" % primary
		var mech : String = str(BuildManager.SCHOOLS.get(primary, {}).get("mechanic", ""))
		stats_arr.append("【%s】%s" % [primary, mech])
		if schools.size() > 1:
			stats_arr.append("兼: " + "/".join(schools.slice(1)))
	else:
		stats_arr.append("无流派 · 仅属性")

	var part_cn : String = str(PART_DISPLAY_NAMES.get(data.equipment_part, ""))
	if part_cn != "":
		stats_arr.append("部位: %s" % part_cn)

	var pdef : int = int(data.get_defense_points(false))
	var mdef : int = int(data.get_defense_points(true))
	if pdef > 0 or mdef > 0:
		stats_arr.append("物防 +%d | 魔防 +%d" % [pdef, mdef])
	var attrs_text : String = _format_attr_map(data.attrs)
	if attrs_text != "":
		stats_arr.append("属性: %s" % attrs_text)
	stats_arr.append("三件套：同流派 3 件激活")
	var set_hint : String = _build_armor_set_hint(data)
	if set_hint != "":
		stats_arr.append(set_hint)

	var pool : Array = AffixManager.get_affix_ids_for_tags(data.tags)
	if not pool.is_empty():
		stats_arr.append("—— 可能词条（数值按 普通/稀有/史诗/传说）——")
		for aid in pool:
			stats_arr.append(_format_affix_pool_line(str(aid)))

	_info_panel.show_info({
		"name": data.name, "name_color": name_color, "type_str": type_str,
		"desc": "", "stats": "\n".join(stats_arr), "icon": data.icon
	})

func _format_attr_map(attr_map) -> String:
	if not (attr_map is Dictionary):
		return ""
	var parts : Array = []
	for k in (attr_map as Dictionary):
		var key : String = str(k)
		var label : String = str(UIConst.ATTR_LABELS.get(key, key))
		# 防具属性可正可负（有增益也有减益），负数显示为「-N」
		var v : int = int((attr_map as Dictionary)[k])
		if v >= 0:
			parts.append("%s+%d" % [label, v])
		else:
			parts.append("%s-%d" % [label, absi(v)])
	return " / ".join(parts)

## 套装/三件套提示（与 EquipmentConfigDetail._build_set_hint 的静态部分同口径，无单位上下文）
func _build_armor_set_hint(data: ItemData) -> String:
	if data.tags.is_empty(): return ""
	var parts : Array = []
	for tag in data.tags:
		var b : Dictionary = SetBonusManager.get_bonus(tag)
		if not b.is_empty():
			var line : String = "【%s】%s" % [tag, b.get("description", "")]
			var t2_desc : String = str(b.get("tier2_description", ""))
			if t2_desc != "":
				line += "\n    ★ 质变（3件含史诗+）：" + t2_desc
			parts.append(line)
		var ss : Dictionary = SetBonusManager.get_school_set_by_school(str(tag))
		if not ss.is_empty():
			var line2 : String = "◆ 三件套【%s】%s" % [str(ss.get("name", "")), str(ss.get("description", ""))]
			var limit_txt : String = str(ss.get("limit", ""))
			if limit_txt != "":
				line2 += "（%s）" % limit_txt
			parts.append(line2)
	if parts.is_empty(): return ""
	return "--- 套装（同单位 3 件激活）---\n" + "\n".join(parts)

## 可能词条展示行：数值按 普通/稀有/史诗/传说 四档并列（{v} 直接展开成 5/7/9/11）
func _format_affix_pool_line(aid: String) -> String:
	var d : Dictionary = AffixManager.get_affix(aid)
	if d.is_empty(): return ""
	var qv : Dictionary = d.get("quality_values", {})
	var vals : Array = []
	for q in AFFIX_QUALITY_ORDER:
		vals.append(str(int(qv.get(q, 0))))
	var range_txt : String = "/".join(vals)
	var tmpl : String = str(d.get("description", ""))
	var body : String = tmpl.replace("{v}", range_txt) if tmpl.contains("{v}") else "%s [%s]" % [tmpl, range_txt]
	return "· %s：%s" % [str(d.get("name", aid)), body]

func _clear_content():
	_hover_type = ""
	_armor_cells.clear()
	if _info_panel and _info_panel.has_method("clear_info"): _info_panel.clear_info()
	for child in content_container.get_children():
		content_container.remove_child(child)
		child.queue_free()

func _on_back_pressed():
	if MusicManager.config and MusicManager.config.camp_music: MusicManager.play_music(MusicManager.config.camp_music)
	closed.emit()
	queue_free()

# ============================================================
#  遗物列表（团队遗物 / 机会遗物共用）
# ============================================================
## ★ v8.x：机会遗物（老虎机遗物）是否可用——已解锁，或当前已装备在老虎机槽/团队槽里
func _is_slot_relic_available(rid: String) -> bool:
	if RelicManager.is_relic_unlocked(rid):
		return true
	for r in GameState.get_roll_relic_instances():
		if r is ItemInstance and str(r.item_id) == rid:
			return true
	for r in GameState.get_relics_from_passives():
		if r is ItemInstance and str(r.item_id) == rid:
			return true
	return false

func _build_relic_refine_list(only_chance: bool):
	var ids : Array = []
	if only_chance:
		# ★ v8.x：机会遗物列出全部老虎机遗物（已解锁/已持有可精炼，未解锁置灰显示「未解锁」）
		for rid in RelicManager.get_all_relic_ids():
			var rd : Dictionary = RelicManager.get_relic_data(str(rid))
			if rd.is_empty(): continue
			if bool(rd.get("slot_machine", false)):
				ids.append(str(rid))
	else:
		for rid in RelicManager.get_unlocked_relics():
			var rd2 : Dictionary = RelicManager.get_relic_data(rid)
			if rd2.is_empty(): continue
			if not bool(rd2.get("slot_machine", false)):
				ids.append(rid)

	var tip := Label.new()
	tip.text = ("机会遗物（老虎机）· 精炼 150 魂 / 件，跨局永久（魂栈购买后解锁）" if only_chance
		else "团队遗物（含原光环）· 精炼 150 魂 / 件，跨局永久")
	tip.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	tip.modulate = Color(0.65, 0.65, 0.65)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content_container.add_child(tip)

	if ids.is_empty():
		var hint := Label.new()
		hint.text = "（暂无机会遗物）" if only_chance else "（暂无可精炼遗物）"
		hint.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
		hint.modulate = Color(0.6, 0.6, 0.6)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		content_container.add_child(hint)
		return

	var first_rid : String = ""
	var first_refined : bool = false
	var first_available : bool = true

	for rid in ids:
		var rd : Dictionary = RelicManager.get_relic_data(rid)
		if rd.is_empty(): continue

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.custom_minimum_size = Vector2(0, 20)

		var is_refined : bool = GameState.is_relic_refined(rid)
		var available : bool = (not only_chance) or _is_slot_relic_available(str(rid))
		if first_rid == "":
			first_rid = rid
			first_refined = is_refined
			first_available = available

		var icon_wrap := Control.new()
		icon_wrap.custom_minimum_size = Vector2(20, 20)
		icon_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var icon_rect = TextureRect.new()
		if rd.get("icon") is Texture2D: icon_rect.texture = rd.get("icon")
		icon_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not available: icon_rect.modulate = Color(0.45, 0.45, 0.45, 1)
		icon_wrap.add_child(icon_rect)
		icon_wrap.mouse_entered.connect(_on_relic_hover_entered.bind(rid, is_refined, available))
		icon_wrap.mouse_exited.connect(_on_info_hover_exit)
		row.add_child(icon_wrap)

		var name_lb := Label.new()
		name_lb.text = ("★ " if is_refined else "") + rd.get("name", rid)
		name_lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
		name_lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_lb.clip_text = true
		if not available: name_lb.modulate = Color(0.55, 0.55, 0.55, 1)
		name_lb.mouse_filter = Control.MOUSE_FILTER_PASS
		name_lb.mouse_entered.connect(_on_relic_hover_entered.bind(rid, is_refined, available))
		name_lb.mouse_exited.connect(_on_info_hover_exit)
		row.add_child(name_lb)

		if not available:
			var tag_locked := Label.new()
			tag_locked.text = "未解锁"
			tag_locked.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
			tag_locked.modulate = Color(0.55, 0.55, 0.55, 1)
			tag_locked.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(tag_locked)
		elif is_refined:
			var tag := Label.new()
			tag.text = "已精炼"
			tag.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
			tag.modulate = Color(0.7, 1.0, 0.7)
			tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(tag)
		else:
			var btn := Button.new()
			btn.text = "精炼(%d)" % GameState.REFINE_COST
			btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
			UIConst.style_button(btn)
			btn.custom_minimum_size = Vector2(56, 16)
			btn.size_flags_horizontal = Control.SIZE_SHRINK_END
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var can_afford := GameState.soul >= GameState.REFINE_COST
			btn.disabled = not can_afford
			if can_afford:
				btn.pressed.connect(_on_refine_relic_pressed.bind(rid))
			row.add_child(btn)

		content_container.add_child(row)

	if first_rid != "":
		_on_relic_hover_entered(first_rid, first_refined, first_available)

func _on_relic_hover_entered(rid: String, is_refined: bool, available: bool = true):
	_hover_type = "relic"
	_hover_id = rid
	_current_hover_data = {"rid": rid, "is_refined": is_refined, "available": available}
	_refresh_info_panel()


func _on_refine_relic_pressed(rid: String):
	if GameState.refine_relic(rid):
		_refresh_resource_label()
		_switch_tab(current_tab)
		_on_relic_hover_entered(rid, true)
		SoundManager.play_select_sound()
