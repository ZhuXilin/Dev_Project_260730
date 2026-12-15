class_name JSONEditorPanel
extends VBoxContainer

# ============================================================
#  JSONEditorPanel — 通用 JSON 编辑器（手动保存）
#  v4.6：增加英文字段名自动转中文；flavor 使用多行文本框
#  v5.1：根字典全为记录字典时启用左侧条目列表，选择后右侧只编辑当前条目
# ============================================================

signal saved(path : String)

const FS_BUTTON : int = 6
const FS_LABEL  : int = 6
const FS_SMALL  : int = 5
const FS_TINY   : int = 5
const FS_PANEL  : int = 7

const COL_BG     : Color = Color(0.08, 0.08, 0.10)
const COL_PANEL  : Color = Color(0.10, 0.10, 0.13)
const COL_VSEP   : Color = Color(0.36, 0.36, 0.42)
const COL_TIP_BG : Color = Color(0.15, 0.15, 0.15, 0.92)

const SPIN_H : int = 13
const ROW_H : int = 13

# ★ 新增：英文字段名 → 中文显示
const FIELD_TRANSLATIONS : Dictionary = {
	"id": "编号",
	"name": "名称",
	"display_name": "显示名",
	"description": "简介",
	"flavor": "叙事",
	"type": "类型",
	"quality": "品质",
	"min_quality": "最低品质",
	"price": "价格",
	"value_min": "最小值（旧随机字段，v7.31 已弃用）",
	"value_max": "最大值（旧随机字段，v7.31 已弃用）",
	"quality_values": "品质分档数值",
	"upgrade_tier": "升级层级（0普通/1金/2钻）",
	"icon": "图标",
	"icon_id": "图标 ID（战场掉落物）",
	"drop_chance": "掉落概率（0~1）",
	"heal_percent": "回复最大 HP 比例（0~1）",
	"tags": "标签",
	"affix_schools": "词条流派池（v7.31 已移除）",
	"stats": "属性",
	"effects": "效果",
	"slot_machine": "防具遗物（老虎机）",
	"rarity": "稀有度",
	"lifetime": "持续类型",
	"from_aura": "源自光环",
	"params": "参数",
	"unlock_type": "解锁类型",
	"tutorial_stage": "教程阶段",
	"soul_cost": "魂消耗",
	"research_time": "研究时长",
	"unlock_cost": "解锁消耗",
	"buy_cost": "购买消耗",
	"tag": "标签",
	"max_level": "最大等级",
	"attack_per_level": "每级攻击",
	"defense_per_level": "每级防御",
	"attack_percent": "攻击百分比",
	"damage_reduction": "减伤",
	"counter_bonus": "反击加成",
	"soul_fire_gain": "魂火获取",
	"effect": "效果代码",
	# v5.1 防具系统：套装 tier1/tier2 + 交叉套装
	"tier2_description": "质变效果说明",
	"tier2_effects": "质变效果（含史诗+触发）",
	"min_each": "每标签最少件数",
	"cross_bonuses": "交叉套装（已移除）",
	"item_ids": "组合所需防具 ID",
	"trigger": "机制反应触发事件",
	"handler": "机制反应处理函数",
	# v5.1 防具系统：词条 / 套装效果枚举值
	"crit_damage": "暴击伤害加成",
	"defense_flat": "防御（套装用）",
	"physical_defense": "物理防御",
	"magic_defense": "魔法防御",
	"move_flat": "移动力",
	"hp_flat": "HP 上限（套装用）",
	"turn_regen": "每回合回血比例",
	"damage_lifesteal": "吸血比例",
	"soul_fire_max": "魂火上限（已移除）",
	"kill_soul_fire": "击杀回魂火（已移除）",
	"move_and_defense": "移动+防御（旧版兼容）",
	# ★ v8.x：单位级 Build 效果标签
	"burn_target_damage": "对灼烧目标伤害加成",
	"burn_damage": "灼烧持续伤害加成",
	"poison_target_damage": "对中毒目标伤害加成",
	"poison_debuff_rounds": "中毒附带禁疗回合",
	"poison_slow_rounds": "中毒附带减速回合",
	"poison_duration_bonus": "中毒持续回合加成",
	"poison_dot_bonus": "中毒持续伤害加成",
	"kill_heal_percent": "击杀回复最大HP比例",
	# ★ v6.70 钩子型遗物（方案A）：联动效果 key
	"cycle_kill_burn": "轮回击杀施加灼烧（3 回合）",
	"counter_frost": "守护反击施加冻寒（3 回合）",
	# ★ v7.28：特性词条缩放字段
	"school": "流派",
	"attr": "挂靠属性",
	"scale_by_attr": "按属性放大（值×属性÷10）",
	# ★ v7.90：防具部位化 Build / 三件套 / 统一属性字典 attrs
	"equipment_part": "装备部位",
	"equipment_slot": "装备槽",
	"use_type": "用途类型",
	"attrs": "属性",
	"modifier": "属性系数",
	"enable_direction": "启用方向",
	"no_sell": "不可出售",
	"max_hp": "生命上限",
	"vitality": "体质",
	"strength": "力量",
	"dexterity": "敏捷",
	"intelligence": "智力",
	"faith": "信仰",
	"school_sets": "三件套（同流派 3 件）",
	"pieces": "激活件数",
	"limit": "触发限制",
	"radius": "作用半径",
	"no_heal_rounds": "禁疗回合",
	"shield_cap_ratio": "护盾上限比例",
	"lifesteal_bonus": "吸血加成",
	"damage_bonus": "伤害加成",
	"defense_ignore": "无视防御",
	"slow_rounds": "减速回合",
	"counter_ratio": "反击比例",
	"abnormal": "异常参数",
	"role": "词条角色",
	"frost_target_damage": "对冻寒目标伤害",
	"burn_spread": "灼烧扩散",
	"bleed_apply": "施加出血",
	"poison_damage": "中毒伤害",
}

