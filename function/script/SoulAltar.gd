extends CanvasLayer

signal closed

enum Tab { SOUL_FIRE, ATTR_CAP, UNIT_UNLOCK }

const ATTR_CAP_COSTS : Array[int] = [20, 50, 120, 250, 500]

var _current_tab : Tab = Tab.SOUL_FIRE
var _current_unit_type : String = ""
var unit_unlock_tab_btn : Button = null

var _unit_info_panel : Control = null

var _hover_type : String = ""
var _hover_id : String = ""

@onready var soul_label : Label = $Panel/VBox/TitleBar/SoulLabel
@onready var soul_fire_tab_btn : Button = $Panel/VBox/TabBar/SoulFireTabBtn
@onready var attr_cap_tab_btn : Button = $Panel/VBox/TabBar/AttrCapTabBtn
@onready var left_title : Label = $Panel/VBox/MainHBox/LeftColumn/LeftTitle
@onready var unit_list : VBoxContainer = $Panel/VBox/MainHBox/LeftColumn/UnitListScroll/UnitList
@onready var unit_sprite : AnimatedSprite2D = $Panel/VBox/MainHBox/InfoPanel/UnitHeader/SpriteContainer/UnitSprite
@onready var unit_name_label : Label = $Panel/VBox/MainHBox/InfoPanel/UnitHeader/HeaderInfo/UnitNameLabel
@onready var unit_desc_label : Label = $Panel/VBox/MainHBox/InfoPanel/UnitHeader/HeaderInfo/UnitDescLabel
@onready var attr_container : VBoxContainer = $Panel/VBox/MainHBox/InfoPanel/AttrScroll/AttrContainer
@onready var hint_label : Label = $Panel/VBox/MainHBox/InfoPanel/BottomBar/HintLabel

func _ready():
	MusicManager.play_soul_altar_music()
	if soul_fire_tab_btn: soul_fire_tab_btn.text = "魂火"
	if attr_cap_tab_btn: attr_cap_tab_btn.text = "属性上限"
	if hint_label: hint_label.visible = false

	var scroll = get_node_or_null("Panel/VBox/MainHBox/InfoPanel/AttrScroll")
	if scroll and scroll is ScrollContainer:
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER

	if soul_fire_tab_btn and not soul_fire_tab_btn.pressed.is_connected(_on_soul_fire_tab_pressed):
		soul_fire_tab_btn.pressed.connect(_on_soul_fire_tab_pressed)
	if attr_cap_tab_btn and not attr_cap_tab_btn.pressed.is_connected(_on_attr_cap_tab_pressed):
		attr_cap_tab_btn.pressed.connect(_on_attr_cap_tab_pressed)

	var tab_bar : HBoxContainer = $Panel/VBox/TabBar
	if tab_bar:
		tab_bar.offset_right = -140
		tab_bar.alignment = BoxContainer.ALIGNMENT_BEGIN
		tab_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		
		unit_unlock_tab_btn = Button.new()
		unit_unlock_tab_btn.text = "唤醒残魂"
		unit_unlock_tab_btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)   # ★ v6.72 统一按钮字号
		UIConst.style_button(unit_unlock_tab_btn)
		tab_bar.add_child(unit_unlock_tab_btn)
		unit_unlock_tab_btn.pressed.connect(_on_unit_unlock_tab_pressed)
		
		for child in tab_bar.get_children():
			if child is Button:
				child.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
				child.custom_minimum_size = Vector2(58, 20)

	var title_bar = $Panel/VBox/TitleBar
	if title_bar and soul_label:
		title_bar.remove_child(soul_label)
		var new_soul_label = Label.new()
		new_soul_label.name = "CenterSoulLabel"
		new_soul_label.text = "魂: 0"
		new_soul_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		new_soul_label.add_theme_font_size_override("font_size", 9)
		new_soul_label.modulate = Color(0.9, 0.8, 0.6)
		
		var main_vbox = $Panel/VBox
		main_vbox.add_child(new_soul_label)
		var tab_bar_node = $Panel/VBox/TabBar
		if tab_bar_node:
			main_vbox.move_child(new_soul_label, tab_bar_node.get_index() + 1)
		
		soul_label.queue_free()
		soul_label = new_soul_label

	# 残魂信息区整体居中：图标 + 名称/描述作为一组居中，文字也居中
	var unit_header : HBoxContainer = get_node_or_null("Panel/VBox/MainHBox/InfoPanel/UnitHeader")
	if unit_header:
		unit_header.alignment = BoxContainer.ALIGNMENT_CENTER
		var spr := unit_header.get_node_or_null("SpriteContainer")
		if spr: spr.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		# HeaderInfo 原本 FILL 撑满会把图标顶到最左，改 SHRINK_CENTER 让整组真正居中
		var hi := unit_header.get_node_or_null("HeaderInfo")
		if hi:
			hi.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			hi.custom_minimum_size.x = 90.0  # 防止 autowrap 描述收得过窄
	if unit_name_label: unit_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if unit_desc_label: 
		unit_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		unit_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_ensure_layout()
	_refresh_soul()
	_switch_tab(Tab.SOUL_FIRE)


