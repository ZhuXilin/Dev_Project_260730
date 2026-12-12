extends CanvasLayer

const FONT_SIZE = 8

const FS_BUTTON : int = 6
const FS_LABEL  : int = 6
const FS_SMALL  : int = 5
const FS_PANEL  : int = 7
const FS_HINT   : int = 5

const COL_BG     : Color = Color(0.08, 0.08, 0.10)
const COL_PANEL  : Color = Color(0.10, 0.10, 0.13)
const COL_VSEP   : Color = Color(0.36, 0.36, 0.42)
const COL_TIP_BG : Color = Color(0.15, 0.15, 0.15, 0.92)

# ★ 主单位走位：按距离估算时长（px/秒），上下键倍速经 Engine.time_scale 自动生效
const HERO_WALK_SPEED : float = 220.0
const HERO_WALK_MIN   : float = 0.3
const HERO_WALK_MAX   : float = 0.9
# 32×32 精灵脚底对齐节点中心（与局内 Unit 的 Sprite 偏移一致）
const HERO_SPRITE_OFFSET : Vector2 = Vector2(0, -8)

const EquipmentConfig = preload(Config.PATHS.EQUIPMENT_CONFIG_SCRIPT)

var current_day: int = 1
var map_data: MapLevelData
var selected_node: MapNode = null
var level_list: Array[MapData] = []
var _equipment_config_instance = null
var _detail_popup = null
var _info_ref_node : MapNode = null
var _ready_guard : bool = false

# ★ 节点点击防抖
var _is_loading_combat : bool = false

# ★ v4.6：节点战力评估缓存（node_id → PowerEvaluator 结果）
var _node_power_cache : Dictionary = {}

@onready var node_container = $NodeContainer
@onready var line_container = $NodeContainer/LineContainer
@onready var hero_avatar : AnimatedSprite2D = $NodeContainer/HeroAvatar
@onready var info_panel = $InfoPanel
@onready var info_label = $InfoPanel/InfoLabel
@onready var interrupt_btn = $BottomBar/InterruptButton
@onready var abandon_btn = $BottomBar/AbandonButton
@onready var day_label = $TopBar/DayLabel
# ★ v6.72ay：魂数量统一由 SoulDisplayManager 显示，TopBar 不再重复显示。
# ★ v6.72bc：地图（局内）本地金币标签已删（红框处），金币由右上角统一标签显示。
@onready var soul_fire_label = $TopBar/SoulFireLabel
# ★ v6.72：每日祝福已删除，ResonanceLabel 不再使用


func _apply_compact_theme():
	var t := Theme.new()

	t.set_font_size("font_size", "Button", FS_BUTTON)
	var btn_empty := StyleBoxEmpty.new()
	btn_empty.content_margin_left = 1
	btn_empty.content_margin_right = 1
	btn_empty.content_margin_top = 0
	btn_empty.content_margin_bottom = 0
	t.set_stylebox("normal", "Button", btn_empty)
	t.set_stylebox("hover", "Button", btn_empty)
	t.set_stylebox("pressed", "Button", btn_empty)
	t.set_stylebox("focus", "Button", btn_empty)
	t.set_stylebox("disabled", "Button", btn_empty)

	t.set_font_size("font_size", "Label", FS_LABEL)
	var label_empty := StyleBoxEmpty.new()
	t.set_stylebox("normal", "Label", label_empty)

	t.set_font_size("font_size", "LineEdit", FS_BUTTON)
	t.set_font_size("font_size", "OptionButton", FS_BUTTON)
	t.set_font_size("font_size", "PopupMenu", FS_SMALL)
	t.set_font_size("font_size", "TooltipLabel", FS_SMALL)
	t.set_font_size("font_size", "TooltipPanel", FS_SMALL)

	var tip_sb := StyleBoxFlat.new()
	tip_sb.bg_color = COL_TIP_BG
	tip_sb.content_margin_left = 3
	tip_sb.content_margin_right = 3
	tip_sb.content_margin_top = 1
	tip_sb.content_margin_bottom = 1
	t.set_stylebox("panel", "TooltipPanel", tip_sb)

	# 细滚动条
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

	_apply_theme_to_all_controls(self, t)


func _apply_theme_to_all_controls(node: Node, t: Theme) -> void:
	for child in node.get_children():
		if child is Control:
			(child as Control).theme = t
		_apply_theme_to_all_controls(child, t)


func _ready():
	if _ready_guard:
		print("警告：MapScene._ready 被重复调用，忽略")
		return
	_ready_guard = true

	_apply_compact_theme()

	print("=== MapScene _ready 开始 ===")
	Globals.is_map_mode = true

	if GameState.party.is_empty():
		print("队伍为空，返回营地")
		GameState.cached_map_level_data = null
		GameState.current_map_data = null
		GameState.map_snapshot.clear()
		GameState.interrupt_state = GameState.InterruptState.CAMP
		_save_game()
		get_tree().change_scene_to_file(Config.PATHS.CAMP)
		return

	LevelManager.current_day = GameState.current_day - 1

	if GameState.should_advance_day:
		GameState.should_advance_day = false
		GameState.resume_node_id = ""
		print("检测到 Boss 胜利，推进天数")
		var has_next = LevelManager.advance_day()
		print("advance_day 返回：", has_next)
		if not has_next:
			GameState.finish_cycle()

			var earned_soul = max(0, GameState.soul - GameState.cycle_start_soul)

			GameState.reset_for_new_cycle()
			GameState.map_snapshot.clear()
			GameState.interrupt_state = GameState.InterruptState.CAMP
			_save_game()

			await _show_cycle_reward(earned_soul)
			return

		current_day = LevelManager.current_day + 1
		GameState.current_day = current_day
		GameState.finish_day()

		GameState.map_snapshot.clear()
		print("新的一天，清空地图快照")

		level_list = LevelManager.get_current_day_levels()
		print("新的一天，当前 day=", current_day, " 关卡数：", level_list.size())

		generate_map(current_day)
		_save_game()
		_setup_ui()
		AnalyticsLogger.record_day_reached(current_day)
		return

	var day_to_load = GameState.current_day
	if day_to_load <= 0:
		day_to_load = LevelManager.current_day + 1
		GameState.current_day = day_to_load

	current_day = day_to_load
	level_list = LevelManager.get_current_day_levels()
	if level_list.is_empty():
		print("警告：当前天没有关卡数据，使用默认地图")
		var default_map = MapData.new()
		default_map.map_name = "默认战斗"
		level_list.append(default_map)

	if not GameState.map_snapshot.is_empty() \
			and GameState.map_snapshot.get("day", -1) == current_day:
		print("从快照恢复地图，天数：", current_day)
		_restore_map_from_snapshot()
	else:
		print("生成新地图，天数：", current_day)
		generate_map(current_day)

	GameState.interrupt_state = GameState.InterruptState.MAP
	_save_game()
	_setup_ui()
	update_all_displays()
	AnalyticsLogger.record_day_reached(current_day)
	print("MapScene _ready: temp_gold=", GameState.temp_gold)

	_detail_popup = load(Config.PATHS.ITEM_DETAIL_POPUP).instantiate()
	add_child(_detail_popup)
	_detail_popup.visible = false

	if not SoulFireManager.soul_fire_changed.is_connected(_on_soul_fire_changed):
		SoulFireManager.soul_fire_changed.connect(_on_soul_fire_changed)