const ITEM_ICON_DIR : String = "res://content/images/item/"
const ITEM_ICON_SUBDIRS : Array[String] = ["armor", "relic", "rollrelic", "skill", "battlefield"]

var _path : String = ""
var _cfg : Dictionary = {}
var _editor_vbox : VBoxContainer = null
var _status : Label = null
var _dirty : bool = false
var _item_icon_ids : Array = []

# v5.1：条目列表模式（类似 GameDataEditor 单位编辑界面）
var _list_panel : VBoxContainer = null
var _list_vbox : VBoxContainer = null
var _record_keys : Array = []
var _current_record_key : String = ""


func setup(path : String, title : String = ""):
	_path = path
	_scan_item_icons()
	_apply_compact_theme()
	# v5.4：像素图（16x16 item 图标）必须用最近邻过滤，否则窗口 2x 缩放下线性过滤发糊
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if title != "":
		var lb := Label.new()
		lb.text = title
		lb.add_theme_font_size_override("font_size", FS_PANEL)
		lb.modulate = Color(0.7, 0.8, 1.0)
		add_child(lb)
	_build_ui()
	_load()


# ============================================================
#  全局主题
# ============================================================
func _apply_compact_theme():
	var t := Theme.new()

	# ---- Button ----
	t.set_font_size("font_size", "Button", FS_BUTTON)
	var btn_empty := StyleBoxEmpty.new()
	btn_empty.content_margin_left = 1
	btn_empty.content_margin_right = 1
	t.set_stylebox("normal", "Button", btn_empty)
	t.set_stylebox("hover", "Button", btn_empty)
	t.set_stylebox("pressed", "Button", btn_empty)
	t.set_stylebox("focus", "Button", btn_empty)
	t.set_stylebox("disabled", "Button", btn_empty)

	# ---- Label ----
	t.set_font_size("font_size", "Label", FS_LABEL)
	var label_empty := StyleBoxEmpty.new()
	t.set_stylebox("normal", "Label", label_empty)

	# ---- LineEdit / TextEdit ----
	t.set_font_size("font_size", "LineEdit", FS_BUTTON)
	t.set_font_size("font_size", "TextEdit", FS_BUTTON)
	var le_empty := StyleBoxEmpty.new()
	le_empty.content_margin_left = 2
	le_empty.content_margin_right = 2
	t.set_stylebox("normal", "LineEdit", le_empty)
	t.set_stylebox("focus", "LineEdit", le_empty)
	t.set_stylebox("read_only", "LineEdit", le_empty)

	# ---- SpinBox ----
	t.set_font_size("font_size", "SpinBox", FS_BUTTON)

	# ---- OptionButton + 小箭头 ----
	t.set_font_size("font_size", "OptionButton", FS_BUTTON)
	var arrow_img := Image.create(7, 4, false, Image.FORMAT_RGBA8)
	arrow_img.fill(Color(0, 0, 0, 0))
	for y in range(4):
		for x in range(7):
			var half : float = float(y) * 0.5
			if float(x) >= half and float(x) <= 6.0 - half:
				arrow_img.set_pixel(x, y, Color(0.72, 0.72, 0.78, 1.0))
	var arrow_tex := ImageTexture.create_from_image(arrow_img)
	t.set_icon("arrow", "OptionButton", arrow_tex)
	t.set_constant("arrow_margin", "OptionButton", 2)

	# ---- CheckBox ----
	t.set_font_size("font_size", "CheckBox", FS_LABEL)

	# ---- PopupMenu ----
	t.set_font_size("font_size", "PopupMenu", FS_SMALL)
	t.set_constant("item_start_padding", "PopupMenu", 3)
	t.set_constant("item_end_padding", "PopupMenu", 3)
	t.set_constant("v_separation", "PopupMenu", 0)
	t.set_constant("h_separation", "PopupMenu", 0)
	# v5.4：item 图标为 16x16 像素图，popup 宽度限制须等于真实像素，
	# 否则 6 会缩小、18 会放大，两者都让最近邻像素图变糊。
	t.set_constant("icon_max_width", "PopupMenu", 16)

	var popup_panel := StyleBoxFlat.new()
	popup_panel.bg_color = Color(0.13, 0.13, 0.16, 1)
	popup_panel.border_color = Color(0.28, 0.28, 0.34, 1)
	popup_panel.border_width_left = 1
	popup_panel.border_width_right = 1
	popup_panel.border_width_top = 1
	popup_panel.border_width_bottom = 1
	popup_panel.content_margin_left = 2
	popup_panel.content_margin_right = 2
	popup_panel.content_margin_top = 2
	popup_panel.content_margin_bottom = 2
	t.set_stylebox("panel", "PopupMenu", popup_panel)

	# ---- Tooltip ----
	t.set_font_size("font_size", "TooltipLabel", FS_SMALL)
	t.set_font_size("font_size", "TooltipPanel", FS_SMALL)
	var tip_sb := StyleBoxFlat.new()
	tip_sb.bg_color = COL_TIP_BG
	tip_sb.content_margin_left = 3
	tip_sb.content_margin_right = 3
	tip_sb.content_margin_top = 1
	tip_sb.content_margin_bottom = 1
	t.set_stylebox("panel", "TooltipPanel", tip_sb)

	# ---- 细滚动条 ----
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.08, 0.08, 0.10, 1)
	var grab_off := StyleBoxFlat.new()
	grab_off.bg_color = Color(0.32, 0.32, 0.38, 1)
	grab_off.corner_radius_top_left = 2
	grab_off.corner_radius_top_right = 2
	grab_off.corner_radius_bottom_left = 2
	grab_off.corner_radius_bottom_right = 2
	var grab_hl := StyleBoxFlat.new()
	grab_hl.bg_color = Color(0.55, 0.55, 0.65, 1)
	grab_hl.corner_radius_top_left = 2
	grab_hl.corner_radius_top_right = 2
	grab_hl.corner_radius_bottom_left = 2
	grab_hl.corner_radius_bottom_right = 2

	t.set_stylebox("scroll", "VScrollBar", track)
	t.set_stylebox("scroll_focus", "VScrollBar", track)
	t.set_stylebox("grabber", "VScrollBar", grab_off)
	t.set_stylebox("grabber_highlight", "VScrollBar", grab_hl)
	t.set_stylebox("grabber_pressed", "VScrollBar", grab_hl)
	t.set_constant("minimum_grab_size", "VScrollBar", 6)
	t.set_constant("scroll_width", "VScrollBar", 4)

	t.set_stylebox("scroll", "HScrollBar", track)
	t.set_stylebox("scroll_focus", "HScrollBar", track)
	t.set_stylebox("grabber", "HScrollBar", grab_off)
	t.set_stylebox("grabber_highlight", "HScrollBar", grab_hl)
	t.set_stylebox("grabber_pressed", "HScrollBar", grab_hl)
	t.set_constant("minimum_grab_size", "HScrollBar", 6)
	t.set_constant("scroll_height", "HScrollBar", 4)

	# ---- VSeparator ----
	var sep_sb := StyleBoxLine.new()
	sep_sb.color = COL_VSEP
	sep_sb.thickness = 1
	sep_sb.vertical = true
	t.set_stylebox("separator", "VSeparator", sep_sb)

	theme = t