func _ensure_layout():
	var info_scene = load("res://content/scenes/ui/components/UnitInfoPanel.tscn")
	if info_scene and not _unit_info_panel:
		_unit_info_panel = info_scene.instantiate()
		_unit_info_panel.name = "RightUnitInfo"
		
		_unit_info_panel.anchor_left = 1.0
		_unit_info_panel.anchor_right = 1.0
		_unit_info_panel.anchor_top = 0.5
		_unit_info_panel.anchor_bottom = 0.5
		_unit_info_panel.offset_left = -114.0
		_unit_info_panel.offset_right = -8.0
		# ★ 顶部按截图红框对齐：面板顶部落在游戏坐标 y≈26（原 y≈17，偏高）
		# 底部保持 y≈222 不变，故高度收紧为 196
		_unit_info_panel.offset_top = -94.0
		_unit_info_panel.offset_bottom = 102.0
		# 覆盖模板的 104x224 最小尺寸，否则 PanelContainer 会把高度撑回去
		_unit_info_panel.custom_minimum_size = Vector2(106, 196)
		_unit_info_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_unit_info_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		
		_unit_info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_unit_info_panel.z_index = 100 
		$Panel.add_child(_unit_info_panel)
		_unit_info_panel.visible = false 
		if _unit_info_panel.has_method("clear_info"): _unit_info_panel.clear_info()


func _on_icon_hover_entered(unit_id: String, _info_panel: Control):
	_hover_type = "unit"
	_hover_id = unit_id
	_refresh_info_panel()

func _on_icon_hover_exited(_info_panel: Control):
	# ★ 修改：鼠标移开后，右侧面板恢复为当前选中的单位
	if _current_unit_type != "":
		_hover_type = "unit"
		_hover_id = _current_unit_type
		_refresh_info_panel()

func _input(event: InputEvent):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if _hover_type != "":
			Globals.toggle_info_mode()
			_refresh_info_panel()
			get_viewport().set_input_as_handled()


