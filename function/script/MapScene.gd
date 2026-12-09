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
			# ★ 两端节点都访问过 = 玩家走过的边 → 灰色；其余（含当前可选）→ 白色
			var passed: bool = node.is_visited and conn.is_visited
			var color: Color = MapConst.MAP_LINE_PASSED_COLOR if passed else MapConst.MAP_LINE_COLOR
			var line: MapDashedLine = _create_directed_line(from_pos, to_pos, color, layout_w)
			# 记录这条边对应的两个节点，供访问状态变化后只刷新颜色（不重建曲线）
			if line != null:
				line.set_meta("edge_nodes", [node, conn])

func _create_directed_line(from_pos: Vector2, to_pos: Vector2, color: Color = Color.WHITE, layout_width: float = 320.0) -> MapDashedLine:
	# ★ 端点从节点中心内缩到图标边缘，虚线不插进图标里
	var dir: Vector2 = (to_pos - from_pos).normalized()
	var half_size: float = MapConst.MAP_NODE_SIZE.x * 0.5
	var gap: float = _exit_gap_distance(dir, half_size, half_size) + 2.0
	var start: Vector2 = from_pos + dir * gap
	var end: Vector2 = to_pos - dir * gap
	if start.distance_to(end) <= 1.0:
		return null
	# ★ 杀戮尖塔式柔和虚线曲线（自绘节点，Godot 4.7 的 Line2D 无内置 dashed）
	var line := MapDashedLine.new()
	line.setup(start, end, color, MapConst.MAP_LINE_WIDTH)
	line.dash_on = MapConst.MAP_LINE_DASH_ON
	line.dash_off = MapConst.MAP_LINE_DASH_OFF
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
		var btn = MapNodeButton.new()
		btn.setup(node, self, pos_map.get(node, node.position))
		node_container.add_child(btn)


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


## ★ 访问状态变化后，只刷新连线颜色（不重建曲线）：两端都 visited → 灰，其余 → 白。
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
		var passed: bool = from_node.is_visited and to_node.is_visited
		(child as MapDashedLine).set_color(
			MapConst.MAP_LINE_PASSED_COLOR if passed else MapConst.MAP_LINE_COLOR
		)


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
		max_layer = maxi(max_layer, n.layer)

	var vp : Vector2 = vp_node.get_visible_rect().size
	var canvas_width : float = _get_node_layout_width()
	var layer_count : int = max_layer + 1

	var top_margin : float = 40.0
	var bottom_margin : float = 50.0
	var available_h : float = vp.y - top_margin - bottom_margin

	var layer_height : float = available_h / float(layer_count)
	layer_height = clampf(layer_height, 40.0, 200.0)

	var total_h : float = layer_count * layer_height
	var top_offset : float = top_margin + (available_h - total_h) / 2.0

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
			var px : float = MapConst.compute_layer_node_x(i, cnt, canvas_width, MapConst.MAP_NODE_SIZE.x)
			# ★ 长斜线修正：叠加生成器算出的横向微调，把长线两端往中间聚拢（预览/局内同一来源）
			px += n.display_offset_x
			var py : float = MapConst.compute_layer_node_y(n.layer, max_layer, top_offset, layer_height)
			# ★ 个体随机抖动：打破机械对称，让节点位置更自然（幅度远小于间距，不影响可读性）
			pos_map[n] = Vector2(px, py) + n.display_jitter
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