# ============================================================
#  UI 构建
# ============================================================
func _build_ui():
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 3)
	add_child(bar)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_status = Label.new()
	_status.modulate = Color(0.7, 0.9, 0.7)
	bar.add_child(_status)

	var reload_btn := Button.new()
	reload_btn.text = "重置"
	reload_btn.pressed.connect(_load)
	bar.add_child(reload_btn)

	var save_btn := Button.new()
	save_btn.text = "保存"
	save_btn.pressed.connect(_save)
	bar.add_child(save_btn)

	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 4)
	add_child(main)

	# 左侧：条目列表（根字典全为记录字典时启用）
	_list_panel = VBoxContainer.new()
	_list_panel.custom_minimum_size = Vector2(110, 0)
	_list_panel.add_theme_constant_override("separation", 1)
	_list_panel.visible = false
	main.add_child(_list_panel)

	var list_title := Label.new()
	list_title.text = "— 条目列表 —"
	list_title.add_theme_font_size_override("font_size", FS_SMALL)
	list_title.modulate = Color(0.7, 0.8, 1.0)
	_list_panel.add_child(list_title)

	# v5.4：参考单位编辑界面——刷新/新建/保存直接放在条目列表上方，保存途径一目了然
	var list_btns := HBoxContainer.new()
	list_btns.add_theme_constant_override("separation", 3)
	_list_panel.add_child(list_btns)

	var refresh_btn := Button.new()
	refresh_btn.text = "刷新"
	refresh_btn.modulate = Color(0.8, 0.9, 1.0)
	refresh_btn.pressed.connect(_load)
	list_btns.add_child(refresh_btn)

	var add_btn := Button.new()
	add_btn.text = "+ 新建"
	add_btn.modulate = Color(0.6, 1.0, 0.6)
	add_btn.pressed.connect(_on_new_record_pressed)
	list_btns.add_child(add_btn)

	var list_save_btn := Button.new()
	list_save_btn.text = "保存"
	list_save_btn.modulate = Color(0.7, 1.0, 0.7)
	list_save_btn.pressed.connect(_save)
	list_btns.add_child(list_save_btn)

	var l_scroll := ScrollContainer.new()
	l_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_panel.add_child(l_scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 1)
	l_scroll.add_child(_list_vbox)

	# 右侧：编辑区
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)

	_editor_vbox = VBoxContainer.new()
	_editor_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_vbox.add_theme_constant_override("separation", 2)
	scroll.add_child(_editor_vbox)


# ============================================================
#  加载 / 保存
# ============================================================
func _load():
	if not FileAccess.file_exists(_path):
		_set_status("❌ 文件不存在")
		return
	var f := FileAccess.open(_path, FileAccess.READ)
	if f == null: return
	var text : String = f.get_as_text()
	f.close()
	var data = JSON.parse_string(text)
	if not (data is Dictionary):
		_set_status("❌ 解析失败")
		return
	_cfg = data
	_dirty = false
	_refresh()
	_set_status("已重载")


func _refresh():
	_detect_record_keys()
	_rebuild_record_list()
	_refresh_editor_content()


# v5.1：根字典全为「记录字典」时启用左侧列表，避免一次平铺所有条目
func _detect_record_keys():
	_record_keys.clear()
	if _cfg.is_empty(): return
	for k in _cfg.keys():
		if not (_cfg[k] is Dictionary):
			_record_keys.clear()
			return
		_record_keys.append(str(k))
	_record_keys.sort()
	if _current_record_key != "" and _record_keys.has(_current_record_key):
		return
	_current_record_key = _record_keys[0] if not _record_keys.is_empty() else ""