func _refresh_info_panel():
	if _current_tab == Tab.ATTR_CAP or _current_tab == Tab.UNIT_UNLOCK:
		if not _unit_info_panel: return
		if _hover_type == "": 
			_unit_info_panel.visible = false
			return
		
		_unit_info_panel.visible = true 
		
		var u_data = UnitDataManager.get_unit_data(_hover_id)
		if u_data.is_empty(): return
		
		var is_narrative = FlavorManager.is_narrative_mode()
		var display = u_data.get("display_name", _hover_id)
		
		var avatar_id = u_data.get("avatar", "")
		var icon = IconManager.get_icon_or_null(avatar_id)
		
		if is_narrative:
			var flavor = FlavorManager.get_flavor("units", _hover_id)
			if flavor == "": flavor = "（暂无叙事）"
			_unit_info_panel.show_info({"name": display, "desc": flavor, "icon": icon})
			return
			
		# ★ 计算当前等级上限带来的属性加成
		var cur_cap : int = int(GameState.unit_level_cap.get(_hover_id, 3))
		var total_bonus : Dictionary = {}
		for lv_idx in range(cur_cap - 1):
			var attr : Dictionary = UnitDataManager.get_attr_cap_level_bonus(_hover_id, lv_idx)
			for k in attr:
				total_bonus[k] = total_bonus.get(k, 0) + int(attr[k])

		var hp_b = total_bonus.get("vitality", 0) + total_bonus.get("max_hp", 0)
		var str_b = total_bonus.get("strength", 0)
		var dex_b = total_bonus.get("dexterity", 0)
		var int_b = total_bonus.get("intelligence", 0)
		var fai_b = total_bonus.get("faith", 0)
		var mov_b = total_bonus.get("move_range", 0)

		# 封装一个格式化函数，自动带上 (+N)
		var fmt = func(base_v: int, bonus_v: int) -> String:
			if bonus_v > 0:
				return "%d (+%d)" % [base_v, bonus_v]
			elif bonus_v < 0:
				return "%d (%d)" % [base_v, bonus_v]
			return str(base_v)

		var stats = []
		stats.append("HP: %s" % fmt.call(u_data.get("max_hp", 0), hp_b))
		stats.append("力量 %s | 灵巧 %s" % [
			fmt.call(u_data.get("strength", 0), str_b), 
			fmt.call(u_data.get("dexterity", 0), dex_b)
		])
		stats.append("智力 %s | 信仰 %s" % [
			fmt.call(u_data.get("intelligence", 0), int_b), 
			fmt.call(u_data.get("faith", 0), fai_b)
		])
		stats.append("移动力: %s" % fmt.call(u_data.get("move_range", 0), mov_b))
		
		var desc = u_data.get("description", "")
		_unit_info_panel.show_info({
			"name": display, "type_str": UnitDataManager.get_unit_type_display_name(_hover_id), "desc": desc,
			"stats": "\n".join(stats), "icon": icon
		})


func _on_soul_fire_tab_pressed(): _switch_tab(Tab.SOUL_FIRE)
func _on_attr_cap_tab_pressed(): _switch_tab(Tab.ATTR_CAP)
func _on_unit_unlock_tab_pressed(): _switch_tab(Tab.UNIT_UNLOCK)

func _switch_tab(tab: Tab):
	_current_tab = tab
	
	soul_fire_tab_btn.modulate = Color.WHITE if tab == Tab.SOUL_FIRE else Color(0.5, 0.5, 0.5, 1)
	attr_cap_tab_btn.modulate = Color.WHITE if tab == Tab.ATTR_CAP else Color(0.5, 0.5, 0.5, 1)
	if unit_unlock_tab_btn:
		unit_unlock_tab_btn.modulate = Color.WHITE if tab == Tab.UNIT_UNLOCK else Color(0.5, 0.5, 0.5, 1)

	_hover_type = ""
	if _unit_info_panel: 
		_unit_info_panel.visible = false
		if _unit_info_panel.has_method("clear_info"): _unit_info_panel.clear_info()

	var info_panel = get_node_or_null("Panel/VBox/MainHBox/InfoPanel")
	if info_panel and info_panel is Control:
		info_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	if tab == Tab.SOUL_FIRE:
		left_title.text = "— 魂火 —"
		_clear_unit_list()
		_refresh_soul_fire_panel()
	elif tab == Tab.ATTR_CAP:
		left_title.text = "— 单位 —"
		_build_unit_list()
		_refresh_attr_cap_panel()
		if _current_unit_type != "": _on_unit_selected(_current_unit_type)
	else:
		left_title.text = "— 残魂 —"
		_build_locked_unit_list()
		_refresh_unit_unlock_panel()
		if _current_unit_type != "": _on_locked_unit_selected(_current_unit_type)

func _clear_unit_list():
	for c in unit_list.get_children():
		unit_list.remove_child(c); c.queue_free()


func _build_unit_list():
	for c in unit_list.get_children():
		unit_list.remove_child(c); c.queue_free()

	var all_units = UnitDataManager.get_all_unit_ids()
	for unit_type in all_units:
		if not Globals.is_unit_unlocked(unit_type): continue
		if not UnitDataManager.has_attr_cap_levels(unit_type): continue

		var hbox := HBoxContainer.new()
		hbox.custom_minimum_size = Vector2(0, 56)
		hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		var btn = UnitDataManager.create_unit_avatar_button(unit_type, Vector2(54, 54), Vector2(48, 48))
		btn.set_meta("unit_type", unit_type)
		btn.modulate = Color.WHITE if unit_type == _current_unit_type else Color(0.4, 0.4, 0.4, 1)
		
		UnitDataManager.bind_unit_icon_hover(btn, unit_type, _unit_info_panel, self, _on_unit_selected.bind(unit_type))
		
		hbox.add_child(btn)
		var spacer = Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(spacer)
		unit_list.add_child(hbox)

	if _current_unit_type == "" or not _is_unit_in_list(_current_unit_type):
		for child in unit_list.get_children():
			if child.get_child_count() > 0 and child.get_child(0) is Button:
				var ut = child.get_child(0).get_meta("unit_type", "")
				if ut != "":
					_current_unit_type = ut
					break