func _save_game():
	if Globals.pending_save_slot != -1:
		SaveManager.save_game(Globals.pending_save_slot)
		Globals.pending_save_slot = -1
	else:
		SaveManager.auto_save()


func update_all_displays():
	if day_label:
		day_label.add_theme_font_size_override("font_size", FONT_SIZE)
	if soul_fire_label:
		soul_fire_label.add_theme_font_size_override("font_size", FONT_SIZE)

	var local_label = $TopBar/LocalResourcesLabel
	if local_label:
		local_label.add_theme_font_size_override("font_size", FONT_SIZE)
	var perm_label = $TopBar/PermanentResourcesLabel
	if perm_label:
		perm_label.add_theme_font_size_override("font_size", FONT_SIZE)

	_update_soul_fire_display()

	# ★ v4.5：显示死眠之钥
	var key_label = get_node_or_null("TopBar/KeyLabel")
	if key_label == null:
		key_label = Label.new()
		key_label.name = "KeyLabel"
		key_label.add_theme_font_size_override("font_size", FONT_SIZE)
		key_label.modulate = Color(1.0, 0.85, 0.3)
		$TopBar.add_child(key_label)

	if GameState.keys > 0:
		key_label.text = "🗝 钥匙: %d / 1" % GameState.keys
		key_label.visible = true
	else:
		key_label.visible = false


func update_gold_display():
	# ★ v6.72bc：金币由 SoulDisplayManager 在右上角统一显示（仅局内），此处保留函数签名兼容外部调用。
	pass


func update_soul_display():
	# ★ v6.72ay：魂数量由 SoulDisplayManager 统一显示，此处保留函数签名兼容外部调用。
	pass


# ---- 按钮回调 ----
func _on_interrupt_pressed():
	if GameState.cached_map_level_data:
		var err = ResourceSaver.save(GameState.cached_map_level_data, "user://map_cache.tres")
		print("保存地图缓存: ", "成功" if err == OK else "失败")

	GameState.interrupt_state = GameState.InterruptState.MAP
	_save_game()
	get_tree().change_scene_to_file(Config.PATHS.MAIN_MENU)


func _on_abandon_pressed():
	GameState.show_abandon_confirmation(self)


func _on_abandon_confirmed():
	GameState.abandon_and_return_to_camp()


func _on_cycle_complete():
	GameState.interrupt_state = GameState.InterruptState.CAMP
	_save_game()
	get_tree().change_scene_to_file(Config.PATHS.CAMP)


# ============================================================
#  ★ 主单位地图走位：起点 idle → 点击后走位 → 到位后再触发节点
# ============================================================

## 找起点空节点（生成/快照恢复后都应有）
func _get_start_node() -> MapNode:
	if not map_data:
		return null
	for node in map_data.nodes:
		if node.node_type == MapNode.NodeType.START:
			return node
	return null


## 当前应站立的节点：已访问节点里 layer 最大者；若都没访问过则站 START
func _get_hero_stand_node() -> MapNode:
	if not map_data:
		return null
	var stand : MapNode = _get_start_node()
	var best_layer : int = -2
	for node in map_data.nodes:
		if node.node_type == MapNode.NodeType.START or not node.is_visited:
			continue
		if node.layer > best_layer:
			best_layer = node.layer
			stand = node
	return stand


## 初始化主单位精灵：取本局主单位的 SpriteFrames，染成我方色，idle 站在当前节点
func _setup_hero_avatar():
	if hero_avatar == null:
		return
	var unit_name : String = GameState.main_unit_name
	if unit_name.is_empty() and not GameState.party.is_empty():
		unit_name = GameState.party[0].unit_name
	var frames : SpriteFrames = UnitDataManager.get_sprite_frames(unit_name) if unit_name != "" else null
	if frames == null:
		hero_avatar.visible = false
		return
	hero_avatar.visible = true
	hero_avatar.sprite_frames = frames
	_apply_hero_color()
	if frames.has_animation("idle"):
		hero_avatar.play("idle")
	# 首次摆位放在起点/已完成节点，避免停在 (0,0)
	_place_hero_at_current_node()


## 与局内 Unit.update_color 同款：spritesheet 主副色替换为我方队伍色
func _apply_hero_color():
	if hero_avatar == null:
		return
	var shader = preload(Config.PATHS.SHADER_REPLACE_COLOR)
	if shader == null:
		return
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("target_color_1", Config.SPRITESHEET_TARGET["primary"])
	mat.set_shader_parameter("target_color_2", Config.SPRITESHEET_TARGET["secondary"])
	var colors : Dictionary = Config.get_team_colors(0)
	mat.set_shader_parameter("assign_color_1", colors["primary"])
	mat.set_shader_parameter("assign_color_2", colors["secondary"])
	hero_avatar.material = mat


## 立即把角色放到当前应站立的节点（地图生成/恢复、战斗返回时调用）
func _place_hero_at_current_node():
	if hero_avatar == null or not is_inside_tree():
		return
	var stand : MapNode = _get_hero_stand_node()
	if stand == null:
		return
	var pos_map : Dictionary = _compute_node_positions()
	var p : Vector2 = pos_map.get(stand, stand.position)
	# 精灵上移 8px，脚底落在节点中心，避免盖住节点图标
	hero_avatar.position = p + HERO_SPRITE_OFFSET
	# 默认面朝右侧，避免沿用上次走位的翻转残留
	hero_avatar.flip_h = false


## 四方向动画名（与 Unit.direction_anim_name / MovementAnimator 同一口径）
func _hero_dir_anim(dir: Vector2) -> String:
	if dir == Vector2.ZERO:
		return "idle"
	if absf(dir.x) >= absf(dir.y):
		return "side"
	return "down" if dir.y > 0 else "up"