func _rebuild_record_list():
	if _list_vbox == null: return
	for c in _list_vbox.get_children():
		_list_vbox.remove_child(c)
		c.queue_free()

	var show_list : bool = not _record_keys.is_empty()
	if _list_panel: _list_panel.visible = show_list
	if not show_list: return

	# ★ v6.62l：遗物配置按「团队遗物 / 防具遗物（老虎机）」分两组，组间加标题
	var group_relics : bool = _path.contains("relic_data")
	var group_order : Array = [false, true]  # 先团队(false)，后防具遗物/老虎机(true)
	for is_roll in group_order:
		if group_relics:
			var head := Label.new()
			head.text = ("── 防具遗物（老虎机） ──" if is_roll else "── 团队遗物 ──")
			head.add_theme_font_size_override("font_size", FS_BUTTON)
			head.modulate = Color(0.85, 0.78, 0.45) if is_roll else Color(0.65, 0.78, 0.9)
			head.set_meta("group_header", true)  # 让 _update_record_list_selection 跳过
			_list_vbox.add_child(head)

		for key in _record_keys:
			var d : Dictionary = _cfg[key]
			# 遗物文件按 slot_machine 过滤到对应组；非遗物文件全部显示
			if group_relics and bool(d.get("slot_machine", false)) != bool(is_roll):
				continue
			var btn := Button.new()
			var label : String = str(d.get("name", d.get("display_name", key)))
			btn.text = label + "  [" + key + "]"
			btn.toggle_mode = true
			btn.focus_mode = Control.FOCUS_NONE
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.clip_text = true
			btn.set_meta("record_key", key)

			var icon_id : String = str(d.get("icon", ""))
			if icon_id != "":
				var tex : Texture2D = IconManager.get_icon_or_null(_normalize_icon_id(icon_id))
				if tex:
					btn.icon = tex
					# 与底部图标选择器统一：16x16 像素图按真实像素显示，避免缩放发糊
					btn.add_theme_constant_override("icon_max_width", 16)

			btn.pressed.connect(_select_record.bind(key))
			_list_vbox.add_child(btn)

	_update_record_list_selection()


func _update_record_list_selection():
	if _list_vbox == null: return
	for btn in _list_vbox.get_children():
		if not (btn is Button) or not btn.has_meta("record_key"):
			continue  # 跳过分组标题 Label
		var k : String = str(btn.get_meta("record_key", ""))
		var selected : bool = (k == _current_record_key)
		btn.button_pressed = selected
		btn.modulate = Color.WHITE if selected else Color(0.72, 0.72, 0.72)


func _select_record(key : String):
	if not _cfg.has(key): return
	_current_record_key = key
	_update_record_list_selection()
	_refresh_editor_content()
	_set_status("已选择：" + key)


func _refresh_editor_content():
	if _editor_vbox == null: return
	for c in _editor_vbox.get_children():
		_editor_vbox.remove_child(c)
		c.queue_free()

	if not _record_keys.is_empty() and _current_record_key != "" and _cfg.has(_current_record_key):
		# ★ v6.62o/r：遗物缺字段时补默认值，保证每件遗物都有「类型」复选框 + 「稀有度」下拉
		if _path.contains("relic_data") and _cfg[_current_record_key] is Dictionary:
			var rec : Dictionary = _cfg[_current_record_key]
			if not rec.has("slot_machine"):
				rec["slot_machine"] = false
			if not rec.has("rarity"):
				rec["rarity"] = "common"
		_render_group(_editor_vbox, _cfg[_current_record_key], _current_record_key, 0)
	else:
		_render_dict(_editor_vbox, _cfg, "", 0)


func _save():
	if _path == "": return
	var f := FileAccess.open(_path, FileAccess.WRITE)
	if f == null:
		_set_status("❌ 保存失败")
		return
	f.store_string(JSON.stringify(_cfg, "  "))
	f.close()
	_dirty = false
	_set_status("✓ 已保存")
	saved.emit(_path)