## ★ v6.72d：临时测试口径——所有非 Boss、非隐藏单位都作为可唤醒候选。
## 正式流程恢复时，把这里改回 initial_candidates + eligible_units 即可。
func _get_awaken_candidates() -> Array:
	var out : Array = []
	for unit_type in UnitDataManager.get_all_unit_ids():
		var data : Dictionary = UnitDataManager.get_unit_data(unit_type)
		if data.is_empty(): continue
		if bool(data.get("is_boss", false)): continue
		if bool(data.get("hidden_from_roster", false)): continue
		out.append(unit_type)
	return out


func _build_locked_unit_list():
	for c in unit_list.get_children():
		unit_list.remove_child(c); c.queue_free()

	var all_candidates : Array = _get_awaken_candidates()

	var locked : Array = []
	for unit_type in all_candidates:
		if Globals.is_unit_unlocked(unit_type): continue
		if UnitDataManager.get_unit_data(unit_type).is_empty(): continue
		locked.append(unit_type)

	if locked.is_empty():
		var lb := Label.new()
		lb.text = "（所有残魂已唤醒）"
		lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
		lb.modulate = Color(0.6, 0.6, 0.6, 1)
		unit_list.add_child(lb)
		return

	for unit_type in locked:
		var hbox := HBoxContainer.new()
		hbox.custom_minimum_size = Vector2(0, 56)
		hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		var btn = UnitDataManager.create_unit_avatar_button(unit_type, Vector2(54, 54), Vector2(48, 48))
		btn.set_meta("unit_type", unit_type)
		btn.modulate = Color.WHITE if unit_type == _current_unit_type else Color(0.4, 0.4, 0.4, 1)
		
		UnitDataManager.bind_unit_icon_hover(btn, unit_type, _unit_info_panel, self, _on_locked_unit_selected.bind(unit_type))
		
		hbox.add_child(btn)
		var spacer = Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(spacer)
		unit_list.add_child(hbox)

	if _current_unit_type == "" or Globals.is_unit_unlocked(_current_unit_type):
		if locked.size() > 0:
			_current_unit_type = locked[0]
		else:
			_current_unit_type = ""

## 中部信息区显示当前单位的 idle 动画（32×32，与出战单位选择界面同尺寸）。
## ★ 只占一个小图标位，不再用旧的 54×54 带框头像，避免挤压右侧文字。
func _update_right_panel_avatar(unit_type: String):
	var unit_header : HBoxContainer = get_node_or_null("Panel/VBox/MainHBox/InfoPanel/UnitHeader")
	var sprite_container = get_node_or_null("Panel/VBox/MainHBox/InfoPanel/UnitHeader/SpriteContainer")
	if not unit_header: return

	# 清理旧的 idle 图标（UnitHeader 与 SpriteContainer 都清，保留 UnitSprite 节点本身）
	for parent_node in [unit_header, sprite_container]:
		if parent_node == null: continue
		for c in parent_node.get_children():
			if c.name == "IdleDisplay":
				parent_node.remove_child(c)
				c.queue_free()
	unit_sprite.visible = false
	# SpriteContainer 原本用 PRESET_FULL_RECT 让图标被容器高度顶偏下；
	# 改为把 idle 图标直接作为 UnitHeader 首个子节点，与名称同一行顶部对齐（落在红框处）。
	if sprite_container: sprite_container.visible = false

	if unit_type == "" or UnitDataManager.get_unit_data(unit_type).is_empty():
		return

	var icon := UnitDataManager.create_idle_texture_rect(unit_type, Vector2(32, 32))
	icon.name = "IdleDisplay"
	# ★ 必须顶部对齐：HeaderInfo 的名称+多行描述会把 UnitHeader 撑高，
	# 若用 SIZE_SHRINK_CENTER 图标会被垂直居中顶到下方（黄框），顶部对齐才落在红框位置。
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	unit_header.add_child(icon)
	unit_header.move_child(icon, 0)


