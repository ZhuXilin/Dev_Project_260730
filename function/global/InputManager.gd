extends Node

enum Phase {
	IDLE,
	SETTING,
	DRAGGING_MOVE,
}

var selected_unit : Unit = null
var interaction_phase : Phase = Phase.IDLE


## ★ v7.15：外部关闭设置菜单后，同步重置交互阶段，避免卡在 SETTING 无法再打开菜单。
func clear_setting_phase() -> void:
	if interaction_phase == Phase.SETTING:
		interaction_phase = Phase.IDLE
		current_empty_cell = Vector2i(-1, -1)

var current_highlight_cells : Dictionary = {}
var current_empty_cell : Vector2i = Vector2i(-1, -1)
var current_move_attack_targets : Dictionary = {}
var pending_attack_cells : Dictionary = {}

var ui_manager : UIManager = null

# 滚轮循环基准
var _last_wheel_unit : Unit = null
var _last_wheel_time_ms : int = 0
const WHEEL_CHAIN_WINDOW_MS : int = 1000

# 滚轮节流 + 累积
var _wheel_cooldown_active : bool = false

# ★ v7.05：聚焦过渡锁——从点击菜单单位到鼠标 warp 到地图单位期间，禁止光标响应旧位置，避免跳动。
var _focus_lock_active : bool = false
var _wheel_pending_steps : int = 0
var _warp_serial : int = 0
const WHEEL_COOLDOWN_MS : int = 220


func is_wheel_cooldown() -> bool:
	return _wheel_cooldown_active


## ★ v7.05：聚焦过渡期间光标是否应禁用（滚轮冷却 或 菜单聚焦 warp 中）。
func is_focus_lock() -> bool:
	return _wheel_cooldown_active or _focus_lock_active


func handle_click(clicked_cell: Vector2i):
	if not TurnManager.is_battle_ready():
		return
	if TurnManager.is_game_over or TurnManager.is_moving:
		return
	if Globals.is_transitioning or Globals.is_fading:
		return
	if TurnManager.current_turn_team != TurnManager.Team.PLAYER:
		return

	var clicked_unit = UnitManager.get_unit_at_cell(clicked_cell)
	if clicked_unit != null:
		return

	if interaction_phase == Phase.SETTING:
		current_empty_cell = clicked_cell
		return

	if selected_unit != null:
		selected_unit = null
		interaction_phase = Phase.IDLE

	SignalBus.request_show_setting.emit()
	SoundManager.play_select_sound()
	interaction_phase = Phase.SETTING
	SignalBus.request_clear_highlight.emit()
	current_empty_cell = clicked_cell


func _handle_right_click():
	if not TurnManager.is_battle_ready():
		return
	# ★ 核心修复：任何动画表演、过场、AI行动期间，直接拦截右键！
	if Globals.is_performing_action or Globals.is_transitioning or Globals.is_fading or TurnManager.is_moving or TurnManager.is_ai_moving:
		return

	if interaction_phase == Phase.SETTING:
		SignalBus.request_setting_right_click.emit()
		return
	# ... (后面保持原样)

	if selected_unit != null and is_instance_valid(selected_unit):
		SoundManager.play_cancel_sound()
		SignalBus.request_hint_override.emit("已取消选中", 1.0)
		SignalBus.request_clear_highlight.emit()
		SignalBus.request_clear_highlight_unit.emit()
		SignalBus.request_hide_info.emit()
		selected_unit = null
		interaction_phase = Phase.IDLE
		return

	var m : Unit = TurnManager.last_moved_unit
	# ★ 核心修复：只有在【未攻击】【未行动】【仍可行动】的情况下，才允许撤销移动
	if m != null and is_instance_valid(m) and m.has_moved and not m.has_attacked and not m.has_acted and m.can_act_this_turn:
		SoundManager.play_cancel_sound()
		TurnManager.cancel_movement(m)
		SignalBus.request_hint_override.emit("已撤销操作", 1.0)
		SignalBus.request_clear_highlight.emit()
		SignalBus.request_clear_highlight_unit.emit()
		SignalBus.request_hide_info.emit()
		selected_unit = null
		interaction_phase = Phase.IDLE
		return

	SignalBus.request_clear_highlight.emit()
	SignalBus.request_clear_highlight_unit.emit()
	SignalBus.request_hide_info.emit()
	interaction_phase = Phase.IDLE


func handle_wheel(delta: int):
	if Globals.is_dialogue_active:
		return
	if Globals.is_transitioning or Globals.is_fading:
		return
	if TurnManager.current_turn_team != TurnManager.Team.PLAYER:
		return
	if TurnManager.is_moving or TurnManager.is_ai_moving:
		return
	if Globals.is_performing_action:
		return
	if interaction_phase == Phase.DRAGGING_MOVE:
		return

	if interaction_phase == Phase.SETTING:
		SignalBus.request_hide_setting.emit()
		SignalBus.request_hide_info.emit()
		interaction_phase = Phase.IDLE
		current_empty_cell = Vector2i(-1, -1)

	# 冷却期内：累积方向，不执行切换
	if _wheel_cooldown_active:
		_wheel_pending_steps += delta
		return

	_wheel_step(delta)