# ============================================================
#  v5.4：新建条目（参考单位编辑界面的新建弹窗）
# ============================================================
func _on_new_record_pressed():
	if _record_keys.is_empty():
		_set_status("❌ 当前文件不是记录字典结构，无法新建条目")
		return
	if get_node_or_null("NewRecordOverlay"):
		return

	# 挂到最顶层 Control 上，保证遮罩覆盖整个编辑器窗口（VBox 内 anchors 无效）
	var top : Control = self
	while top.get_parent() is Control:
		top = top.get_parent() as Control

	var overlay := Control.new()
	overlay.name = "NewRecordOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	top.add_child(overlay)

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.7)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -150
	panel.offset_right = 150
	panel.offset_top = -100  # v6.62o：加遗物类型选择行，面板加高
	panel.offset_bottom = 100
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.12, 0.15, 1)
	sb.border_color = Color(0.4, 0.4, 0.5, 1)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", sb)
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "新建条目（%s）" % _path.get_file().get_basename()
	title.add_theme_font_size_override("font_size", FS_PANEL)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 6)
	vbox.add_child(id_row)
	var id_lb := Label.new()
	id_lb.text = "唯一ID:"
	id_lb.custom_minimum_size = Vector2(52, 0)
	id_lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	id_row.add_child(id_lb)
	var le := LineEdit.new()
	le.placeholder_text = "例如: item_new_1"
	le.custom_minimum_size = Vector2(0, 20)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.select_all_on_focus = true
	id_row.add_child(le)

	var tpl_row := HBoxContainer.new()
	tpl_row.add_theme_constant_override("separation", 6)
	vbox.add_child(tpl_row)
	var tpl_lb := Label.new()
	tpl_lb.text = "模板:"
	tpl_lb.custom_minimum_size = Vector2(52, 0)
	tpl_lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tpl_row.add_child(tpl_lb)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.add_theme_font_size_override("font_size", FS_BUTTON)
	tpl_row.add_child(opt)
	# ★ 第一项：空白条目；其余：复制现有条目
	opt.add_item("★ 空白条目（只有 id）")
	opt.set_item_metadata(opt.item_count - 1, "")
	for k in _record_keys:
		var d : Dictionary = _cfg[k]
		var nm : String = str(d.get("name", d.get("display_name", k)))
		opt.add_item("复制：%s (%s)" % [nm, k])
		opt.set_item_metadata(opt.item_count - 1, k)
	opt.selected = 0

	# ★ v6.62o：遗物新建面板直接选类型（团队遗物 / 防具遗物-老虎机），写入 slot_machine
	var is_relic_file : bool = _path.contains("relic_data")
	var type_opt : OptionButton = null
	if is_relic_file:
		var type_row := HBoxContainer.new()
		type_row.add_theme_constant_override("separation", 6)
		vbox.add_child(type_row)
		var type_lb := Label.new()
		type_lb.text = "遗物类型:"
		type_lb.custom_minimum_size = Vector2(52, 0)
		type_lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		type_row.add_child(type_lb)
		type_opt = OptionButton.new()
		type_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		type_opt.add_theme_font_size_override("font_size", FS_BUTTON)
		type_opt.add_item("团队遗物")
		type_opt.set_item_metadata(0, false)
		type_opt.add_item("防具遗物（老虎机）")
		type_opt.set_item_metadata(1, true)
		type_row.add_child(type_opt)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	var cancel_btn := Button.new()
	cancel_btn.text = "取消"
	cancel_btn.pressed.connect(func(): overlay.queue_free())
	btn_row.add_child(cancel_btn)

	var create_btn := Button.new()
	create_btn.text = "创建"
	create_btn.modulate = Color(0.6, 1.0, 0.6)
	create_btn.pressed.connect(func():
		var new_id : String = le.text.strip_edges()
		if new_id == "":
			_set_status("❌ 请输入唯一 ID")
			return
		if _cfg.has(new_id):
			_set_status("❌ ID 已存在：%s" % new_id)
			return
		var tpl_key : String = str(opt.get_item_metadata(opt.selected))
		var new_data : Dictionary = {}
		if tpl_key != "" and _cfg.has(tpl_key) and _cfg[tpl_key] is Dictionary:
			new_data = (_cfg[tpl_key] as Dictionary).duplicate(true)
		# ★ v6.62o：遗物类型以新建面板的用户选择为准（覆盖模板带来的值）
		if is_relic_file and type_opt != null:
			new_data["slot_machine"] = bool(type_opt.get_item_metadata(type_opt.selected))
		# ★ v6.62r：新建遗物补默认稀有度，保证右侧 rarity 下拉可见可改
		if is_relic_file and not new_data.has("rarity"):
			new_data["rarity"] = "common"
		new_data["id"] = new_id
		_cfg[new_id] = new_data
		_current_record_key = new_id
		_dirty = true
		_refresh()
		_set_status("✓ 已创建 %s（改动尚未落盘，请点保存）" % new_id)
		overlay.queue_free()
	)
	btn_row.add_child(create_btn)

	le.text_submitted.connect(func(_t): create_btn.emit_signal("pressed"))


func _set_status(text : String):
	if _status: _status.text = text


# ============================================================
#  递归渲染
# ============================================================
func _render_dict(parent : Node, dict : Dictionary, prefix : String, depth : int):
	for key in dict.keys():
		var value = dict[key]
		var path : String = key if prefix == "" else prefix + "." + key
		_render_field(parent, dict, key, value, path, depth)


func _render_field(parent : Node, target_dict : Dictionary, key : String, value, path : String, depth : int):
	var t : int = typeof(value)
	if t == TYPE_DICTIONARY:
		_render_group(parent, value, path, depth)
	elif t == TYPE_ARRAY:
		_render_array(parent, target_dict, key, value, path, depth)
	else:
		_render_simple_row(parent, target_dict, key, value, path)


func _render_group(parent : Node, dict : Dictionary, path : String, depth : int):
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.15, 0.15, 0.18, 1.0) if depth % 2 == 0 else Color(0.12, 0.12, 0.15, 1.0)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 2
	panel.add_theme_stylebox_override("panel", sb)
	parent.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	panel.add_child(vb)

	var title := Label.new()
	# ★ 汉化显示
	var display_path = FIELD_TRANSLATIONS.get(path, path)
	title.text = "▼ " + (display_path if path != "" else "根目录")
	title.add_theme_font_size_override("font_size", FS_PANEL)
	title.modulate = Color(0.85, 0.85, 1.0)
	title.tooltip_text = path # 悬停显示原英文路径
	vb.add_child(title)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 1)
	vb.add_child(content)

	title.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			content.visible = not content.visible
			title.text = ("▼ " if content.visible else "▶ ") + (display_path if path != "" else "根目录")
	)
	_render_dict(content, dict, path, depth + 1)