func _is_unit_in_list(unit_type: String) -> bool:
	for child in unit_list.get_children():
		if child.get_child_count() > 0 and child.get_child(0) is Button:
			if child.get_child(0).get_meta("unit_type", "") == unit_type:
				return true
	return false

func _on_unit_selected(unit_type: String):
	_current_unit_type = unit_type
	for child in unit_list.get_children():
		if child.get_child_count() > 0 and child.get_child(0) is Button:
			var btn = child.get_child(0)
			var ut = btn.get_meta("unit_type", "")
			if ut != "":
				btn.modulate = Color.WHITE if ut == unit_type else Color(0.4, 0.4, 0.4, 1)
	_refresh_attr_cap_panel()
	
	# ★ 新增：选中单位时，右侧信息面板强制显示该单位
	_hover_type = "unit"
	_hover_id = unit_type
	_refresh_info_panel()


func _on_locked_unit_selected(unit_type: String):
	_current_unit_type = unit_type
	for child in unit_list.get_children():
		if child.get_child_count() > 0 and child.get_child(0) is Button:
			var btn = child.get_child(0)
			var ut = btn.get_meta("unit_type", "")
			if ut != "":
				btn.modulate = Color.WHITE if ut == unit_type else Color(0.4, 0.4, 0.4, 1)
	_refresh_unit_unlock_panel()
	
	# ★ 新增：选中单位时，右侧信息面板强制显示该单位
	_hover_type = "unit"
	_hover_id = unit_type
	_refresh_info_panel()


func _refresh_attr_cap_panel():
	_clear_attr_container()
	if _current_unit_type == "":
		unit_name_label.text = "（未选择）"
		unit_desc_label.text = ""
		_update_right_panel_avatar("")
		return

	var display : String = UnitDataManager.get_unit_type_display_name(_current_unit_type)
	var dict : Dictionary = UnitDataManager.get_unit_data(_current_unit_type)
	var cur_cap : int = int(GameState.unit_level_cap.get(_current_unit_type, 3))
	var max_cap : int = 6

	unit_name_label.text = "%s   等级上限 Lv %d / %d" % [display, cur_cap, max_cap]
	unit_desc_label.text = dict.get("description", "")
	_update_right_panel_avatar(_current_unit_type)

	# 1级基础属性
	var base_hp = int(dict.get("max_hp", 0))
	var base_str = int(dict.get("strength", 0))
	var base_dex = int(dict.get("dexterity", 0))
	var base_int = int(dict.get("intelligence", 0))
	var base_fai = int(dict.get("faith", 0))
	var base_mov = int(dict.get("move_range", 0))

	# 累加当前上限的加成
	var total_bonus : Dictionary = {}
	for lv_idx in range(cur_cap - 1):
		var attr : Dictionary = UnitDataManager.get_attr_cap_level_bonus(_current_unit_type, lv_idx)
		for k in attr:
			total_bonus[k] = total_bonus.get(k, 0) + int(attr[k])

	var cur_hp = base_hp + total_bonus.get("vitality", 0) + total_bonus.get("max_hp", 0)
	var cur_str = base_str + total_bonus.get("strength", 0)
	var cur_dex = base_dex + total_bonus.get("dexterity", 0)
	var cur_int = base_int + total_bonus.get("intelligence", 0)
	var cur_fai = base_fai + total_bonus.get("faith", 0)
	var cur_mov = base_mov + total_bonus.get("move_range", 0)

	# 渲染对比表格
	attr_container.add_child(_make_title("— 属性对比 (Lv1 → Lv%d) —" % cur_cap))
	
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	attr_container.add_child(grid)

	_add_attr_row(grid, "HP", base_hp, cur_hp)
	if base_str > 0 or cur_str > 0: _add_attr_row(grid, "力量", base_str, cur_str)
	if base_dex > 0 or cur_dex > 0: _add_attr_row(grid, "灵巧", base_dex, cur_dex)
	if base_int > 0 or cur_int > 0: _add_attr_row(grid, "智力", base_int, cur_int)
	if base_fai > 0 or cur_fai > 0: _add_attr_row(grid, "信仰", base_fai, cur_fai)
	if base_mov > 0 or cur_mov > 0: _add_attr_row(grid, "移动", base_mov, cur_mov)

	# 提取解锁的机制
	var mech_parts: Array = []
	for lv_idx in range(cur_cap - 1):
		var mech : Dictionary = UnitDataManager.get_level_mechanics(_current_unit_type, lv_idx)
		for k in mech:
			if not bool(mech[k]): continue
			match k:
				"range_plus_1":                 mech_parts.append("射程 +1 (Lv%d)" % (lv_idx+2))
				"move_plus_1":                  mech_parts.append("移动 +1 (Lv%d)" % (lv_idx+2))
				"crit_damage_plus_20":          mech_parts.append("暴伤 +20%% (Lv%d)" % (lv_idx+2))
				"physical_penetration_plus_10": mech_parts.append("物穿 +10%% (Lv%d)" % (lv_idx+2))
				"magic_penetration_plus_10":    mech_parts.append("法穿 +10%% (Lv%d)" % (lv_idx+2))
				
	if not mech_parts.is_empty():
		attr_container.add_child(_make_title("— 等级解锁机制 —"))
		for m in mech_parts:
			attr_container.add_child(_make_info("★ " + m))

	# 底部升级按钮
	if cur_cap < max_cap:
		var cost : int = ATTR_CAP_COSTS[cur_cap - 1] if cur_cap - 1 < ATTR_CAP_COSTS.size() else 9999
		attr_container.add_child(HSeparator.new())
		attr_container.add_child(_make_upgrade_row("解锁 Lv%d" % (cur_cap + 1), cost, func(): _on_upgrade_level_cap()))
	else:
		attr_container.add_child(HSeparator.new())
		attr_container.add_child(_make_info("— 已达上限 Lv6 —"))