## 走位表演：按距离估时长，播放四方向动画，tween 受 Engine.time_scale 影响（上下键倍速）
func _walk_hero_to(target_pos: Vector2):
	if hero_avatar == null or not is_inside_tree():
		return
	# 中断恢复等场景可能先触发走位：确保精灵已初始化（会从当前节点重新落位）
	if hero_avatar.sprite_frames == null:
		_setup_hero_avatar()
	var from : Vector2 = hero_avatar.position
	# 传入的是节点中心，换算成精灵锚点位置（脚底对齐节点中心）
	var dest : Vector2 = target_pos + HERO_SPRITE_OFFSET
	var dir : Vector2 = dest - from
	var dist : float = dir.length()
	if dist < 1.0:
		hero_avatar.position = dest
		return
	var frames : SpriteFrames = hero_avatar.sprite_frames
	if frames != null:
		var anim : String = _hero_dir_anim(dir)
		if frames.has_animation(anim):
			hero_avatar.play(anim)
		# ★ 与局内 Unit.set_facing_direction 逐字同口径：只要 dir.x != 0 就按 x 翻面，
		#   与播放 side/up/down 无关（局内 play_animation 无条件沿用 facing_flip_h）。
		#   原始 side 帧朝左，向右走才 flip；斜向偏上/下（|x|<|y|）时也按 x 朝向翻，
		#   这样地图与局内四方向表现完全一致，不会"有的对有的不对"。
		if dir.x != 0.0:
			hero_avatar.flip_h = (dir.x > 0.0)
	# 普通 tween 默认受全局 time_scale 影响，不再 set_ignore_time_scale
	var tw := create_tween()
	tw.tween_property(hero_avatar, "position", dest, clampf(dist / HERO_WALK_SPEED, HERO_WALK_MIN, HERO_WALK_MAX))
	await tw.finished
	if not is_instance_valid(hero_avatar):
		return
	if frames != null and frames.has_animation("idle"):
		hero_avatar.play("idle")
		# ★ 与局内 Unit.play_animation 一致：idle 沿用最后一次朝向，不强制归零
		#   （idle 若非纯正面帧，强制朝右会让角色瞬间翻面）


func _draw_connections():
	for child in line_container.get_children():
		child.queue_free()
	if not map_data: return
	var pos_map : Dictionary = _compute_node_positions()
	var layout_w: float = _get_node_layout_width()
	for node in map_data.nodes:
		var from_pos : Vector2 = pos_map.get(node, node.position)
		for conn in node.connected_nodes:
			var to_pos : Vector2 = pos_map.get(conn, conn.position)
			# ★ 通往当前可选节点的边=橙色（与该节点描边同色）；走过的/走不了的=灰；其余未来路=白
			var color: Color = _edge_color(node, conn)
			var line: MapDashedLine = _create_directed_line(from_pos, to_pos, color, layout_w)
			# 记录这条边对应的两个节点，供访问状态变化后只刷新颜色（不重建曲线）
			if line != null:
				line.set_meta("edge_nodes", [node, conn])

func _create_directed_line(from_pos: Vector2, to_pos: Vector2, color: Color = Color.WHITE, layout_width: float = 320.0) -> MapDashedLine:
	# ★ 端点略微插进图标下方（内缩比半径小 2px），线头藏进图标 → 不出现两头断线
	var dir: Vector2 = (to_pos - from_pos).normalized()
	var half_size: float = MapConst.MAP_NODE_SIZE.x * 0.5
	var gap: float = maxf(0.0, _exit_gap_distance(dir, half_size, half_size) - 2.0)
	var start: Vector2 = from_pos + dir * gap
	var end: Vector2 = to_pos - dir * gap
	if start.distance_to(end) <= 1.0:
		return null
	# ★ 像素风实线曲线（自绘节点）
	var line := MapDashedLine.new()
	line.setup(start, end, color, MapConst.MAP_LINE_WIDTH)
	# ★ 弧度按水平位置取符号：左侧线向左外凸、右侧线向右外凸，整组呈圆拱扇形
	line.curve = MapConst.compute_line_curve(start, end, layout_width)
	line_container.add_child(line)
	return line

func _exit_gap_distance(dir: Vector2, hw: float, hh: float) -> float:
	var ax : float = abs(dir.x)
	var ay : float = abs(dir.y)
	if ax < 0.001:
		return hh
	if ay < 0.001:
		return hw
	return min(hw / ax, hh / ay)

func _get_node_description(node: MapNode) -> String:
	if node.node_type == MapNode.NodeType.QUESTION:
		return "未知领域/休整\n进入后随机触发事件"

	var type_name = MapConst.get_node_display_name(node.node_type)
	
	# 判断是否为战斗节点
	var is_combat = node.node_type in [
		MapNode.NodeType.NORMAL,
		MapNode.NodeType.ELITE,
		MapNode.NodeType.BOSS,
	]
	
	var map_name = ""
	if is_combat and node.map_data and node.map_data.map_name != "" and node.map_data.map_name != "默认地图":
		map_name = node.map_data.map_name

	# 构造第一行
	var base : String = ""
	if is_combat:
		if map_name != "":
			base = "%s/%s" % [type_name, map_name]
		else:
			base = type_name
	else:
		# 非战斗节点（休整节点）
		base = "%s/休整" % type_name

	# 后面拼接具体的描述
	match node.node_type:
		MapNode.NodeType.NORMAL:
			base += "\n普通战斗"
		MapNode.NodeType.ELITE:
			base += "\n精英战斗，敌人更强，奖励更好"
		MapNode.NodeType.FORGE:
			base += "\n遗物商店（购买/出售团队遗物与老虎机遗物，可刷新）"
		MapNode.NodeType.TREASURE:
			base += "\n金币 / 魂 / 遗物三选一"
		MapNode.NodeType.BOSS:
			base += "\nBoss战及丰厚奖励"
		MapNode.NodeType.CHAPEL:
			base += "\n英灵殿：转职 / 复活 / 献祭赋能（献祭单位超级化幸存者）"

	# 保留原有的战力评估等附加信息
	if node.map_data and node.map_data.scene and not node.is_visited:
		var pw = _get_node_power(node)
		var stars : int = int(pw.get("stars", 0))
		if stars > 0:
			var stars_str : String = PowerEvaluator.format_stars(stars)
			base += "\n战力评估：%s（%s）" % [stars_str, str(pw.get("label", ""))]

	if node.map_data and node.map_data.intensity > 0:
		var int_str : String = _intensity_display(node.map_data.intensity)
		if int_str != "":
			base += "\n强度：" + int_str

	# ★ v6.58：胜利目标从节点预读的 trigger 配置读（不再是 map_data 字段）
	if node.objective_type != MapData.ObjectiveType.ANNIHILATE:
		base += "\n★ 目标：" + _objective_display_name(node.objective_type)

	if node.map_data and node.map_data.max_waves > 1:
		base += "\n波次：" + str(node.map_data.max_waves)
		if node.map_data.reinforcement_count > 0:
			base += "（每波增援 " + str(node.map_data.reinforcement_count) + "）"

	if node.map_data and node.map_data.reward_multiplier > 1.0:
		base += "\n★ 高收益：奖励 ×%.1f" % node.map_data.reward_multiplier
	if node.map_data and node.map_data.intensity > 0:
		var enemy_lv : int = UnitSpawner.get_enemy_level(
			node.map_data.node_type, false, GameState.current_day, int(node.map_data.intensity))
		if enemy_lv > 1:
			base += "\n敌方等级：Lv%d" % enemy_lv

	return base