func _render_array(parent : Node, target_dict : Dictionary, key : String, arr : Array, path : String, depth : int):
	var all_simple : bool = true
	for v in arr:
		var t : int = typeof(v)
		if t == TYPE_DICTIONARY or t == TYPE_ARRAY:
			all_simple = false
			break

	if all_simple:
		_render_simple_array(parent, target_dict, key, arr, path)
		return

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.13, 0.16, 1.0)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	panel.add_theme_stylebox_override("panel", sb)
	parent.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	panel.add_child(vb)

	var title := Label.new()
	var display_path = FIELD_TRANSLATIONS.get(path, path)
	title.text = "▼ %s [%d]" % [display_path, arr.size()]
	title.add_theme_font_size_override("font_size", FS_PANEL)
	title.modulate = Color(0.85, 0.85, 1.0)
	title.tooltip_text = path
	vb.add_child(title)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 1)
	vb.add_child(content)

	title.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			content.visible = not content.visible
	)

	for i in range(arr.size()):
		var v = arr[i]
		var t : int = typeof(v)
		if t == TYPE_DICTIONARY:
			var sub_path : String = "%s[%d]" % [path, i]
			var wrapped := VBoxContainer.new()
			content.add_child(wrapped)
			_render_array_item_dict(wrapped, arr, i, sub_path, depth + 1)
		elif t == TYPE_ARRAY:
			_render_simple_row_widget(content, "%s[%d]" % [path, i], JSON.stringify(v), func(nt):
				var parsed = JSON.parse_string(nt)
				if parsed != null:
					arr[i] = parsed
					_dirty = true
			)
		else:
			_render_array_index_editor(content, arr, i, "%s[%d]" % [path, i])


func _render_array_item_dict(parent : Node, arr : Array, idx : int, path : String, depth : int):
	var dict : Dictionary = arr[idx]
	var sub := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.1, 0.13, 1.0)
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	sub.add_theme_stylebox_override("panel", sb)
	parent.add_child(sub)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	sub.add_child(vb)

	var title := Label.new()
	var display_path = FIELD_TRANSLATIONS.get(path, path)
	title.text = "▼ " + display_path
	title.add_theme_font_size_override("font_size", FS_SMALL)
	title.modulate = Color(0.8, 0.8, 0.95)
	title.tooltip_text = path
	vb.add_child(title)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 1)
	vb.add_child(content)

	title.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			content.visible = not content.visible
	)

	for k in dict.keys():
		_render_field(content, dict, k, dict[k], "%s.%s" % [path, k], depth + 1)


func _render_simple_array(parent : Node, _target_dict : Dictionary, _key : String, arr : Array, path : String):
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)

	var lb := Label.new()
	var display_path = FIELD_TRANSLATIONS.get(path, path)
	lb.text = display_path
	lb.tooltip_text = path
	lb.custom_minimum_size = Vector2(110, 0)
	lb.clip_text = true
	row.add_child(lb)

	for i in range(arr.size()):
		var v = arr[i]
		var t : int = typeof(v)
		if t == TYPE_INT:
			var sp := _make_spin(v, -999999, 999999, 1, 44)
			sp.value_changed.connect(func(nv):
				arr[i] = int(nv); _dirty = true
			)
			row.add_child(sp)
		elif t == TYPE_FLOAT:
			var sp := _make_spin(v, -999.0, 999.0, 0.01, 44)
			sp.value_changed.connect(func(nv):
				arr[i] = float(nv); _dirty = true
			)
			row.add_child(sp)
		else:
			# ★ v7.28：词条流派池用六特性流派下拉，避免手输错字
			if path.ends_with("affix_schools"):
				var schools : Array = ["暴击", "吸血", "冰冻", "灼烧", "中毒", "守护"]
				var ob := OptionButton.new()
				for s in schools:
					ob.add_item(str(s))
					if str(v) == str(s):
						ob.select(ob.item_count - 1)
				ob.custom_minimum_size = Vector2(56, ROW_H)
				ob.item_selected.connect(func(idx):
					arr[i] = schools[idx]; _dirty = true
				)
				row.add_child(ob)
			else:
				var le := LineEdit.new()
				le.text = str(v)
				le.custom_minimum_size = Vector2(44, ROW_H)
				le.text_changed.connect(func(t2):
					arr[i] = t2; _dirty = true
				)
				row.add_child(le)

	# ★ v6.54：词条流派池支持添加/删除元素（通用数组编辑器无此能力）
	if path.ends_with("affix_schools"):
		var add_btn := Button.new()
		add_btn.text = "+ 流派"
		add_btn.custom_minimum_size = Vector2(48, ROW_H)
		add_btn.pressed.connect(func():
			arr.append("暴击")
			_dirty = true
			_refresh_editor_content()
		)
		row.add_child(add_btn)
		if not arr.is_empty():
			var del_btn := Button.new()
			del_btn.text = "−"
			del_btn.custom_minimum_size = Vector2(20, ROW_H)
			del_btn.pressed.connect(func():
				arr.pop_back()
				_dirty = true
				_refresh_editor_content()
			)
			row.add_child(del_btn)


func _render_array_index_editor(parent : Node, arr : Array, i : int, path : String):
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)

	var lb := Label.new()
	var display_path = FIELD_TRANSLATIONS.get(path, path)
	lb.text = display_path
	lb.tooltip_text = path
	lb.custom_minimum_size = Vector2(110, 0)
	lb.clip_text = true
	row.add_child(lb)

	var v = arr[i]
	var t : int = typeof(v)
	if t == TYPE_INT:
		var sp := _make_spin(v, -999999, 999999, 1, 44)
		sp.value_changed.connect(func(nv): arr[i] = int(nv); _dirty = true)
		row.add_child(sp)
	elif t == TYPE_FLOAT:
		var sp := _make_spin(v, -999.0, 999.0, 0.01, 44)
		sp.value_changed.connect(func(nv): arr[i] = float(nv); _dirty = true)
		row.add_child(sp)
	else:
		var le := LineEdit.new()
		le.text = str(v)
		le.custom_minimum_size = Vector2(44, ROW_H)
		row.add_child(le)