func _add_attr_row(grid: GridContainer, attr_name: String, base_v: int, cur_v: int):
	var lb1 = _make_info(attr_name)
	lb1.custom_minimum_size = Vector2(30, 0)
	grid.add_child(lb1)
	
	var lb2 = _make_info(str(base_v))
	lb2.custom_minimum_size = Vector2(20, 0)
	lb2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(lb2)
	
	# ★ 改为 +N 格式，0 显示为灰白短横线
	var diff = cur_v - base_v
	var lb3 = _make_info("")
	lb3.custom_minimum_size = Vector2(30, 0)
	if diff > 0:
		lb3.text = "+" + str(diff)
		lb3.modulate = Color(0.6, 1.0, 0.6) # 绿色
	elif diff < 0:
		lb3.text = str(diff)
		lb3.modulate = Color(1.0, 0.4, 0.4) # 红色
	else:
		lb3.text = "-"
		lb3.modulate = Color(0.5, 0.5, 0.5) # 灰色
	grid.add_child(lb3)


func _format_level_desc(lv : int, attr : Dictionary, mech : Dictionary) -> String:
	var parts : Array = []
	for k in attr:
		parts.append("%s +%d" % [_attr_cn(k), int(attr[k])])
	for k in mech:
		if not bool(mech[k]): continue
		match k:
			"range_plus_1":                 parts.append("射程 +1")
			"move_plus_1":                  parts.append("移动 +1")
			"crit_damage_plus_20":          parts.append("暴伤 +20%")
			"physical_penetration_plus_10": parts.append("物穿 +10%")
			"magic_penetration_plus_10":    parts.append("法穿 +10%")
	if parts.is_empty():
		return "Lv%d：（无加成）" % lv
	return "Lv%d：%s" % [lv, ", ".join(parts)]


func _on_upgrade_level_cap():
	if _current_unit_type == "": return
	var cur_cap : int = int(GameState.unit_level_cap.get(_current_unit_type, 3))
	if cur_cap >= 6: return
	if cur_cap - 1 >= ATTR_CAP_COSTS.size(): return
	var cost : int = ATTR_CAP_COSTS[cur_cap - 1]
	if GameState.soul < cost: return

	GameState.soul -= cost
	GameState.unit_level_cap[_current_unit_type] = cur_cap + 1
	SaveManager.auto_save()

	_refresh_soul()
	_refresh_attr_cap_panel()
	
	# ★ 新增：升级成功后，强制刷新右侧信息面板
	if _current_unit_type != "":
		_hover_type = "unit"
		_hover_id = _current_unit_type
		_refresh_info_panel()
		
	_show_msg("%s 等级上限升至 Lv%d" % [UnitDataManager.get_unit_type_display_name(_current_unit_type), cur_cap + 1])


