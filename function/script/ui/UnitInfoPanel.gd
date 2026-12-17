extends PanelContainer

var current_unit_name : String = ""
var show_mode : int = 1 # 1=强制玩法, 2=强制叙事

@onready var avatar_rect = get_node_or_null("VBox/AvatarBg/AvatarRect")
@onready var avatar_bg = get_node_or_null("VBox/AvatarBg")
@onready var info_name = get_node_or_null("VBox/InfoName")
@onready var scroll_box = get_node_or_null("VBox/Scroll")
@onready var info_stats = get_node_or_null("VBox/Scroll/ContentVBox/InfoStats")
@onready var info_desc = get_node_or_null("VBox/Scroll/ContentVBox/InfoDesc")
@onready var hsep = get_node_or_null("VBox/HSep")

func _ready():
	clear_info()

func set_unit(unit_name: String):
	current_unit_name = unit_name
	refresh()

func clear_info():
	current_unit_name = ""
	refresh()
	_hide_avatar_both()

func toggle_mode():
	if show_mode == 1: show_mode = 2
	elif show_mode == 2: show_mode = 1
	refresh()


func refresh():
	if current_unit_name == "":
		if info_name: info_name.text = ""
		if info_stats: info_stats.text = ""
		if info_desc: info_desc.text = ""
		if scroll_box: scroll_box.visible = false
		if hsep: hsep.visible = false
		_hide_avatar_both()
		return
	else:
		if scroll_box: scroll_box.visible = true
		if hsep: hsep.visible = true

	# 面板内不显示头像
	_hide_avatar_both()

	if show_mode == 2:
		var flavor : String = FlavorManager.get_flavor("units", current_unit_name)
		if flavor == "": flavor = "（暂无叙事）"
		if info_name: info_name.text = ""
		if info_stats: info_stats.text = ""
		if info_desc: info_desc.text = flavor
		return

	var display_unit: UnitData = null
	for u in GameState.party:
		if u.unit_name == current_unit_name:
			display_unit = u
			break

	var unit_dict = UnitDataManager.get_unit_data(current_unit_name)
	if display_unit == null and unit_dict.is_empty():
		if info_name: info_name.text = "（无数据）"
		if info_stats: info_stats.text = ""
		if info_desc: info_desc.text = "该单位在 unit_data.json 中未定义。"
		return

	var display = ""
	var faction = ""
	var type_cn = UnitDataManager.get_unit_type_display_name(current_unit_name)
	var lines : Array = []
	var desc = ""

	if display_unit != null:
		display = display_unit.display_name if display_unit.display_name != "" else current_unit_name
		faction = display_unit.faction if display_unit.faction != "" else "无"
		if info_name: info_name.text = "%s\n（%s｜%s Lv.%d）" % [display, faction, type_cn, display_unit.level]
		
		# ★ v6.58：等级与经验进度
		if display_unit.level >= BuildManager.LEVEL_CAP:
			lines.append("等级    Lv%d/%d  MAX" % [display_unit.level, BuildManager.LEVEL_CAP])
		else:
			lines.append("等级    Lv%d/%d  经验%d/%d" % [
				display_unit.level, BuildManager.LEVEL_CAP, display_unit.experience,
				BuildManager.exp_to_next_level(display_unit.level)])
		lines.append("HP      %d" % display_unit.max_hp)
		lines.append("力量    %d" % int(display_unit.strength))
		lines.append("敏捷    %d" % int(display_unit.dexterity))
		lines.append("智力    %d" % int(display_unit.intelligence))
		lines.append("信仰    %d" % int(display_unit.faith))
		lines.append("移动力  %d" % display_unit.move_range)
		# ★ v8.x（第20条）：已激活流派（同流派词条 ≥2 条）；倍率归每条词条各自所有，这里只列件数
		var act_sc : Array = BuildManager.get_activated_schools(display_unit)
		if not act_sc.is_empty():
			var sc_names : Array = []
			for sc in act_sc:
				sc_names.append("%s %d件" % [str(sc.get("school", "")), int(sc.get("count", 0))])
			lines.append("流派    " + " ".join(sc_names))
		desc = unit_dict.get("description", "")
	else:
		display = unit_dict.get("display_name", current_unit_name)
		faction = unit_dict.get("faction", "无")
		if info_name: info_name.text = "%s\n（%s｜%s）" % [display, faction, type_cn]

		# ★ v6.58：非 party 单位（选人/竞技场/派遣/魂祭坛悬停）按初始 Lv1/0 经验显示
		lines.append("等级    Lv1/%d  经验0/%d" % [
			BuildManager.LEVEL_CAP, BuildManager.exp_to_next_level(1)])
		lines.append("HP      %d" % unit_dict.get("max_hp", 0))
		lines.append("力量    %d" % unit_dict.get("strength", 0))
		lines.append("敏捷    %d" % unit_dict.get("dexterity", 0))
		lines.append("智力    %d" % unit_dict.get("intelligence", 0))
		lines.append("信仰    %d" % unit_dict.get("faith", 0))
		lines.append("移动力  %d" % unit_dict.get("move_range", 0))
		desc = unit_dict.get("description", "")

	lines.append("")
	if DispatchManager.is_unit_dispatched(current_unit_name):
		lines.append("【派遣中，本局不能出战】")
		lines.append("")

	if info_stats:
		info_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		info_stats.text = "\n".join(lines)
	if info_desc:
		info_desc.text = desc

func show_info(data: Dictionary):
	current_unit_name = "" 
	if info_name:
		info_name.text = data.get("name", "")
		info_name.add_theme_color_override("font_color", data.get("name_color", Color.WHITE))
	if info_stats:
		info_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		info_stats.text = data.get("stats", "")
		info_stats.add_theme_color_override("font_color", Color.WHITE)
	if info_desc:
		info_desc.text = data.get("desc", "")
	
	# 强制隐藏头像
	_hide_avatar_both()
		
	if scroll_box: scroll_box.visible = true
	if hsep: hsep.visible = true


func _update_avatar(unit_name: String):
	if not avatar_rect or not avatar_bg: return
	
	if unit_name == "":
		_hide_avatar_both()
		return

	var avatar_id = GameState.get_unit_avatar(unit_name)
	var has_avatar = false
	
	if avatar_id != "":
		var tex = IconManager.get_icon_or_null(avatar_id)
		if tex:
			if avatar_rect.texture != tex:
				avatar_rect.texture = tex
			has_avatar = true
			
	if has_avatar:
		avatar_rect.custom_minimum_size = Vector2(48, 48)
		avatar_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_show_avatar_raw()
	else:
		_hide_avatar_both()

# 暴力显示，剥离所有可能残留的 Shader 和动画
func _show_avatar_raw():
	if avatar_bg:
		avatar_bg.material = null
		avatar_bg.visible = true
	if avatar_rect:
		avatar_rect.material = null
		avatar_rect.visible = true

# 暴力隐藏，剥离所有可能残留的 Shader 和动画
func _hide_avatar_both():
	if avatar_bg:
		avatar_bg.material = null
		avatar_bg.visible = false
	if avatar_rect:
		avatar_rect.material = null
		avatar_rect.visible = false