func _create_node_buttons():
	for child in node_container.get_children():
		if child is MapNodeButton:
			child.queue_free()
	if not map_data: return
	var pos_map : Dictionary = _compute_node_positions()
	for node in map_data.nodes:
		# ★ START 也生成图标按钮（mapscene_node_001.png，与其他节点同为 24×24）。
		#   按钮在 MapNodeButton 内被 disabled：不响应点击/悬停，描边固定灰色（相当于已走过）。
		#   主单位站在该图标上，靠绘制顺序压在其上方。
		var btn = MapNodeButton.new()
		btn.setup(node, self, pos_map.get(node, node.position))
		node_container.add_child(btn)

	# ★ 主单位精灵要在地图节点之上、UI 之下：把所有按钮加完后把角色移到容器末尾，
	#   靠绘制顺序盖住节点图标（不设 z_index，避免盖住 InfoPanel/BottomBar 等 UI）。
	if hero_avatar != null and hero_avatar.get_parent() == node_container:
		node_container.move_child(hero_avatar, node_container.get_child_count() - 1)


func _get_node_layout_width() -> float:
	if not is_inside_tree(): return 400.0
	var vp_node : Viewport = get_viewport()
	if vp_node == null: return 400.0
	var vp : Vector2 = vp_node.get_visible_rect().size
	return maxf(vp.x - 80.0, 200.0)


## ★ v6.29：从给定前沿节点沿 connected_nodes 向前传播，收集所有"当前路线还能走到"的未访问节点。
##   地图是有向分支图（底层起点→逐层向上→顶部分叉/汇合），不能用纯 layer 判断可选，
##   否则走了一条线，另一条平行线上更高层的节点仍会被点亮。返回 Dictionary<node, true>。
func _collect_reachable(frontier: Array) -> Dictionary:
	var reachable: Dictionary = {}
	if not map_data:
		return reachable
	var queue: Array = []
	for f in frontier:
		if f == null:
			continue
		for nxt in f.connected_nodes:
			if nxt != null and not nxt.is_visited and not reachable.has(nxt):
				reachable[nxt] = true
				queue.append(nxt)
	var qi: int = 0
	while qi < queue.size():
		var cur: MapNode = queue[qi]
		qi += 1
		for nxt in cur.connected_nodes:
			if nxt != null and not nxt.is_visited and not reachable.has(nxt):
				reachable[nxt] = true
				queue.append(nxt)
	return reachable


## ★ v6.29：按"连通路线"重算可选状态（替代旧的纯 layer 判断）。
##   前沿 = 已访问节点中 layer 最大的那批（当前路线末端）。
##   只有从前沿沿连线可达的节点才可能可选；不在可达集合里的未访问节点整条分支变灰（is_passed）。
func _update_availability(_start_node: MapNode):
	if not map_data:
		return
	for node in map_data.nodes:
		node.is_available = false
		node.is_passed = false

	# 已访问节点
	var visited: Array = []
	for node in map_data.nodes:
		if node.is_visited:
			visited.append(node)

	if visited.is_empty():
		# 开局：layer 0 起点全部可选
		for node in map_data.nodes:
			if node.layer == 0:
				node.is_available = true
		_update_buttons()
		_refresh_connection_colors()
		return

	# 前沿 = 已访问节点中 layer 最大者（当前路线末端）
	var frontier_layer: int = -1
	for node in visited:
		if node.layer > frontier_layer:
			frontier_layer = node.layer
	var frontier: Array = []
	for node in visited:
		if node.layer == frontier_layer:
			frontier.append(node)

	var reachable := _collect_reachable(frontier)

	# 不在当前路线可达集合里的未访问节点 → 整条分支灰掉
	for node in map_data.nodes:
		if not node.is_visited and not reachable.has(node):
			node.is_passed = true

	# 可达节点中只开放最靠前的一层（防止跨层跳选）
	var min_layer: int = 999999
	for node_v in reachable:
		var rn: MapNode = node_v
		if rn.layer < min_layer:
			min_layer = rn.layer
	for node_v in reachable:
		var rn: MapNode = node_v
		if rn.layer == min_layer:
			rn.is_available = true

	_update_buttons()
	_refresh_connection_colors()


## ★ 连线颜色口径（与节点描边同源）：
##   - 只有「角色当前站立节点 ↔ 下一步可到达节点」这条边 → 橙色（与节点描边同色）
##   - 从可到达节点再往下一层走的边 → 白色（未来路线，不橙）
##   - 走过的 / 走不了的分支 → 灰色
func _edge_color(a: MapNode, b: MapNode) -> Color:
	if a == null or b == null:
		return MapConst.MAP_LINE_COLOR
	# ★ 橙色只给「当前脚下 → 即将到达」这一条边；可到达节点往后的边不橙
	if _is_next_step_edge(a, b):
		return MapConst.MAP_AVAILABLE_COLOR
	return MapConst.MAP_LINE_PASSED_COLOR if _is_edge_dimmed(a, b) else MapConst.MAP_LINE_COLOR


## ★ 判断一条边是否是「当前路线末端 → 可到达的下一节点」。
##   前端 = 已访问节点中 layer 最大的那批（与 _update_availability 的前沿口径一致）；
##   开局无已访问节点时，前端 = START。只有前端与可用节点之间的边才橙；
##   从可用节点再往下一层延伸的边不算（那属于未来路线）。
func _is_next_step_edge(a: MapNode, b: MapNode) -> bool:
	if a == null or b == null:
		return false
	if a.is_available and _is_current_frontier(b):
		return true
	if b.is_available and _is_current_frontier(a):
		return true
	return false