# ============================================================
#  v5.1：防具图片选择器（仿 avatar：下拉带缩略图 + 右侧预览）
# ============================================================
func _scan_item_icons():
	_item_icon_ids.clear()
	# 根目录（特殊物品）+ 四个用途子目录都要扫
	var dirs : Array[String] = [ITEM_ICON_DIR]
	for sub in ITEM_ICON_SUBDIRS:
		dirs.append(ITEM_ICON_DIR + sub + "/")
	for path in dirs:
		if not DirAccess.dir_exists_absolute(path): continue
		var dir := DirAccess.open(path)
		if dir == null: continue
		dir.list_dir_begin()
		var fname : String = dir.get_next()
		while fname != "":
			if not dir.current_is_dir() and fname.ends_with(".png"):
				var id : String = fname.get_basename()
				if id not in _item_icon_ids:
					_item_icon_ids.append(id)
			fname = dir.get_next()
		dir.list_dir_end()
	_item_icon_ids.sort()


func _is_icon_picker_file() -> bool:
	# v5.6：防具 / 遗物 / 特技 / 光环四类配置的 icon 字段统一用 item_* 图标下拉 + 预览。
	# 套装、词条池没有 icon 字段，不需要图标选择器。
	return _path.contains("item_data") \
		or _path.contains("relic_data") \
		or _path.contains("talents") \
		or _path.contains("auras") \
		or _path.contains("item_battlefield_data")


func _render_icon_picker_row(row : HBoxContainer, target_dict : Dictionary, key : String, current : String):
	# 归一化当前值：允许 "armor_005" / "armor_005.png" / 完整 res:// 路径
	var current_id : String = _normalize_icon_id(current)

	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.custom_minimum_size = Vector2(120, 0)
	opt.add_theme_font_size_override("font_size", FS_BUTTON)
	# v5.4：与 16x16 真实像素一致，不放大不缩小
	opt.add_theme_constant_override("icon_max_width", 16)
	var popup := opt.get_popup()
	if popup:
		popup.add_theme_constant_override("icon_max_width", 16)

	var selected_idx : int = 0
	opt.add_item("（无）", 0)
	opt.set_item_metadata(0, "")
	if current_id == "":
		selected_idx = 0

	# 若当前值不在扫描列表里（例如临时/外部路径），插为第 1 项保证不丢配置
	if current_id != "" and not _item_icon_ids.has(current_id):
		var cur_tex : Texture2D = IconManager.get_icon_or_null(current_id)
		if cur_tex:
			opt.add_icon_item(cur_tex, current_id, 1)
		else:
			opt.add_item(current_id, 1)
		opt.set_item_metadata(1, current_id)
		selected_idx = 1

	for i in range(_item_icon_ids.size()):
		var iid : String = _item_icon_ids[i]
		var tex : Texture2D = IconManager.get_icon_or_null(iid)
		var idx : int = opt.item_count
		if tex:
			opt.add_icon_item(tex, iid, idx)
		else:
			opt.add_item(iid, idx)
		opt.set_item_metadata(idx, iid)
		if iid == current_id:
			selected_idx = idx

	opt.selected = selected_idx
	row.add_child(opt)

	# 右侧预览
	var preview := TextureRect.new()
	preview.custom_minimum_size = Vector2(20, 14)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var init_tex : Texture2D = IconManager.get_icon_or_null(current_id) if current_id != "" else null
	if init_tex: preview.texture = init_tex
	row.add_child(preview)

	opt.item_selected.connect(func(idx: int):
		var v : String = str(opt.get_item_metadata(idx))
		target_dict[key] = v
		_dirty = true
		var tex : Texture2D = IconManager.get_icon_or_null(v) if v != "" else null
		preview.texture = tex
		# v5.5：改图标后立即刷新左侧条目列表的图标显示（防具/遗物/特技通用）
		_rebuild_record_list()
	)


func _normalize_icon_id(value: String) -> String:
	var v : String = value.strip_edges()
	if v == "": return ""
	if v.begins_with("res://"):
		return v.get_file().get_basename()
	return v.get_basename()


## ★ v6.62n：枚举字段下拉（中文显示 + 英文值存储），避免手输字符串出错。
##   options: [[显示名, 实际值], ...]；当前值不在列表里时插为特殊项保留，不丢配置。
func _render_enum_picker_row(row : HBoxContainer, target_dict : Dictionary, key : String, current : String, options : Array):
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.custom_minimum_size = Vector2(120, 0)
	opt.add_theme_font_size_override("font_size", FS_BUTTON)

	var selected_idx : int = 0
	for i in range(options.size()):
		var pair : Array = options[i]
		opt.add_item(str(pair[0]))
		opt.set_item_metadata(i, str(pair[1]))
		if str(pair[1]) == current:
			selected_idx = i
	# 当前值不在选项里（如旧数据/空值）：追加为特殊项保留，避免保存时丢配置
	if current != "" and not _enum_has_value(options, current):
		var special_idx : int = opt.item_count
		opt.add_item("（原值）" + current, special_idx)
		opt.set_item_metadata(special_idx, current)
		selected_idx = special_idx
	opt.selected = selected_idx
	row.add_child(opt)

	opt.item_selected.connect(func(idx: int):
		target_dict[key] = str(opt.get_item_metadata(idx))
		_dirty = true
	)