func _clear_attr_container():
	for c in attr_container.get_children():
		attr_container.remove_child(c); c.queue_free()

func _refresh_soul_fire_panel():
	_clear_attr_container()
	_update_right_panel_avatar("")
	unit_name_label.text = "魂火祭坛"
	unit_desc_label.text = ""

	var lv : int = SoulFireManager.altar_level
	var max_lv : int = SoulFireManager.MAX_CARRIED_LEVELS.size() - 1
	var cur_max : int = SoulFireManager.get_max_carried()
	var next_max : int = SoulFireManager.MAX_CARRIED_LEVELS[mini(lv + 1, max_lv)]
	var cost : int = SoulFireManager.get_upgrade_cost()

	attr_container.add_child(_make_title("— 携带上限 —"))
	attr_container.add_child(_make_info("Lv %d/%d  |  上限 %d 魂火" % [lv, max_lv, cur_max]))
	
	if cost >= 0:
		attr_container.add_child(_make_upgrade_row("升级上限 (下一级 %d)" % next_max, cost, func(): _on_upgrade_soul_fire_max()))
	else:
		attr_container.add_child(_make_info("已达最高等级"))

	var init_lv : int = GameState.soul_fire_initial_level
	var init_max : int = SoulFireManager.INITIAL_LEVELS.size() - 1
	var cur_init : int = SoulFireManager.get_initial_soul_fire()
	var init_cost : int = SoulFireManager.get_initial_upgrade_cost()

	attr_container.add_child(_make_title("— 初始魂火 —"))
	attr_container.add_child(_make_info("Lv %d/%d  |  开局 %d 魂火" % [init_lv, init_max, cur_init]))
	
	if init_cost >= 0:
		var next_init : int = SoulFireManager.INITIAL_LEVELS[init_lv + 1]
		attr_container.add_child(_make_upgrade_row("升级初始 (下一级 %d)" % next_init, init_cost, func(): _on_upgrade_soul_fire_initial()))
	else:
		attr_container.add_child(_make_info("已达最高等级"))

func _on_upgrade_soul_fire_max():
	if SoulFireManager.upgrade_altar():
		_refresh_soul()
		_refresh_soul_fire_panel()
		if _current_unit_type != "":
			_hover_type = "unit"
			_hover_id = _current_unit_type
			_refresh_info_panel()
		_show_msg("魂火上限已提升")

func _on_upgrade_soul_fire_initial():
	if SoulFireManager.upgrade_initial():
		_refresh_soul()
		_refresh_soul_fire_panel()
		if _current_unit_type != "":
			_hover_type = "unit"
			_hover_id = _current_unit_type
			_refresh_info_panel()
		_show_msg("初始魂火已提升")