func _wheel_step(delta: int):
	var units = UnitManager.unit_list.filter(func(u):
		return u.unit_stats.team_id == 0 and u.hit_points > 0
	)
	if units.is_empty():
		return

	units.sort_custom(func(a, b):
		if a.grid_cell.y != b.grid_cell.y:
			return a.grid_cell.y < b.grid_cell.y
		return a.grid_cell.x < b.grid_cell.x
	)

	var bf = get_node_or_null("/root/Battlefield")

	var now_ms := Time.get_ticks_msec()
	var elapsed := now_ms - _last_wheel_time_ms
	_last_wheel_time_ms = now_ms

	var base_idx : int = -1

	var use_last_as_base : bool = (
		elapsed < WHEEL_CHAIN_WINDOW_MS
		and _last_wheel_unit != null
		and is_instance_valid(_last_wheel_unit)
		and _last_wheel_unit in units
	)

	if use_last_as_base:
		base_idx = units.find(_last_wheel_unit)
	else:
		var hover_unit : Unit = null
		if bf and bf.has_method("world_to_grid"):
			var cell = bf.world_to_grid(bf.get_global_mouse_position())
			hover_unit = UnitManager.get_unit_at_cell(cell)
		if hover_unit != null and hover_unit in units:
			base_idx = units.find(hover_unit)
		elif _last_wheel_unit != null and is_instance_valid(_last_wheel_unit) and _last_wheel_unit in units:
			base_idx = units.find(_last_wheel_unit)

	# 兜底：防止 base_idx 为 -1 时索引错乱
	if base_idx < 0:
		base_idx = 0

	var new_idx = base_idx + delta
	if new_idx < 0:
		new_idx = units.size() - 1
	elif new_idx >= units.size():
		new_idx = 0

	var new_unit = units[new_idx]
	_last_wheel_unit = new_unit

	# ★ v7.01：滚轮与队伍查看统一走 focus_unit（选中逻辑 + 视觉），不再各自一套。
	focus_unit(new_unit)

	# 开启冷却
	_wheel_cooldown_active = true
	_wheel_cooldown_async()


## ★ v7.01：聚焦单位的统一入口——滚轮选中、队伍查看点击都调用它。
## 不设 selected_unit：靠悬停（CursorController）驱动信息面板，因此不需要右键取消。
## 视觉与旧滚轮逻辑完全一致：清高亮 + 点击音效 + 相机平滑移动 + 延迟 warp 鼠标到单位中心。
func focus_unit(unit: Unit, lock_cursor: bool = false) -> void:
	if unit == null or not is_instance_valid(unit):
		return

	# ★ v7.05：菜单点击聚焦时开启过渡锁——鼠标还在菜单位置，关闭菜单后到 warp 完成前
	#   若响应旧位置会闪一下其他格子/单位的信息面板，产生"跳动"。滚轮调用不走这里（已有 wheel 冷却）。
	if lock_cursor:
		_focus_lock_active = true

	# 清理旧状态，改由悬停驱动面板
	selected_unit = null
	interaction_phase = Phase.IDLE
	current_highlight_cells = {}
	current_move_attack_targets = {}
	current_empty_cell = Vector2i(-1, -1)
	SignalBus.request_clear_highlight.emit()

	SoundManager.play_select_sound()

	var bf = get_node_or_null("/root/Battlefield")
	if bf:
		var camera = bf.get_node_or_null("Camera2D")
		if camera:
			# ★ v7.09：相机暂停由 Battlefield._process 依据 is_focus_lock() 每帧统一设置，
			#   这里只做平滑移动（tween 不受 paused 影响，照常执行）。
			if camera.has_method("smooth_move_to"):
				camera.smooth_move_to(unit.global_position, 0.2, false)
			elif camera.has_method("force_position"):
				camera.force_position(unit.global_position)

	_delayed_warp_mouse_to_unit(unit, lock_cursor)


# ============================================================
#  ★ v7.44：地图效果格聚焦展示（地图 HP 格 / 灰烬地块伤害）
#  把镜头和光标移到目标格，展示期间锁住玩家操作，结束后恢复。
#  与 focus_unit 不同：这里走 Globals.map_effect_focus_cell 固定光标显示，
#  不能用 is_focus_lock（那会让 CursorController 隐藏光标，玩家看不到位置）。
#  用法：await begin_map_effect_focus(cell) → 播放跳字/音效 → await 展示时长 → end_map_effect_focus()
# ============================================================
var _map_effect_focus_depth : int = 0
var _map_effect_focus_prev_transitioning : bool = false