func _enum_has_value(options : Array, value: String) -> bool:
	for pair in options:
		if str(pair[1]) == value: return true
	return false


func _render_simple_row(parent : Node, target_dict : Dictionary, key : String, value, path : String):
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)

	var lb := Label.new()
	# ★ 汉化显示
	var display_key = FIELD_TRANSLATIONS.get(key, key)
	lb.text = display_key
	lb.tooltip_text = path # 悬停仍显示原始路径，方便查错
	lb.custom_minimum_size = Vector2(110, 0)
	lb.clip_text = true
	row.add_child(lb)

	var t : int = typeof(value)
	match t:
		TYPE_INT:
			var sp := _make_spin(value, -999999, 999999, 1, 54)
			sp.value_changed.connect(func(nv):
				target_dict[key] = int(nv); _dirty = true
			)
			row.add_child(sp)
		TYPE_FLOAT:
			var step : float = 0.01 if absf(value) < 10.0 else 0.1
			var sp := _make_spin(value, -999.0, 999.0, step, 54)
			sp.value_changed.connect(func(nv):
				target_dict[key] = float(nv); _dirty = true
			)
			row.add_child(sp)
		TYPE_BOOL:
			var cb := CheckBox.new()
			cb.button_pressed = value
			cb.toggled.connect(func(p):
				target_dict[key] = p; _dirty = true
				# ★ v6.62l：改遗物类型后自动归组（重建左侧列表）
				if key == "slot_machine" and _path.contains("relic_data"):
					_rebuild_record_list()
			)
			row.add_child(cb)
		TYPE_STRING:
			# ★ v5.1：icon 字段做成图片下拉 + 预览（仿单位 avatar 配置体验）
			# v5.5：防具/遗物/特技的 icon 都走 item_* 图标下拉，不再只限防具
			if key in ["icon", "icon_id"] and _is_icon_picker_file():
				_render_icon_picker_row(row, target_dict, key, str(value))
			# ★ v6.62n：遗物的 lifetime 用中文下拉（持续型/消耗型），避免手输 persistent/consumable 出错
			elif key == "lifetime" and _path.contains("relic_data"):
				_render_enum_picker_row(row, target_dict, key, str(value), [
					["持续型", "persistent"],
					["消耗型（战场主动释放）", "consumable"],
				])
			# ★ v6.62r：遗物稀有度用中文下拉（普通/稀有/史诗），底层存 common/rare/epic，控制商店掉率
			elif key == "rarity" and _path.contains("relic_data"):
				_render_enum_picker_row(row, target_dict, key, str(value), [
					["普通（常见）", "common"],
					["稀有（较低掉率）", "rare"],
					["史诗（极低掉率）", "epic"],
				])
			# ★ 如果是 flavor（叙事），使用多行 TextEdit，并修复左侧 Label 被挤压的问题
			elif key == "flavor":
				var te := TextEdit.new()
				te.text = str(value)
				te.custom_minimum_size = Vector2(200, 64) # 加大高度
				te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
				te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				te.add_theme_font_size_override("font_size", FS_BUTTON)
				te.text_changed.connect(func():
					target_dict[key] = te.text
					_dirty = true
				)
				row.add_child(te)
			else:
				var le := LineEdit.new()
				le.text = str(value)
				le.custom_minimum_size = Vector2(100, ROW_H)
				le.text_changed.connect(func(t2):
					target_dict[key] = t2; _dirty = true
				)
				row.add_child(le)
		_:
			var lb2 := Label.new()
			lb2.text = str(value)
			lb2.modulate = Color(0.6, 0.6, 0.6)
			row.add_child(lb2)


func _render_simple_row_widget(parent : Node, label : String, initial : String, on_change : Callable):
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)

	var lb := Label.new()
	var display_label = FIELD_TRANSLATIONS.get(label, label)
	lb.text = display_label
	lb.tooltip_text = label
	lb.custom_minimum_size = Vector2(110, 0)
	row.add_child(lb)

	var le := LineEdit.new()
	le.text = initial
	le.custom_minimum_size = Vector2(140, ROW_H)
	le.text_submitted.connect(on_change)
	row.add_child(le)


# ============================================================
#  SpinBox 工厂 + 紧凑箭头
# ============================================================
func _make_spin(value, min_v : float, max_v : float, step : float, w : float) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = min_v
	sp.max_value = max_v
	sp.step = step
	sp.value = value
	sp.custom_minimum_size = Vector2(w, SPIN_H)
	sp.ready.connect(func(): _setup_spin(sp), CONNECT_ONE_SHOT)
	return sp


func _setup_spin(sp : SpinBox):
	if not is_instance_valid(sp): return
	var le := sp.get_line_edit()
	if le:
		le.add_theme_font_size_override("font_size", FS_BUTTON)
		le.select_all_on_focus = true
	var btns : Array[Node] = sp.find_children("*", "Button", true, false)
	for b in btns:
		_compact_spin_arrow_button(b as Button)


func _compact_spin_arrow_button(btn : Button):
	btn.custom_minimum_size = Vector2(3, 2)
	btn.icon_max_width = 2
	btn.icon_max_height = 2
	btn.focus_mode = Control.FOCUS_NONE
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	var empty := StyleBoxEmpty.new()
	empty.content_margin_left = 0
	empty.content_margin_right = 0
	empty.content_margin_top = 0
	empty.content_margin_bottom = 0
	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", empty)
	btn.add_theme_stylebox_override("pressed", empty)
	btn.add_theme_stylebox_override("focus", empty)
	btn.add_theme_stylebox_override("disabled", empty)