func _is_current_frontier(node: MapNode) -> bool:
	if node == null or not map_data:
		return false
	var best_layer: int = -2
	var has_visited: bool = false
	for n in map_data.nodes:
		if n.node_type == MapNode.NodeType.START or not n.is_visited:
			continue
		has_visited = true
		if n.layer > best_layer:
			best_layer = n.layer
	if not has_visited:
		return node == _get_start_node()
	return node.is_visited and node.layer == best_layer


## ★ 连线变暗口径：走过的 / 走不了的分支变灰；未来路线与下一站保持亮色。
func _is_edge_dimmed(a: MapNode, b: MapNode) -> bool:
	if a == null or b == null:
		return false
	# ★ 下一站边（脚下→可到达）不算变灰；可到达节点往后的边按普通未来路线处理（白色）
	if _is_next_step_edge(a, b):
		return false
	# 两端都已走过 → 走过的边，变灰
	if a.is_visited and b.is_visited:
		return true
	# 任一端是不可达分支（已灰掉）→ 变灰
	if a.is_passed or b.is_passed:
		return true
	# 一端已访问、另一端未访问但不可选（如起点→首层）→ 视为走过，变灰
	if a.is_visited or b.is_visited:
		return true
	return false


## ★ 访问状态变化后，只刷新连线颜色（不重建曲线）。
func _refresh_connection_colors() -> void:
	for child in line_container.get_children():
		if not (child is MapDashedLine) or not child.has_meta("edge_nodes"):
			continue
		var edge: Array = child.get_meta("edge_nodes")
		if edge.size() < 2:
			continue
		var from_node: MapNode = edge[0] as MapNode
		var to_node: MapNode = edge[1] as MapNode
		if from_node == null or to_node == null:
			continue
		(child as MapDashedLine).set_color(_edge_color(from_node, to_node))


func _update_buttons():
	if not map_data: return
	if not is_inside_tree(): return
	var pos_map : Dictionary = _compute_node_positions()
	if pos_map.is_empty(): return
	for child in node_container.get_children():
		if child is MapNodeButton:
			var btn : MapNodeButton = child
			btn.setup(btn.map_node, self, pos_map.get(btn.map_node, btn.map_node.position))


## ★ v6.29：选中某节点后立即封锁其它路线（整条线，而非仅同层）——即时视觉反馈。
##   战斗/事件界面打开期间地图仍在背景，避免返回前其它分支还亮着可点。
func _lock_other_routes(selected: MapNode):
	if not map_data or selected == null:
		return
	var reachable := _collect_reachable([selected])
	for node in map_data.nodes:
		if node == selected or node.is_visited:
			continue
		if not reachable.has(node):
			node.is_available = false
			node.is_passed = true
	_update_buttons()
	_refresh_connection_colors()


func generate_map(day: int):
	print("=== generate_map 开始，day=", day, " temp_gold=", GameState.temp_gold)
	var gen_config : MapGenConfig = LevelManager.get_current_gen_config()
	map_data = MapGenerator.generate_day(day, level_list, gen_config, GameState.run_seed)
	print("[MapScene] 生成地图 day=%d run_seed=%d" % [day, GameState.run_seed])

	if map_data == null:
		push_error("[MapScene] 地图布局缺失，返回营地")
		GameState.interrupt_state = GameState.InterruptState.CAMP
		_save_game()
		get_tree().change_scene_to_file(Config.PATHS.CAMP)
		return

	# ★ v4.6：清空战力缓存
	_node_power_cache.clear()

	GameState.cached_map_level_data = map_data
	GameState.cached_day = day

	GameState.map_snapshot = MapSnapshot.serialize(map_data)
	print("地图快照已保存，节点数：", GameState.map_snapshot.get("nodes", []).size())

	# v4.5 埋点：统计本张地图的高收益节点数量
	for node in map_data.nodes:
		if node.map_data and node.map_data.reward_multiplier > 1.0:
			AnalyticsLogger.record_high_reward_node_available()

	_apply_visited_state()
	_draw_connections()
	_create_node_buttons()
	_update_availability(map_data.root_node)
	day_label.text = "第 %d 天" % day
	update_all_displays()
	_save_game()
	print("=== generate_map 结束，temp_gold=", GameState.temp_gold)


func _setup_ui():
	Globals.reset_battle_turn()
	info_panel.visible = false
	day_label.text = "第 %d 天" % current_day

	_update_map_background()
	_setup_hero_avatar()

	if MusicManager.config and MusicManager.config.map_music:
		MusicManager.play_music(MusicManager.config.map_music)
	_update_soul_fire_display()
	# ★ v6.72：每日祝福已删除，不再显示共鸣提示


func _restore_map_music():
	if not is_inside_tree(): return
	if MusicManager == null: return
	if MusicManager.config == null: return
	var mm : AudioStream = MusicManager.config.map_music
	if mm == null: return
	var player : AudioStreamPlayer = MusicManager.player
	if player == null: return
	if not player.is_inside_tree(): return
	if player.playing and player.stream == mm:
		return
	MusicManager.play_music(mm)


func _select_node_by_id(node_id: String):
	for child in node_container.get_children():
		if child is MapNodeButton and child.map_node and child.map_node.node_id == node_id:
			on_node_selected(child.map_node)
			break


# ============================================================
#  ★ 节点点击防抖
# ============================================================

## 走位 / 战斗 / 事件界面期间封锁全部节点的 hover 放大。
## 点击节点后 _is_loading_combat 置 true，直到从战场/事件返回才复位，
## MapNodeButton 通过该方法判断是否响应鼠标悬停。
func is_node_hover_locked() -> bool:
	return _is_loading_combat