func begin_map_effect_focus(cell: Vector2i) -> void:
	if cell == Vector2i(-1, -1):
		return
	if _map_effect_focus_depth == 0:
		_map_effect_focus_prev_transitioning = Globals.is_transitioning
	_map_effect_focus_depth += 1

	# 清掉旧选中/高亮，避免上一格的残留把注意力拉走
	selected_unit = null
	interaction_phase = Phase.IDLE
	current_highlight_cells = {}
	current_empty_cell = Vector2i(-1, -1)
	SignalBus.request_clear_highlight.emit()

	Globals.map_effect_focus_cell = cell
	Globals.is_transitioning = true

	var bf = get_node_or_null("/root/Battlefield")
	if bf == null:
		return
	var world_pos : Vector2 = bf.grid_to_world(cell)
	var camera = bf.get_node_or_null("Camera2D")
	if camera != null and camera.has_method("smooth_move_to"):
		camera.smooth_move_to(world_pos, 0.18, true, true)  # 到位后恢复鼠标跟随，且不受倍速影响

	# 等相机到位再 warp，保证光标落在目标格的屏幕中心
	await get_tree().create_timer(0.2, true, false, true).timeout
	if not is_instance_valid(self) or not is_instance_valid(bf) or Globals.map_effect_focus_cell != cell:
		return
	bf.get_viewport().warp_mouse(bf.get_viewport().get_canvas_transform() * world_pos)


func end_map_effect_focus() -> void:
	if _map_effect_focus_depth <= 0:
		return
	_map_effect_focus_depth -= 1
	if _map_effect_focus_depth > 0:
		return
	Globals.map_effect_focus_cell = Vector2i(-1, -1)
	# 只恢复自己改过的标志：回合切换链原本就锁着，不能在这里提前解锁
	Globals.is_transitioning = _map_effect_focus_prev_transitioning


func _wheel_cooldown_async():
	await get_tree().create_timer(WHEEL_COOLDOWN_MS / 1000.0, true, false, true).timeout

	if not is_instance_valid(self):
		return

	_wheel_cooldown_active = false

	# 冷却结束：如果期间累积了方向，一次性跳到目标
	if _wheel_pending_steps != 0:
		var steps = _wheel_pending_steps
		_wheel_pending_steps = 0
		_wheel_step(steps)


## 延迟把物理鼠标移动到单位的**格子中心**
func _delayed_warp_mouse_to_unit(target_unit: Unit, unlock_after: bool = false):
	if target_unit == null or not is_instance_valid(target_unit):
		_resume_camera_after_focus()
		if unlock_after: _focus_lock_active = false
		return

	_warp_serial += 1
	var my_serial = _warp_serial

	# CameraController.smooth_move_to 时长 0.2s，多留一帧余量
	await get_tree().create_timer(0.22, true, false, true).timeout

	# 期间如果又触发了新的 warp，本次直接作废（新 warp 会负责恢复相机/解锁，这里不能动）
	if my_serial != _warp_serial:
		return
	if not is_instance_valid(self):
		_resume_camera_after_focus()
		if unlock_after: _focus_lock_active = false
		return
	if not is_instance_valid(target_unit):
		_resume_camera_after_focus()
		if unlock_after: _focus_lock_active = false
		return

	# ★ 修复：直接使用 global_position，这就是格子中心
	# 之前加了 Vector2(0, -8) 导致鼠标飘到格子上方，触发了地形面板而不是单位面板
	var screen_pos: Vector2 = get_viewport().get_canvas_transform() * target_unit.global_position
	get_viewport().warp_mouse(screen_pos)

	# ★ v7.09：warp 完成后才恢复相机——此时鼠标已在新位置（单位中心），
	#   边缘滚动不会再按旧菜单位置把相机推走，消除"上下跳动"。
	_resume_camera_after_focus()

	# ★ v7.05：warp 完成后解锁。延后一帧，让 warp 后的鼠标位置先被 CursorController 读到，
	#   避免解锁瞬间仍读到旧位置而闪一下。
	if unlock_after:
		await get_tree().process_frame
		_focus_lock_active = false


## ★ v7.09：warp 完成后恢复相机鼠标跟随模式。
##   相机 paused 由 Battlefield._process 依据 is_focus_lock() 自动解除，这里不重复设置。
func _resume_camera_after_focus() -> void:
	var bf = get_node_or_null("/root/Battlefield")
	if bf == null:
		return
	var camera = bf.get_node_or_null("Camera2D")
	if camera != null and camera.has_method("follow_mouse"):
		camera.follow_mouse()


func handle_input(event: InputEvent, _map_grid_size: Vector2i, _cell_size: int):
	if TurnManager.is_game_over or TurnManager.is_moving:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_handle_right_click()
		return