func _refresh_unit_unlock_panel():
	_clear_attr_container()
	var all_candidates : Array = _get_awaken_candidates()

	var any_locked : bool = false
	for unit_type in all_candidates:
		if Globals.is_unit_unlocked(unit_type): continue
		if UnitDataManager.get_unit_data(unit_type).is_empty(): continue
		any_locked = true
		break

	if not any_locked:
		_update_right_panel_avatar("")
		unit_name_label.text = "所有残魂已唤醒"
		unit_desc_label.text = "守火者的火光照亮了每一个角落。"
		attr_container.add_child(_make_info("—— 无待唤醒的残魂 ——"))
		_center_attr_children()
		return

	if _current_unit_type == "" or Globals.is_unit_unlocked(_current_unit_type):
		for unit_type in all_candidates:
			if not Globals.is_unit_unlocked(unit_type):
				if UnitDataManager.get_unit_data(unit_type).is_empty(): continue
				_current_unit_type = unit_type
				break

	if _current_unit_type == "":
		return

	var display : String = UnitDataManager.get_unit_type_display_name(_current_unit_type)
	var dict : Dictionary = UnitDataManager.get_unit_data(_current_unit_type)
	var cost : int = Globals.get_unit_unlock_cost(_current_unit_type)
	var can_afford : bool = GameState.soul >= cost

	unit_name_label.text = "%s   （未唤醒）" % display
	unit_desc_label.text = dict.get("description", "")
	_update_right_panel_avatar(_current_unit_type)

	attr_container.add_child(_make_title("— 残魂信息 —"))
	attr_container.add_child(_make_info("HP：%d" % int(dict.get("max_hp", 0))))
	attr_container.add_child(_make_info("力 %d | 灵 %d | 智 %d | 信 %d" % [
		int(dict.get("strength", 0)), int(dict.get("dexterity", 0)), 
		int(dict.get("intelligence", 0)), int(dict.get("faith", 0))]))
	attr_container.add_child(_make_info("移动力：%d" % int(dict.get("move_range", 0))))

	attr_container.add_child(HSeparator.new())

	# 花费与提示不再单独占行，直接写进唤醒按钮文字（如「120魂 唤醒」）
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var btn := Button.new()
	btn.text = "%d魂 唤醒" % cost
	btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
	UIConst.style_button(btn)
	btn.custom_minimum_size = Vector2(64, 0)
	btn.disabled = not can_afford
	if can_afford:
		btn.pressed.connect(_on_unlock_unit_pressed)
	row.add_child(btn)
	attr_container.add_child(row)
	_center_attr_children()

func _on_unlock_unit_pressed():
	if _current_unit_type == "": return
	var cost : int = Globals.get_unit_unlock_cost(_current_unit_type)
	if GameState.soul < cost: return
	if Globals.is_unit_unlocked(_current_unit_type): return

	GameState.soul -= cost
	Globals.unlock_unit(_current_unit_type)
	SaveManager.auto_save()

	_refresh_soul()
	_show_msg("★ %s 已唤醒！" % UnitDataManager.get_unit_type_display_name(_current_unit_type))

	_current_unit_type = ""
	_build_locked_unit_list()
	_refresh_unit_unlock_panel()

func _make_title(text: String) -> Label:
	var lb = Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lb.modulate = Color(0.7, 0.8, 1.0)
	return lb

func _make_info(text: String) -> Label:
	var lb = Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return lb

## 残魂 tab 专用：把信息块内的文本与按钮行整体水平居中
func _center_attr_children():
	for c in attr_container.get_children():
		if c is Label:
			# 只设 alignment 不撑满宽度是无效的（Label 会缩到内容宽），必须同时给 FILL
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		elif c is HBoxContainer:
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.alignment = BoxContainer.ALIGNMENT_CENTER
		elif c is HSeparator:
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _make_upgrade_row(label_text: String, cost: int, cb: Callable) -> HBoxContainer:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var lb = Label.new()
	lb.text = "%s (%d 魂)" % [label_text, cost]
	lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	lb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN 
	row.add_child(lb)

	var btn = Button.new()
	btn.text = "升级"
	btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
	UIConst.style_button(btn)
	btn.custom_minimum_size = UIConst.BUTTON_CONFIRM_SIZE
	btn.disabled = (GameState.soul < cost)
	btn.pressed.connect(cb)
	row.add_child(btn)
	return row

func _refresh_soul():
	if soul_label:
		soul_label.text = "魂: " + str(GameState.soul)

func _show_msg(msg: String):
	if not hint_label: return
	hint_label.visible = true
	hint_label.text = msg
	await get_tree().create_timer(1.5, true, false, true).timeout
	if is_instance_valid(hint_label):
		hint_label.visible = false
		hint_label.text = ""

func _attr_cn(key: String) -> String:
	match key:
		"vitality":     return "HP"
		"strength":     return "力量"
		"dexterity":    return "灵巧"
		"intelligence": return "智力"
		"faith":        return "信仰"
		"move_range":   return "移动"
		_: return key

func _format_bonus_dict(dict : Dictionary) -> String:
	var parts : Array = []
	var order : Array = ["strength", "dexterity", "intelligence", "faith", "vitality"]
	for k in order:
		if dict.has(k):
			parts.append("%s +%d" % [_attr_cn(k), int(dict[k])])
	return "  ".join(parts)

func _on_back_pressed():
	if MusicManager.config and MusicManager.config.camp_music:
		MusicManager.play_music(MusicManager.config.camp_music)
	closed.emit()
	queue_free()