func on_node_selected(node: MapNode):
	if _is_loading_combat:
		return
	if not node.is_available or node.is_visited or node.is_passed:
		return

	_is_loading_combat = true

	# ★ v6.29：选定节点后立即封锁其它整条分支——一条线只能走到底。
	#   战斗/事件界面打开期间地图仍在背景，避免返回前其它分支还亮着可点。
	#   返回地图时 _apply_visited_state + _update_availability 会按存档重算，不会残留错误状态。
	_lock_other_routes(node)

	var key = "%d_%d" % [node.position.x, node.position.y]

	var real_type : int = node.node_type
	if node.node_type == MapNode.NodeType.QUESTION and node.hidden_node_type != -1:
		real_type = node.hidden_node_type

	GameState.last_selected_node_type = real_type
	print("进入节点: ", key, " 类型: ", real_type)

	# v4.5 埋点：进入高收益节点
	if node.map_data and node.map_data.reward_multiplier > 1.0:
		AnalyticsLogger.record_high_reward_node_enter()

	if real_type in [
		MapNode.NodeType.NORMAL,
		MapNode.NodeType.ELITE,
		MapNode.NodeType.BOSS,
	]:
		GameState.current_node_key = key
	GameState.current_node_unlock_relics = node.unlock_relics.duplicate()
	GameState.current_node_unlock_units = node.unlock_units.duplicate()

	# ★ 主单位走位表演：走到目标节点、动画播完后再进入战场/事件
	var pos_map : Dictionary = _compute_node_positions()
	await _walk_hero_to(pos_map.get(node, node.position))
	if not is_inside_tree() or not is_instance_valid(node):
		return

	_load_combat_for_node(node)


func _load_combat_for_node(node: MapNode):
	var real_type : int = node.node_type
	if node.node_type == MapNode.NodeType.QUESTION and node.hidden_node_type != -1:
		real_type = node.hidden_node_type
		print("[MapScene] 问号节点解析为: ", real_type)

	match real_type:
		MapNode.NodeType.FORGE:
			_open_forge(node)
			return
		MapNode.NodeType.TREASURE:
			_open_treasure(node)
			return
		MapNode.NodeType.CHAPEL:
			_open_chapel(node)
			return

	var map_to_load = node.map_data
	if not map_to_load:
		# ★ 死锁修复：战斗节点却无 map_data（问号节点解析成战斗最常见），
		#   必须复位加载锁并清掉已写入的节点 key，否则地图所有节点永久点不动。
		push_warning("[MapScene] 节点 %d_%d 无 map_data，跳过战斗" % [node.position.x, node.position.y])
		_is_loading_combat = false
		GameState.current_node_key = ""
		# ★ 未真正进入节点，按存档重算可选状态，避免被灰掉的分支卡死
		_update_availability(map_data.root_node if map_data else null)
		return
	_load_combat(map_to_load)


func _open_forge(node: MapNode):
	print("=== 打开魂栈（熔铸单位）===")

	var key = "%d_%d" % [node.position.x, node.position.y]
	GameState.visited_nodes[key] = true
	node.is_visited = true
	node.is_available = false

	info_panel.visible = false
	_update_availability(map_data.root_node)
	_save_game()

	# ★ v6.5：魂栈沿用 EquipmentConfig，只保留「熔铸」页签
	var config = load(Config.PATHS.EQUIPMENT_CONFIG).instantiate()
	add_child(config)
	config.get_node("MainPanel").init(GameState.party, SaveManager.current_slot, EquipmentConfig.Mode.FORGE)
	config.tree_exited.connect(func(): _equipment_config_instance = null)
	await config.tree_exited
	if _equipment_config_instance != null:
		_equipment_config_instance = null

	if not is_inside_tree():
		return

	print("魂栈已关闭")
	_restore_map_music()
	GameState.current_node_key = ""
	_save_game()
	update_all_displays()
	_update_availability(map_data.root_node)
	_is_loading_combat = false


func _open_treasure(node: MapNode):
	print("=== 打开宝箱/事件 ===")

	var key = "%d_%d" % [node.position.x, node.position.y]
	GameState.visited_nodes[key] = true
	node.is_visited = true
	node.is_available = false

	info_panel.visible = false
	_update_availability(map_data.root_node)
	_save_game()

	var treasure_scene = load(Config.PATHS.TREASURE_UI)
	if not treasure_scene:
		push_error("Treasure UI 未找到: " + Config.PATHS.TREASURE_UI)
		_is_loading_combat = false
		return
	var treasure = treasure_scene.instantiate()
	add_child(treasure)
	treasure.setup(GameState.current_day)
	await treasure.closed

	if not is_inside_tree():
		return

	print("宝箱已关闭")
	_restore_map_music()
	_save_game()
	update_all_displays()
	_update_availability(map_data.root_node)
	_is_loading_combat = false


func _open_chapel(node: MapNode):
	print("=== 打开英灵殿（合并至英灵殿） ===")

	var key = "%d_%d" % [node.position.x, node.position.y]
	GameState.visited_nodes[key] = true
	node.is_visited = true
	node.is_available = false

	info_panel.visible = false
	_update_availability(map_data.root_node)
	_save_game()

	# ★ 改为加载 HeroShrineUI
	var scene = load(Config.PATHS.HERO_SHRINE_UI)
	if not scene:
		push_error("HeroShrineUI 未找到")
		_is_loading_combat = false
		return
	var ui = scene.instantiate()
	add_child(ui)

	# ★ 设为英灵殿模式，激活复活按钮
	ui.setup_as_chapel()

	await ui.closed

	if not is_inside_tree():
		return

	_restore_map_music()
	_save_game()
	update_all_displays()
	_update_availability(map_data.root_node)
	_is_loading_combat = false


func _open_chapel_revive_dialog(dead_units: Array, healed_count: int):
	var dlg := AcceptDialog.new()
	dlg.title = "英灵殿 · 复活"
	dlg.dialog_hide_on_ok = true
	dlg.ok_button_text = "离开"

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	dlg.add_child(vbox)

	var title := Label.new()
	var hint_text : String = "全队 HP 已回满"
	if healed_count > 0:
		hint_text += "（%d 人受益）" % healed_count
	title.text = hint_text + "\n选择要复活的一名单位（HP 回满）"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(title)

	for ud in dead_units:
		var btn := Button.new()
		btn.text = "%s（%s）" % [ud.display_name, UnitDataManager.get_unit_type_display_name(ud.unit_name)]
		btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
		btn.pressed.connect(_on_chapel_revive_unit.bind(ud.unit_name, ud.display_name, dlg))
		vbox.add_child(btn)

	add_child(dlg)
	dlg.popup_centered(Vector2(300, 220))


func _on_chapel_revive_unit(unit_name: String, display_name: String, dlg: Window):
	# ★ v6.66：复活统一 400G（资源成本代替次数限制）
	var res: Dictionary = GameState.revive_unit_with_cost(unit_name, display_name)
	if bool(res.get("ok", false)):
		SaveManager.auto_save()
		if is_instance_valid(dlg):
			dlg.queue_free()
		Globals.show_confirm(
			self,
			"%s 已在英灵殿的祝福中复活！\nHP 全满。\n花费 %dG。" % [display_name, int(res.get("cost", 0))],
			"确定",
			"",
			func(): pass,
			func(): pass,
			false
		)
		update_all_displays()
	else:
		Globals.show_confirm(self, str(res.get("reason", "复活失败")), "确定", "", func(): pass, func(): pass, false)


func _load_combat(map_data_arg: MapData):
	if not map_data_arg:
		map_data_arg = _create_default_map()
	elif not map_data_arg.scene:
		map_data_arg = _create_default_map()
	print("加载战斗场景: ", map_data_arg.map_name)
	GameState.current_map_data = map_data_arg
	Globals.reset_all_game_state()
	get_tree().change_scene_to_file(Config.PATHS.LOADING)


func _create_default_map() -> MapData:
	var map = MapData.new()
	map.map_name = "备用地图"
	map.map_size = MapConst.DEFAULT_MAP_SIZE
	return map


func get_selected_node_id() -> String:
	if selected_node:
		return selected_node.node_id
	return ""


func _apply_visited_state():
	print("_apply_visited_state 被调用，visited_nodes 大小：", GameState.visited_nodes.size())
	if not map_data:
		print("map_data 为空")
		return
	var visited_keys = GameState.visited_nodes.keys()
	print("visited_keys: ", visited_keys)
	for node in map_data.nodes:
		# ★ START 只作主单位站位，不参与访问/可选状态
		if node.node_type == MapNode.NodeType.START:
			node.is_visited = false
			node.is_available = false
			node.is_passed = false
			continue
		var key = "%d_%d" % [node.position.x, node.position.y]
		if GameState.visited_nodes.has(key):
			node.is_visited = true
			node.is_available = false
			print("标记节点", key, "为已访问")
		else:
			node.is_visited = false
			node.is_available = false
			node.is_passed = false
	var visited_count = 0
	for node in map_data.nodes:
		if node.is_visited:
			visited_count += 1
	print("实际已访问节点数：", visited_count)


func _on_config_btn_pressed():
	# ★ v6.4：地图装备界面恢复 EquipmentConfig（可拖拽装备 / 遗物位置），
	#   但技能词条已在开局 roll 时锁定，不再允许拖拽或特技库替换。
	if _equipment_config_instance != null and is_instance_valid(_equipment_config_instance):
		_equipment_config_instance.show()
		_equipment_config_instance.move_to_front()
		return

	var config = load(Config.PATHS.EQUIPMENT_CONFIG).instantiate()
	add_child(config)
	_equipment_config_instance = config
	config.get_node("MainPanel").init(GameState.party, SaveManager.current_slot, EquipmentConfig.Mode.MAP)
	config.tree_exited.connect(func(): _equipment_config_instance = null)


func show_item_detail(item_id: String):
	if _detail_popup:
		_detail_popup.show_item(item_id)
		_detail_popup.visible = true


func hide_item_detail():
	if _detail_popup:
		_detail_popup.visible = false


func _apply_unified_font_size():
	if day_label:
		day_label.add_theme_font_size_override("font_size", FONT_SIZE)
	var local_label = $TopBar/LocalResourcesLabel
	if local_label:
		local_label.add_theme_font_size_override("font_size", FONT_SIZE)
	var perm_label = $TopBar/PermanentResourcesLabel
	if perm_label:
		perm_label.add_theme_font_size_override("font_size", FONT_SIZE)


func _restore_map_from_snapshot():
	map_data = MapSnapshot.deserialize(GameState.map_snapshot)
	if not map_data:
		print("快照恢复失败，生成新地图")
		generate_map(current_day)
		return

	# ★ v4.6：清空战力缓存
	_node_power_cache.clear()

	_validate_restored_map_data(map_data)

	GameState.cached_map_level_data = map_data
	GameState.cached_day = current_day
	_apply_visited_state()
	_draw_connections()
	_create_node_buttons()
	if map_data and map_data.root_node:
		_update_availability(map_data.root_node)
	else:
		_update_buttons()

	if GameState.resume_node_id != "":
		_select_node_by_id(GameState.resume_node_id)
		GameState.resume_node_id = ""

	day_label.text = "第 %d 天" % current_day
	update_all_displays()
	_save_game()


func _validate_restored_map_data(md: MapLevelData):
	if md == null:
		return

	var level_pool : Dictionary = {}
	for m in LevelManager.get_current_day_levels():
		if m and m.map_name != "":
			level_pool[m.map_name] = m

	for node in md.nodes:
		if node.node_type in [
			MapNode.NodeType.START,
			MapNode.NodeType.FORGE,
			MapNode.NodeType.TREASURE,
			MapNode.NodeType.CHAPEL,
		]:
			continue

		if node.map_data == null:
			var fallback = _find_map_by_type(node.node_type)
			if fallback:
				node.map_data = fallback
				print("[MapScene] 节点 %s 无地图，补默认：%s" % [node.node_id, fallback.map_name])
			continue

		if node.map_data.scene != null:
			continue

		var map_name : String = node.map_data.map_name
		if map_name != "" and level_pool.has(map_name):
			node.map_data = level_pool[map_name]
			print("[MapScene] 节点 %s 补全地图：%s" % [node.node_id, map_name])
		else:
			print("[MapScene] 警告：节点 %s 地图缺失且无法找回（%s）" % [node.node_id, map_name])


func _find_map_by_type(node_type: int) -> MapData:
	for m in LevelManager.get_current_day_levels():
		if m and m.node_type == node_type:
			return m
	for m in LevelManager.get_current_day_levels():
		if m and m.node_type == MapNode.NodeType.NORMAL:
			return m
	return null


# ============================================================
#  三天结算
# ============================================================
func _show_cycle_reward(earned_soul: int):
	var reward_items: Array = []

	var summary = Globals.get_reward_summary()
	if not summary:
		push_error("MapScene: 无法获取 RewardSummaryUI 实例，直接进营地")
		_on_cycle_complete()
		return

	summary.setup_reward(0, earned_soul, reward_items, true, "本轮结算")
	summary.open()
	await summary.confirmed
	summary.close()

	_on_cycle_complete()


# ============================================================
#  节点信息悬浮
# ============================================================
func show_node_info(node: MapNode) -> void:
	if not info_panel or not info_label:
		return
	if not node:
		return
	info_label.text = _get_node_description(node)
	info_panel.visible = true


func hide_node_info() -> void:
	if info_panel:
		info_panel.visible = false
	_info_ref_node = null

# ★ v4.6：战力评估（带缓存）
func _get_node_power(node: MapNode) -> Dictionary:
	if node == null:
		return {}
	if _node_power_cache.has(node.node_id):
		return _node_power_cache[node.node_id]
	var result : Dictionary = PowerEvaluator.evaluate_map_node(node.map_data)
	_node_power_cache[node.node_id] = result
	return result


func _objective_display_name(t: int) -> String:
	match t:
		MapData.ObjectiveType.CAPTURE: return "占领"
		MapData.ObjectiveType.FLAG: return "夺旗"
		MapData.ObjectiveType.ASSAULT: return "突进"
		_: return "全灭"


func _intensity_display(intensity: int) -> String:
	match intensity:
		1: return "I"
		2: return "II"
		3: return "III"
		_: return ""


func _compute_node_positions() -> Dictionary:
	var pos_map : Dictionary = {}
	if not map_data: return pos_map
	if not is_inside_tree(): return pos_map
	var vp_node : Viewport = get_viewport()
	if vp_node == null: return pos_map

	var max_layer : int = 0
	for n in map_data.nodes:
		if n.node_type == MapNode.NodeType.START:
			continue
		max_layer = maxi(max_layer, n.layer)

	var vp : Vector2 = vp_node.get_visible_rect().size
	var canvas_width : float = _get_node_layout_width()

	# ★ 起点作为"虚拟第 -1 层"参与整体布局，虚拟 max_layer +1。
	var has_start : bool = _get_start_node() != null
	var extra_layer : int = 1 if has_start else 0
	var virtual_max_layer : int = max_layer + extra_layer

	# ★ 上下铺开：最顶层节点中心 y_top，起点（无 START 时为最底层战斗节点）中心 y_start。
	#   底栏 offset_top=211、高约 29px（视口 240）→ 底栏顶 y≈211。
	#   战斗层 0..max_layer 加 START 共 max_layer+2 个中心点，等距 (max_layer+1) 段，
	#   节点群自然铺满 y_top..y_start，不再挤在中间一小条。
	#   每格中心 = top_offset + (virtual_max_layer - layer + 0.5) * layer_height。
	var top_margin : float = 18.0
	var bottom_bar_top : float = vp.y - 29.0
	var y_top : float = top_margin + 12.0
	var y_start : float = bottom_bar_top - 20.0
	var span : int = maxi(max_layer + extra_layer, 1)
	var layer_height : float = (y_start - y_top) / float(span)
	layer_height = clampf(layer_height, 22.0, 80.0)
	var top_coeff : float = float(extra_layer) + 0.5
	var top_offset : float = y_top - top_coeff * layer_height

	var by_layer : Dictionary = {}
	for n in map_data.nodes:
		if not by_layer.has(n.layer):
			by_layer[n.layer] = []
		by_layer[n.layer].append(n)

	# ★ v6.56：菱形对称布局——横向分布走 MapConst 共用函数，与地图编辑器统一
	for layer_key in by_layer:
		var arr : Array = by_layer[layer_key]
		var cnt : int = arr.size()
		for i in range(cnt):
			var n : MapNode = arr[i]
			if n.node_type == MapNode.NodeType.START:
				continue
			var px : float = MapConst.compute_layer_node_x(i, cnt, canvas_width, MapConst.MAP_NODE_SIZE.x)
			# ★ 长斜线修正：叠加生成器算出的横向微调，把长线两端往中间聚拢（预览/局内同一来源）
			px += n.display_offset_x
			var py : float = MapConst.compute_layer_node_y(n.layer, virtual_max_layer, top_offset, layer_height)
			# ★ 个体随机抖动：打破机械对称，让节点位置更自然（幅度远小于间距，不影响可读性）
			pos_map[n] = Vector2(px, py) + n.display_jitter

	# ★ START 节点：居中，位于首层节点下方一整层（layer=-1），作为主单位初始站位。
	for n in map_data.nodes:
		if n.node_type != MapNode.NodeType.START:
			continue
		var start_x : float = canvas_width * 0.5
		var start_y : float = MapConst.compute_layer_node_y(-1, virtual_max_layer, top_offset, layer_height)
		pos_map[n] = Vector2(start_x, start_y)
		break
	return pos_map


func _on_soul_fire_changed(_c: int, _m: int):
	_update_soul_fire_display()


func _update_soul_fire_display():
	if not soul_fire_label: return
	var cur : int = SoulFireManager.current
	var mx : int = SoulFireManager.get_max_carried()
	soul_fire_label.text = "魂火: %d / %d" % [cur, mx]


# ★ v6.72：每日祝福 _show_resonance_hint 已删除

func _show_floating_toast(text : String):
	var toast := Label.new()
	toast.text = text
	toast.add_theme_font_size_override("font_size", 10)
	toast.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	toast.add_theme_color_override("font_outline_color", Color.BLACK)
	toast.add_theme_constant_override("outline_size", 3)
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.size = Vector2(400, 20)
	toast.position = Vector2(0, 60)
	add_child(toast)
	var tw := create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(toast, "modulate:a", 0.0, 0.3).set_delay(2.0)
	tw.tween_callback(func():
		if is_instance_valid(toast): toast.queue_free()
	)


func _show_bottom_hint(text: String):
	var hint := Label.new()
	hint.text = text
	hint.add_theme_font_size_override("font_size", 7)
	hint.add_theme_color_override("font_color", Color(0.75, 0.72, 0.55))
	hint.add_theme_color_override("font_outline_color", Color.BLACK)
	hint.add_theme_constant_override("outline_size", 1)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.anchor_left = 0.5
	hint.anchor_right = 0.5
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = -120
	hint.offset_right = 120
	hint.offset_top = -22
	hint.offset_bottom = -10
	hint.modulate = Color(1, 1, 1, 0)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)

	var tw := create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(hint, "modulate:a", 1.0, 0.15)
	tw.tween_interval(1.5)
	tw.tween_property(hint, "modulate:a", 0.0, 0.4)
	tw.tween_callback(func():
		if is_instance_valid(hint):
			hint.queue_free()
	)


func _update_map_background():
	var bg_rect = get_node_or_null("Background")
	if bg_rect == null:
		return

	var bg_path : String = "res://content/images/ui/mapui_scene_%03d.png" % current_day

	var tex_rect : TextureRect = bg_rect.get_node_or_null("MapBgTexture")
	if tex_rect == null:
		tex_rect = TextureRect.new()
		tex_rect.name = "MapBgTexture"
		tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg_rect.add_child(tex_rect)

	if ResourceLoader.exists(bg_path):
		tex_rect.texture = load(bg_path)
		tex_rect.visible = true
	else:
		tex_rect.visible = false
