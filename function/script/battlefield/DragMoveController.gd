class_name DragMoveController
extends Node

const DRAG_THRESHOLD : float = 4.0
const DOUBLE_CLICK_MS : int = 280

var _bf : Node2D
var _arrow : MoveArrowRenderer

var _is_pressing : bool = false
var _is_dragging : bool = false
var _pressing_unit : Unit = null
var _press_start_screen : Vector2 = Vector2.ZERO
var _current_target_cell : Vector2i = Vector2i(-1, -1)
var _reachable : Dictionary = {}
var _current_path : Array = []
var _hovered_target : Unit = null
var _hovered_self : bool = false   # ★ v6.81b：拖拽停在自身格（自疗/急救提示）
var _mouse_out_of_range : bool = false

var _last_click_ms : int = 0
var _last_click_unit : Unit = null

var _is_show_original_range : bool = false

## ★ v6.68b：记录当前攻击菜单弹窗，供自动战斗开关强制收起。
var _active_attack_popup : PopupMenu = null
var _active_attack_blocker : Control = null
## ★ v7.36：攻击菜单最近聚焦项的 id，供菜单弹出后显示默认范围格（-1=无聚焦）。
var _attack_menu_focus_id : int = -1
## ★ v8.x：当前攻击菜单的目标单位。菜单期间要把它的信息面板钉在屏幕上
##   （玩家对着面板上的攻/防/减伤算伤害），面板若被别的路径藏掉，靠它补回来。
var _attack_menu_target : Unit = null

func _init(bf : Node2D):
	_bf = bf


func setup():
	_arrow = MoveArrowRenderer.new()
	_arrow.name = "MoveArrowRenderer"
	_bf.add_child(_arrow)


func is_dragging() -> bool:
	return _is_dragging


func is_mouse_out_of_range() -> bool:
	return _mouse_out_of_range


func get_drag_hint() -> String:
	if not _is_dragging:
		return ""
	
	var unit = _pressing_unit
	if unit == null or not is_instance_valid(unit): return ""

	# ★ v6.81b：拖到自己身上时按自疗/急救提示（不再笼统显示"移动"）
	if _hovered_self:
		if unit.hit_points >= unit.unit_stats.max_hp:
			return "不可释放"
		if unit.get_weapon_type() == "staff":
			return "释放左键回复 HP"
		return "释放左键使用急救"

	if _hovered_target != null:
		var target = _hovered_target
		var is_healer = (unit.get_weapon_type() == "staff")
		var is_ally = (target.unit_stats.team_id == unit.unit_stats.team_id)
		
		if is_ally:
			if target.hit_points >= target.unit_stats.max_hp:
				return "不可释放"
			
			if is_healer:
				return "释放左键回复 HP"
			else:
				return "释放左键使用急救"
		else:
			if _is_target_in_range(target):
				return "释放左键攻击"
			return "释放左键移动并攻击"
			
	return "释放左键移动"


# ============================================================
#  窗口事件
# ============================================================
func _notification(what):
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		if _is_dragging:
			SoundManager.play_cancel_sound()
			SignalBus.request_hint_override.emit("操作失败", 1.0)
			_cancel()
		elif _is_pressing:
			_cancel()


# ============================================================
#  输入入口
# ============================================================
func handle_input(event : InputEvent) -> bool:
	if not _can_handle():
		# ★ v6.17：战斗守卫未通过时，若正处于按下/拖拽状态，必须清理状态，
		#   否则松手事件被吞、_is_pressing 永远为 true，后续所有拖拽都失效。
		#   （攻击 await 链中 is_performing_action 持有较久，快速连点时易触发）
		if _is_pressing or _is_dragging:
			if event is InputEventMouseButton \
					and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_cancel()
				_reset_state()
				return true
			if event is InputEventMouseButton \
					and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
				_cancel()
				return true
		return false

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and (_is_dragging or _is_pressing):
			SoundManager.play_cancel_sound()
			SignalBus.request_hint_override.emit("已撤销操作", 1.0)
			_cancel()
			get_viewport().set_input_as_handled()
			return true
		return false

	if event is InputEventMouseButton:
		var mb : InputEventMouseButton = event

		if _is_dragging:
			if mb.button_index == MOUSE_BUTTON_MIDDLE:
				return true
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP \
					or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				return true

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				return _on_left_press()
			else:
				return _on_left_release()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if _is_dragging or _is_pressing:
				SoundManager.play_cancel_sound()
				SignalBus.request_hint_override.emit("已撤销操作", 1.0)
				_cancel()
				return true
			return false
	elif event is InputEventMouseMotion:
		return _on_mouse_motion()
	return false


func _can_handle() -> bool:
	if TurnManager.current_turn_team != TurnManager.Team.PLAYER:
		return false
	if TurnManager.is_game_over or TurnManager.all_acted or TurnManager.is_moving:
		return false
	if Globals.is_fading or Globals.is_transitioning or Globals.is_performing_action:
		return false
	if Globals.is_dialogue_active or Globals.is_item_get_popup_active:
		return false
	if Globals.is_auto_battle:
		return false
	return true


# ============================================================
#  按下 / 移动 / 松开
# ============================================================
func _on_left_press() -> bool:
	if not _can_handle(): return true
	
	var world_pos = _bf.get_global_mouse_position()
	var cell = _bf.world_to_grid(world_pos)
	var unit = UnitManager.get_unit_at_cell(cell)

	if unit == null and InputManager.selected_unit != null and is_instance_valid(InputManager.selected_unit):
		unit = InputManager.selected_unit
		var screen_pos = _bf.get_viewport().get_canvas_transform() * unit.global_position
		_bf.get_viewport().warp_mouse(screen_pos)
		_press_start_screen = screen_pos
	else:
		_press_start_screen = _bf.get_viewport().get_mouse_position()

	if unit == null:
		return false

	if unit.unit_stats.team_id != 0:
		return true

	if not unit.can_act_this_turn or unit.has_acted:
		return true

	_is_pressing = true
	_is_dragging = false
	_pressing_unit = unit
	return true


func _on_mouse_motion() -> bool:
	if not _is_pressing:
		return false

	if not _is_dragging:
		var curr = _bf.get_viewport().get_mouse_position()
		if curr.distance_to(_press_start_screen) > DRAG_THRESHOLD:
			if not _pressing_unit.can_act_this_turn or _pressing_unit.has_acted:
				return true
			_start_drag()
		else:
			return true

	if _is_dragging:
		_update_drag()
		return true
	return false


func _on_left_release() -> bool:
	if not _is_pressing:
		return false

	if _is_dragging:
		var world_pos = _bf.get_global_mouse_position()
		var cell = _bf.world_to_grid(world_pos)
		# ★ v6.17：优先用拖拽预览期间锁定的目标（玩家看到"释放左键攻击"的那个单位）。
		#   旧实现在松手瞬间用鼠标位置重算 cell，motion 与 release 是不同事件、
		#   坐标可能微移（相机平滑/震屏时更明显），导致目标变 null 或他人 →
		#   攻击落空或变成移动，表现为"拖拽攻击有时不生效"。
		#   仅当预览目标失效时才回退到按鼠标位置重算。
		var hovered_any : Unit = null
		if is_instance_valid(_hovered_target) and _hovered_target.hit_points > 0:
			hovered_any = _hovered_target
			cell = _hovered_target.grid_cell
		else:
			hovered_any = UnitManager.get_unit_at_cell(cell)

		if hovered_any != null:
			if not _is_valid_target(hovered_any):
				_bf.suppress_range_for_unit(hovered_any)
				SoundManager.play_cancel_sound()
				SignalBus.request_hint_override.emit("操作失败", 1.0)
				_cancel()
				_reset_state()
				return true

			if _is_target_in_range(hovered_any):
				_execute_attack_or_heal(hovered_any)
				_reset_state()
				return true
			
			# 不在射程内
			if hovered_any.unit_stats.team_id == _pressing_unit.unit_stats.team_id:
				# ★ 友军不在射程内：尝试寻找移动过去治疗的路径
				var heal_path = _find_heal_path(hovered_any)
				if heal_path.size() > 0:
					_execute_move_and_heal(heal_path, hovered_any)
					_reset_state()
					return true
				
				# 实在找不到位置
				SoundManager.play_cancel_sound()
				SignalBus.request_hint_override.emit("无法到达施法位置", 1.0)
				_cancel()
				_reset_state()
				return true

			# 敌军不在射程内：寻找移动攻击路径
			var path = _find_attack_path(hovered_any)
			if path.size() > 0:
				_execute_move_and_attack(path, hovered_any)
				_reset_state()
				return true
				
			var closest_cell = _find_closest_reachable_cell(hovered_any.grid_cell)
			if closest_cell != _pressing_unit.grid_cell:
				var move_path = UnitManager.calculate_path(_pressing_unit.grid_cell, closest_cell, _pressing_unit)
				if move_path.size() > 0:
					_execute_move_only(move_path)
					_reset_state()
					return true

			SoundManager.play_cancel_sound()
			SignalBus.request_hint_override.emit("操作失败", 1.0)
			_cancel()
			_reset_state()
			return true

		_execute_move()
		_reset_state()
		return true

	var unit = _pressing_unit
	var now := Time.get_ticks_msec()

	if unit == _last_click_unit and unit != null \
			and now - _last_click_ms < DOUBLE_CLICK_MS:
		_last_click_ms = 0
		_last_click_unit = null
		if unit.can_act_this_turn and not unit.has_acted:
			_do_wait(unit)
		_reset_state()
		return true

	_last_click_ms = now
	_last_click_unit = unit
	_reset_state()
	# ★ v6.81b：任何我方单位点击自己图标并松左键 → 延迟一个双击窗口后弹回复菜单。
	#   修女含"回复+急救"，其他单位含"魂火急救"；双击窗口内再次点击会取消（保留双击待机）。
	if unit.unit_stats.team_id == 0 \
			and unit.hit_points < unit.unit_stats.max_hp:
		_call_self_heal_menu.call_deferred(unit)
	return true


func _call_self_heal_menu(unit: Unit):
	await get_tree().create_timer(DOUBLE_CLICK_MS / 1000.0, true, false, true).timeout
	if not is_instance_valid(unit) or _last_click_unit != unit:
		return
	if not unit.can_act_this_turn or unit.has_acted:
		return
	if unit.hit_points >= unit.unit_stats.max_hp:
		return
	_last_click_unit = null
	_show_attack_menu(unit, unit, false)


# ============================================================
#  单击 / 双击
# ============================================================
func _do_select(unit : Unit):
	_bf.select_unit(unit)


func _do_wait(unit : Unit):
	SoundManager.play_wait_sound()
	TurnManager.finish_unit_action(unit)
	InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	SignalBus.request_clear_highlight.emit()
	SignalBus.request_hide_info.emit()

# ============================================================
#  拖拽
# ============================================================
func _start_drag():
	_is_dragging = true
	var unit = _pressing_unit

	InputManager.selected_unit = unit
	InputManager.interaction_phase = InputManager.Phase.DRAGGING_MOVE

	# ★ v5.9：敌方威胁区只在拖拽开始时按真实棋盘算一次，会话内固定不变
	_bf.refresh_enemy_danger_zones()

	_reachable = UnitManager.get_reachable_cells(
		unit.grid_cell, unit.remaining_move, unit)

	SignalBus.request_hide_info.emit()

	var danger_color = Color(MapConst.HIGHLIGHT_ATTACK.r, MapConst.HIGHLIGHT_ATTACK.g, MapConst.HIGHLIGHT_ATTACK.b, 1.0)
	_bf.highlight_manager.show_move_highlight(
		_reachable, MapConst.HIGHLIGHT_MOVE, 0, true, unit.grid_cell, _filtered_danger(), danger_color)

	_current_target_cell = unit.grid_cell
	_current_path = []
	_arrow.hide_path()

	_update_attack_preview(unit.grid_cell, true)

func _update_drag():
	var vp_size = _bf.get_viewport().get_visible_rect().size
	var mouse_screen = _bf.get_viewport().get_mouse_position()
	if mouse_screen.x < 0 or mouse_screen.x > vp_size.x \
			or mouse_screen.y < 0 or mouse_screen.y > vp_size.y:
		SoundManager.play_cancel_sound()
		SignalBus.request_hint_override.emit("操作失败", 1.0)
		_cancel()
		return

	var world_pos = _bf.get_global_mouse_position()
	var cell = _bf.world_to_grid(world_pos)

	var hovered = UnitManager.get_unit_at_cell(cell)
	_hovered_target = hovered

	# ★ v5.9：不再按光标位置重算敌方威胁区。
	#   旧逻辑把我方单位临时瞬移到光标格，改变了敌人寻路的占位阻挡，
	#   于是同一批敌人在不同光标位置算出不同危险区，红点跟着漂移。
	#   现在整个拖拽会话共用 _start_drag 里算好的静态表。

	if hovered == null and _bf._enemy_danger_zones.has(cell) and _reachable.has(cell):
		var attackers = _bf._enemy_danger_zones[cell]
		_bf.show_danger_indicators(attackers)
	else:
		_bf.clear_danger_indicators()

	if hovered != null and hovered != _pressing_unit:
		_mouse_out_of_range = false
		_is_show_original_range = false

		_bf.clear_danger_indicators()

		if not _is_valid_target(hovered):
			_bf.hide_damage_preview()
			_current_target_cell = cell
			_current_path = []
			_arrow.hide_path()
			_bf.highlight_manager.show_enemy_preview({}, {}, Color.WHITE, cell, true)
			return

		_bf.show_damage_preview(_pressing_unit, hovered)

		_current_target_cell = cell
		_current_path = []
		_arrow.hide_path()

		var single_cell_dict = {cell: true}

		var is_ally = (hovered.unit_stats.team_id == _pressing_unit.unit_stats.team_id)
		var is_wounded = hovered.hit_points < hovered.unit_stats.max_hp

		var is_healer = (_pressing_unit.get_weapon_type() == "staff")
		var can_emergency = SoulFireManager.can_spend(SoulFireManager.get_emergency_heal_cost())

		var is_heal_action = (is_ally and is_wounded and (is_healer or can_emergency))

		var color = MapConst.HIGHLIGHT_HEAL if is_heal_action else MapConst.HIGHLIGHT_ATTACK
		var danger_color = Color(MapConst.HIGHLIGHT_ATTACK.r, MapConst.HIGHLIGHT_ATTACK.g, MapConst.HIGHLIGHT_ATTACK.b, 1.0)

		_bf.highlight_manager.show_enemy_preview({}, single_cell_dict, color, cell, true, _filtered_danger(), danger_color)
		return

	_hovered_self = false
	if hovered == _pressing_unit:
		_hovered_target = null
		# ★ v6.81b：任何我方单位拖到自己（自疗/急救）都弹预览框，与拖到友军一致。
		if _pressing_unit.unit_stats.team_id == 0 \
				and _pressing_unit.hit_points < _pressing_unit.unit_stats.max_hp:
			_hovered_self = true
			_bf.show_damage_preview(_pressing_unit, _pressing_unit)
			_current_target_cell = _pressing_unit.grid_cell
			_current_path = []
			_arrow.hide_path()
			return

	_bf.hide_damage_preview()

	if not _reachable.has(cell):
		_mouse_out_of_range = true
		if not _is_show_original_range:
			_is_show_original_range = true
			_bf._show_unit_ranges(_pressing_unit)
		_arrow.hide_path()
		return

	if _mouse_out_of_range or _is_show_original_range:
		_mouse_out_of_range = false
		_is_show_original_range = false
		_current_target_cell = Vector2i(-999, -999)

	if cell == _current_target_cell:
		return

	_current_target_cell = cell
	SoundManager.play_select_sound()

	if cell == _pressing_unit.grid_cell:
		_current_path = []
		_arrow.hide_path()
	else:
		_current_path = UnitManager.calculate_path(
			_pressing_unit.grid_cell, cell, _pressing_unit)
		_arrow.show_path(_pressing_unit.grid_cell, _current_path, _bf.grid_to_world)

	_update_attack_preview(cell, false)

func _redraw_highlights(attack_cells : Dictionary, origin_cell: Vector2i):
	var color = MapConst.HIGHLIGHT_ATTACK
	var danger_color = Color(MapConst.HIGHLIGHT_ATTACK.r, MapConst.HIGHLIGHT_ATTACK.g, MapConst.HIGHLIGHT_ATTACK.b, 1.0)
	
	_bf.highlight_manager.show_enemy_preview(_reachable, attack_cells, color, origin_cell, true, _filtered_danger(), danger_color)


## 威胁区只标注在可移动到的格子上；供所有重绘分支共用同一份口径（v5.9）。
func _filtered_danger() -> Dictionary:
	var out := {}
	for c in _bf._enemy_danger_zones:
		if _reachable.has(c):
			out[c] = _bf._enemy_danger_zones[c]
	return out

func _reset_state():
	_is_pressing = false
	_is_dragging = false
	_pressing_unit = null
	_hovered_target = null
	_hovered_self = false
	_mouse_out_of_range = false
	_is_show_original_range = false
	_reachable.clear()
	_current_path.clear()
	_current_target_cell = Vector2i(-1, -1)
	if _arrow:
		_arrow.hide_path()
	if _bf:
		_bf.hide_damage_preview()
		_bf.clear_danger_indicators()

func _execute_move():
	var unit = _pressing_unit
	if unit == null or not is_instance_valid(unit): return

	var start_cell = unit.grid_cell 

	if _current_target_cell != unit.grid_cell and _current_path.is_empty():
		var closest_cell = _find_closest_reachable_cell(_current_target_cell)
		if closest_cell != unit.grid_cell:
			var path = UnitManager.calculate_path(unit.grid_cell, closest_cell, unit)
			if path.size() > 0:
				_bf.highlight_manager.clear_highlight_split(start_cell, closest_cell)
				InputManager.interaction_phase = InputManager.Phase.IDLE
				InputManager.selected_unit = null
				TurnManager.start_movement(unit, path)
				return
				
	if _current_target_cell == unit.grid_cell or _current_path.is_empty():
		_bf.highlight_manager.clear_highlight_split(start_cell, _current_target_cell)
		SoundManager.play_cancel_sound()
		SignalBus.request_hint_override.emit("操作失败", 1.0)
		InputManager.interaction_phase = InputManager.Phase.IDLE
		InputManager.selected_unit = null
		return
		
	_bf.highlight_manager.clear_highlight_split(start_cell, _current_target_cell)
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.selected_unit = null
	TurnManager.start_movement(unit, _current_path)


func _find_closest_reachable_cell(target_cell: Vector2i) -> Vector2i:
	var best_cell = _pressing_unit.grid_cell
	var min_dist = 9999
	for cell in _reachable.keys():
		if UnitManager.is_cell_occupied(cell) and cell != _pressing_unit.grid_cell:
			continue
		var dist = abs(cell.x - target_cell.x) + abs(cell.y - target_cell.y)
		if dist < min_dist:
			min_dist = dist
			best_cell = cell
	return best_cell


func _execute_move_only(path: Array):
	var end_cell = path[-1] if path.size() > 0 else _pressing_unit.grid_cell
	_bf.highlight_manager.clear_highlight_split(_pressing_unit.grid_cell, end_cell)
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.selected_unit = null
	TurnManager.start_movement(_pressing_unit, path)


func _cancel():
	var unit = _pressing_unit
	var t_cell = _current_target_cell
	_reset_state()
	
	if unit and is_instance_valid(unit):
		var final_t_cell = t_cell if t_cell != Vector2i(-1, -1) and t_cell != Vector2i(-999, -999) else unit.grid_cell
		_bf.highlight_manager.clear_highlight_split(unit.grid_cell, final_t_cell)

	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.selected_unit = null


# ============================================================
#  攻击 / 治疗判定
# ============================================================
## 与 CombatManager.get_attackable_targets() 完全同一口径的有效最大射程。
## 过去拖拽寻路只按普攻射程算，导致「狙击 +2」/「弓手爆发 +2」就绪时，
## 拖到敌人身上只会走近一点却不弹攻击面板——因为寻路找不到"普攻射程内"的落点，
## 最后走了 _find_closest_reachable_cell 的纯移动分支。
func _get_effective_max_range(unit: Unit) -> int:
	if unit == null or unit.unit_stats == null: return 0
	var s = unit.unit_stats
	return int(s.attack_range) + int(unit.bonus_attack_range) \
			+ CombatManager.get_active_skill_range_bonus(unit) \
			+ CombatManager.get_burst_range_bonus(unit)

func _is_target_in_range(target : Unit) -> bool:
	var unit = _pressing_unit
	if unit == null or target == null: return false

	var s = unit.unit_stats
	if s.weapon_name == "": return false

	# 与 CombatManager.get_attackable_targets 保持同一口径：就绪主动技能
	# （狙击 +2）与爆发态（弓手 +2）都会临时扩大可攻击范围。
	var max_range : int = _get_effective_max_range(unit)

	if target.unit_stats.team_id == unit.unit_stats.team_id:
		if s.weapon_category == "staff":
			var dist = abs(unit.grid_cell.x - target.grid_cell.x) + abs(unit.grid_cell.y - target.grid_cell.y)
			return dist >= s.min_attack_range and dist <= max_range
		else:
			var dist = abs(unit.grid_cell.x - target.grid_cell.x) + abs(unit.grid_cell.y - target.grid_cell.y)
			return dist <= 1
	else:
		var dist = abs(unit.grid_cell.x - target.grid_cell.x) + abs(unit.grid_cell.y - target.grid_cell.y)
		return dist >= s.min_attack_range and dist <= max_range

func _is_valid_target(target : Unit) -> bool:
	var unit = _pressing_unit
	if unit == null or target == null: return false

	if target.unit_stats.team_id == unit.unit_stats.team_id:
		return target.hit_points < target.unit_stats.max_hp

	return true

func _find_attack_path(target : Unit) -> Array:
	var unit = _pressing_unit
	if unit == null: return []
	
	var s = unit.unit_stats
	if s.weapon_name == "": return []

	var min_range : int = s.min_attack_range
	# ★ 移动攻击落点也按有效射程算：狙击/爆发就绪时不必硬走到普攻射程内。
	var max_range : int = _get_effective_max_range(unit)

	var reachable = UnitManager.get_reachable_cells(
		unit.grid_cell, unit.remaining_move, unit)

	var best_path : Array = []
	var best_len : int = 9999

	for cell in reachable.keys():
		if cell == unit.grid_cell: continue
		var dist = abs(cell.x - target.grid_cell.x) + abs(cell.y - target.grid_cell.y)
		if dist < min_range or dist > max_range: continue
		if UnitManager.is_cell_occupied(cell): continue
		var path = UnitManager.calculate_path(unit.grid_cell, cell, unit)
		if path.size() == 0: continue
		if path.size() < best_len:
			best_len = path.size()
			best_path = path

	return best_path

func _find_heal_path(target : Unit) -> Array:
	var unit = _pressing_unit
	if unit == null: return []
	
	var min_range : int = 0
	var max_range : int = 0
	
	var s = unit.unit_stats
	if s.weapon_category == "staff":
		max_range = _get_effective_max_range(unit)
		min_range = s.min_attack_range
	else:
		max_range = 1
		min_range = 0

	var reachable = UnitManager.get_reachable_cells(
		unit.grid_cell, unit.remaining_move, unit)

	var best_path : Array = []
	var best_len : int = 9999

	for cell in reachable.keys():
		if cell == unit.grid_cell: continue
		var dist = abs(cell.x - target.grid_cell.x) + abs(cell.y - target.grid_cell.y)
		if dist < min_range or dist > max_range: continue
		if UnitManager.is_cell_occupied(cell): continue
		var path = UnitManager.calculate_path(unit.grid_cell, cell, unit)
		if path.size() == 0: continue
		if path.size() < best_len:
			best_len = path.size()
			best_path = path

	return best_path

func _execute_attack_or_heal(target : Unit) -> void:
	var unit = _pressing_unit
	if unit == null or not is_instance_valid(unit): return
	if target == null or not is_instance_valid(target): return

	_bf.highlight_manager.clear_highlight_split(unit.grid_cell, target.grid_cell)
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.selected_unit = null

	if _bf:
		_bf.hide_damage_preview()

	_show_attack_menu(unit, target, false)


func _do_combat_async(attacker : Unit, defender : Unit, forced_skill_id: String = ""):
	await CombatManager.execute_attack(attacker, defender, forced_skill_id)
	if is_instance_valid(defender):
		_bf.suppress_range_for_unit(defender)


func _execute_move_and_attack(path : Array, target : Unit) -> void:
	var unit = _pressing_unit
	if unit == null or not is_instance_valid(unit): return
	if path.size() == 0: return
	if target == null or not is_instance_valid(target): return

	SignalBus.request_clear_highlight.emit()
	_bf.highlight_manager.clear_highlight()
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.selected_unit = null

	call_deferred("_do_move_and_attack_async", unit, path, target)


func _do_move_and_attack_async(unit : Unit, path : Array, target : Unit):
	TurnManager.start_movement(unit, path)
	await TurnManager.move_completed

	if not is_instance_valid(unit): return
	if unit.hit_points <= 0: return

	if is_instance_valid(target) and target.hit_points > 0:
		var s = unit.unit_stats
		if s.weapon_name != "":
			var dist = abs(unit.grid_cell.x - target.grid_cell.x) \
					+ abs(unit.grid_cell.y - target.grid_cell.y)
			# ★ 移动后攻击与寻路/目标判定共用有效射程（狙击 +2、爆发 +2）。
			var max_r : int = _get_effective_max_range(unit)
			if dist >= s.min_attack_range and dist <= max_r:
				_show_attack_menu(unit, target, true)


func _execute_move_and_heal(path : Array, target : Unit) -> void:
	var unit = _pressing_unit
	if unit == null or not is_instance_valid(unit): return
	if path.size() == 0: return
	if target == null or not is_instance_valid(target): return

	SignalBus.request_clear_highlight.emit()
	_bf.highlight_manager.clear_highlight()
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.selected_unit = null

	call_deferred("_do_move_and_heal_async", unit, path, target)

func _do_move_and_heal_async(unit : Unit, path : Array, target : Unit):
	TurnManager.start_movement(unit, path)
	await TurnManager.move_completed

	if not is_instance_valid(unit): return
	if unit.hit_points <= 0: return

	if is_instance_valid(target) and target.hit_points > 0:
		var dist = abs(unit.grid_cell.x - target.grid_cell.x) + abs(unit.grid_cell.y - target.grid_cell.y)
		var in_range = false
		
		var s = unit.unit_stats
		if s.weapon_category == "staff":
			# 与治疗寻路/目标判定同口径（技能与爆发加成同样影响治疗射程）。
			var max_r = _get_effective_max_range(unit)
			if dist >= s.min_attack_range and dist <= max_r:
				in_range = true
		else:
			if dist <= 1:
				in_range = true
				
		if in_range:
			_show_attack_menu(unit, target, true)
		else:
			_bf.suppress_range_for_unit(target)
			TurnManager.finish_unit_action(unit)

## ★ v7.36：按菜单项高亮"当前选中方式打中目标格时波及的范围"。
##   一切以选中的敌方目标格为中心（不是攻击者默认射程带）：
##   - 普攻/急救/单体技能：目标格本身；
##   - AOE/直线/群疗技能：该技能的实际影响格（与 CombatManager 结算同口径）。
##   颜色统一用 MapConst.HIGHLIGHT_ATTACK，与默认攻击范围一致。
func _apply_menu_item_range(attacker: Unit, target: Unit, meta_by_id: Dictionary, item_id: int) -> void:
	if not Globals.is_attack_menu_active:
		return   # 菜单已关闭，忽略迟到的聚焦信号，避免留下残留范围格
	if not is_instance_valid(attacker) or not is_instance_valid(target):
		return
	var meta : Dictionary = meta_by_id.get(item_id, {})
	if meta.is_empty():
		return
	var range_kind : String = str(meta.get("range_kind", ""))
	# 与拖拽预览同配色：治疗用治疗色，其余（普攻/技能）用攻击红
	var color : Color = MapConst.HIGHLIGHT_HEAL if range_kind == "heal" else MapConst.HIGHLIGHT_ATTACK

	# 收集影响格：默认只有目标格本身
	var cells : Array[Vector2i] = [target.grid_cell]
	if range_kind == "skill":
		var sid : String = str(meta.get("skill_id", ""))
		var sdata = TalentManager.get_talent_data(sid)
		if sdata == null:
			return
		var ep : Dictionary = sdata.effect_params
		var area : int = int(ep.get("aoe_area", 0))
		if area > 0:
			cells = CombatManager.get_area_cells(target.grid_cell, area)
		elif int(ep.get("line_attack", 0)) > 1:
			cells = CombatManager.get_area_cells(target.grid_cell, 3, attacker.grid_cell)
		elif int(ep.get("heal_area", 0)) == 9:
			cells = CombatManager.get_area_cells(target.grid_cell, 9)
		# 其余单体技能保持默认（目标格本身）
	elif range_kind != "attack" and range_kind != "heal":
		# 灰显项/未知项：清掉范围格，避免残留
		_bf.highlight_manager.show_enemy_preview({}, {}, Color.WHITE, target.grid_cell, true)
		return

	var preview : Dictionary = {}
	for c in cells: preview[c] = true
	_bf.highlight_manager.show_enemy_preview({}, preview, color, target.grid_cell, true)


# 攻击方式选择菜单
func _show_attack_menu(attacker: Unit, target: Unit, _is_after_move: bool) -> void:
	# ★ v6.81：自疗也走统一菜单——满血仍提示；受伤则继续往下弹"回复/急救"菜单。
	if attacker == target and attacker.hit_points >= attacker.unit_stats.max_hp:
		SoundManager.play_cancel_sound()
		SignalBus.request_hint_override.emit("自身未受伤", 1.0)
		return

	var is_healer : bool = (attacker.get_weapon_type() == "staff")
	var target_is_ally : bool = (target.unit_stats.team_id == attacker.unit_stats.team_id)
	var target_wounded : bool = target.hit_points < target.unit_stats.max_hp

	var ally_only_effects : Array = ["heal", "buff"]
	var enemy_only_effects : Array = ["attack", "magic"]   # ★ 伤害类技能只对敌人；对友军不该算作可选动作挤掉急救
	var ready_skills = TalentManager.get_ready_active_skills(attacker)
	var available_skills = []
	for sid in ready_skills:
		var sdata = TalentManager.get_talent_data(sid)
		if sdata == null: continue
		if sdata.effect_type in ally_only_effects and not target_is_ally: continue
		if sdata.effect_type in enemy_only_effects and target_is_ally: continue
		var cost = CombatManager._get_active_skill_cost(sdata)
		if SoulFireManager.can_spend(cost):
			available_skills.append(sdata)

	var normal_attack_available : bool = not target_is_ally
	var normal_heal_available : bool = is_healer and target_is_ally and target_wounded
	var normal_available : bool = normal_attack_available or normal_heal_available

	# ★ v6.81b：自疗时急救始终作为可选项（与修女自疗同款菜单）；
	#   其他友军维持 v6.68j——无其他动作时才自动走急救。
	var emergency_cost : int = SoulFireManager.get_emergency_heal_cost()
	var is_self_heal : bool = (attacker == target and target_is_ally and target_wounded)
	var emergency_available : bool = target_is_ally and target_wounded \
		and (is_self_heal or (not normal_heal_available and available_skills.is_empty())) \
		and SoulFireManager.can_spend(emergency_cost)

	# ★ v6.73：魂火爆发改为持续状态——魂火≥单位阈值即爆发态，普攻获增益。
	#   主动技能照常释放、不触发爆发；爆发态只加成普攻。
	# ★ v7.33：魂火是我方专属资源，预览同样只对持有魂火的我方单位显示爆发增益。
	var will_burst : bool = SoulFireManager.is_unit_bursting(attacker)

	# ★ v6.71：Build 觉醒技已删除，技能位不再被觉醒顶替。

	# 目标只因主动技能 range_bonus 才可达时（如狙击 +2），禁用普攻，
	# 并且只保留射程加成足以覆盖该距离的技能，避免越距普攻。
	# ★ 爆发态（弓手 +2）是普攻射程的一部分，不能把它误判成"只能靠技能"。
	if not target_is_ally:
		var atk_s = attacker.unit_stats
		var base_max : int = atk_s.attack_range + attacker.bonus_attack_range
		var burst_bonus : int = CombatManager.get_burst_range_bonus(attacker)
		var dist : int = abs(attacker.grid_cell.x - target.grid_cell.x) \
			+ abs(attacker.grid_cell.y - target.grid_cell.y)
		if dist > base_max + burst_bonus or dist < atk_s.min_attack_range:
			normal_attack_available = false
			normal_available = normal_heal_available
			var ranged_skills : Array = []
			for sd in available_skills:
				var bonus : int = int(sd.effect_params.get("range_bonus", 0))
				if base_max + burst_bonus + bonus >= dist:
					ranged_skills.append(sd)
			available_skills = ranged_skills

	# ★ v6.71：只保留一个技能项——转职主动已统一降残响被动，不再参与按钮选择；
	#   取列表首个（技能位唯一来源是基础魂火技能 / roll 替换技能）。
	if available_skills.size() > 1:
		available_skills = [available_skills[0]]

	# ★ v6.72：找出单位的主动技能槽（slot0 基础/roll 技能），用于攻击菜单显示冷却倒数。
	#   即使技能当前不可用（冷却中/魂火不足），也把它的状态记下来，好在菜单里灰显提示。
	var skill_inst : TalentInstance = null
	var skill_data = null
	for inst in attacker.talent_slots:
		if inst == null or not inst.is_active: continue
		var d = TalentManager.get_talent_data(inst.talent_id)
		if d != null and d.is_active_skill:
			skill_inst = inst
			skill_data = d
			break
	# 不可用原因：冷却中 / 魂火不足（用于灰显文案）
	var skill_block_text : String = ""
	if skill_inst != null and skill_data != null and available_skills.is_empty():
		var need_cost : int = CombatManager._get_active_skill_cost(skill_data)
		if skill_inst.cooldown_remaining > 0:
			skill_block_text = "冷%d" % skill_inst.cooldown_remaining
		elif not SoulFireManager.can_spend(need_cost):
			skill_block_text = "需%d魂" % need_cost
		elif not skill_inst.is_ready:
			# ★ v7.38：零冷却技能释放后本回合未就绪（靠下回合积累恢复）。
			#   没有这个文案，技能项会从菜单彻底消失，导致"第二次攻击看不到技能范围格"。
			#   保留灰显项，既提示"本回合已用"，也让聚焦时仍能显示该技能影响范围。
			skill_block_text = "待机"

	var total_options : int = 0
	if normal_available: total_options += 1
	total_options += available_skills.size()
	if emergency_available: total_options += 1
	# ★ v6.72：冷却/魂火不足的技能作为「可见但不可点」灰显项，让玩家看到倒数。
	#   仅当有普攻/治疗/急救等其他动作时才显示，不单独占一个菜单项。
	var show_skill_gray : bool = skill_block_text != "" and (normal_available or emergency_available)
	if show_skill_gray: total_options += 1

	if total_options == 0:
		if target_is_ally:
			SoundManager.play_cancel_sound()
			if not target_wounded:
				SignalBus.request_hint_override.emit("目标未受伤", 1.0)
			else:
				SignalBus.request_hint_override.emit("魂火不足", 1.0)
			return
		# ★ v5.9：目标只因技能射程加成才够得着、但魂火不足或技能未就绪时，
		#   不能静默回退成普通攻击（会越距且看不出魂火是否消耗）。
		var atk_s0 = attacker.unit_stats
		var base_max0 : int = atk_s0.attack_range + attacker.bonus_attack_range \
				+ CombatManager.get_burst_range_bonus(attacker)
		var dist0 : int = abs(attacker.grid_cell.x - target.grid_cell.x) \
			+ abs(attacker.grid_cell.y - target.grid_cell.y)
		if dist0 > base_max0:
			SoundManager.play_cancel_sound()
			SignalBus.request_hint_override.emit("魂火不足或技能未就绪，无法远程攻击", 1.2)
			_on_attack_canceled(attacker)
			return
		call_deferred("_do_combat_async", attacker, target, "")
		return

	# ★ v7.37：只有「纯普攻单选项」才一键直出。
	#   只要存在可用主动技能（哪怕它是唯一选项，如龙人远距只有龙息够得着），
	#   都必须弹菜单让玩家在普攻/技能间明确选择——不再自动释放技能。
	#   友军方向（治疗/急救）本来就不走直出，继续弹菜单。
	if total_options == 1 and not target_is_ally and available_skills.is_empty():
		call_deferred("_do_combat_async", attacker, target, "")
		return

	var popup := PopupMenu.new()
	var stylebox = load(Config.PATHS.STYLEBOX_8BIT)
	if stylebox:
		popup.add_theme_stylebox_override("panel", stylebox)
	popup.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_NORMAL)
	popup.add_theme_constant_override("v_separation", 4)
	popup.add_theme_constant_override("h_separation", 4)
	
	Globals.is_attack_menu_active = true
	_attack_menu_target = target
	# ★ v8.x：菜单弹出的同时把目标单位的信息面板顶出来——玩家要对着面板上的
	#   攻/防/减伤判断该选哪一项。菜单期间 CursorController 会保留面板不再隐藏，
	#   这里只是保证「哪怕菜单前没悬停过目标」面板也一定显示的是这个目标。
	SignalBus.request_show_info.emit(target)
	# ★ v7.36：锁住高亮，防止菜单期间外部信号清掉范围格；菜单关闭时解锁。
	if _bf.highlight_manager:
		_bf.highlight_manager.range_locked = true
	var blocker := Control.new()
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_bf.add_child(blocker)
	_bf.add_child(popup)
	_active_attack_popup = popup
	_active_attack_blocker = blocker

	var state = {"confirmed": false}
	var next_id : int = 0
	var meta_by_id : Dictionary = {}

	# ★ v7.36：菜单出现即高亮"当前选中方式"的可作用范围；切换聚焦项时实时更新。
	#   Godot 4.7 的 PopupMenu 用 id_focused(id) 信号表示当前聚焦/悬停项。
	#   原来只在 id_focused 时才画，且普攻项恢复的 original_attack_cells 读的是
	#   current_move_attack_targets（全项目从未赋值、恒为空）→ 菜单弹出时地图无任何范围格。
	#   现在改为统一走 _apply_menu_item_range()，弹出后主动按默认项调用一次。
	_attack_menu_focus_id = -1
	# ★ v7.42：PopupMenu 没有 hover 信号、也没有 get_item_at_position（Godot 4.7 官方确认）。
	#   id_focused 仅键盘 ui_up/ui_down 触发。鼠标悬停只能靠 window_input 的 MouseMotion
	#   事件里读 get_focused_item()（Godot 内部鼠标移动会更新焦点索引）来刷新范围格。
	var on_menu_item := func(item_id: int):
		_attack_menu_focus_id = item_id
		_apply_menu_item_range(attacker, target, meta_by_id, item_id)
	popup.id_focused.connect(on_menu_item)

	# ★ v6.81：爆发态特性短名（贴在普攻/回复数值前；无实际爆发效果时为空）。
	var tag : String = ""
	if will_burst and attacker.unit_stats.team_id == 0 and _bf.has_method("_burst_preview_tag"):
		tag = _bf._burst_preview_tag(attacker)
	var tag_prefix : String = (tag + " ") if tag != "" else ""

	if normal_attack_available:
		var atk_dmg : int = CombatManager.calculate_damage(attacker, target)
		popup.add_item("攻击 %s-%dHP" % [tag_prefix, atk_dmg], next_id)
		meta_by_id[next_id] = {"kind": "attack", "skill_id": "", "range_kind": "attack"}
		next_id += 1

	if normal_heal_available:
		var heal_amt : int = CombatManager.get_expected_heal_preview(attacker, target)
		popup.add_item("回复 %s+%dHP" % [tag_prefix, heal_amt], next_id)
		meta_by_id[next_id] = {"kind": "attack", "skill_id": "", "range_kind": "heal"}
		next_id += 1

	for sdata in available_skills:
		# ★ v6.81：技能文案也压成一行——名称 + 预计数值 + 魂火消耗。
		var skill_cost : int = CombatManager._get_active_skill_cost(sdata)
		var skill_text : String = "%s 魂火-%d" % [sdata.display_name, skill_cost]
		if str(sdata.effect_type) == "heal":
			var s_heal : int = CombatManager.get_expected_heal_amount(attacker, target)
			skill_text = "%s +%dHP 魂火-%d" % [sdata.display_name, s_heal, skill_cost]
		else:
			var s_mult : float = float(sdata.effect_params.get("damage_mult", 1.0))
			# ★ v7.30：多段技能按总倍率预估（正式战场 = damage_mult × multi_attack）。
			#   移除旧 maxf(s_mult, 1.0) 钳制——v7.16 起允许 <1 倍单段（剑舞 ×0.5 三段）。
			var multi_atk : int = int(sdata.effect_params.get("multi_attack", 1))
			if multi_atk > 1:
				s_mult *= float(multi_atk)
			# ★ v7.31：技能预估不吃身份爆发倍率（爆发增益只作用于普攻），第三参数传 false。
			# ★ v8.x：as_normal_attack（剑舞=多段普攻）按普攻口径预估，与实伤同源。
			var as_normal : bool = bool(sdata.effect_params.get("as_normal_attack", false))
			var s_dmg : int = int(float(CombatManager.calculate_damage(attacker, target, as_normal)) * maxf(s_mult, 0.01))
			skill_text = "%s -%dHP 魂火-%d" % [sdata.display_name, s_dmg, skill_cost]
		popup.add_item(skill_text, next_id)
		meta_by_id[next_id] = {"kind": "attack", "skill_id": sdata.id, "is_skill": true, "range_kind": "skill"}
		next_id += 1

	# ★ v6.72：技能冷却/魂火不足时，技能位灰显并显示倒数（如「冲锋·冷2」/「火球·需3魂」）。
	#   不可点，只让玩家看到还要等几回合；普攻仍可用。
	if show_skill_gray and skill_data != null:
		popup.add_item("%s %s" % [skill_data.display_name, skill_block_text], next_id)
		popup.set_item_disabled(popup.get_item_count() - 1, true)
		# ★ v7.38：灰显技能项也带 range_kind/skill_id，聚焦时仍能显示该技能影响范围格，
		#   不再因为缺 range_kind 走"清空"分支导致冷却后第二次攻击范围格消失。
		meta_by_id[next_id] = {"kind": "disabled", "range_kind": "skill", "skill_id": skill_data.id}
		next_id += 1

	# ★ 恢复急救菜单项：v6.68j 把急救改为「无其他动作时才自动走」，但 5d1c96f
	#   误删了弹出菜单里的 add_item，导致 emergency_available 为 true 时菜单里
	#   根本没有急救项、只能走普攻 → 魂火急救彻底失效。这里有普攻/技能等共存时
	#   仍把急救作为可选项列出来。
	if emergency_available:
		var em_amt : int = CombatManager.get_expected_emergency_heal(attacker, target)
		var actual_em : int = mini(target.hit_points + em_amt, target.unit_stats.max_hp) - target.hit_points
		popup.add_item("急救 +%dHP 魂火-%d" % [actual_em, emergency_cost], next_id)
		meta_by_id[next_id] = {"kind": "emergency_heal", "range_kind": "heal"}
		next_id += 1

	# ★ v6.71：Build 觉醒技已删除，技能位不再有觉醒项/灰显倒数。
	# ★ v6.68j / v6.72：菜单最多两项——普攻/治疗 + 技能位（就绪可点 / 冷却灰显）。

	popup.id_pressed.connect(func(id):
		var meta : Dictionary = meta_by_id.get(id, {})
		var kind : String = str(meta.get("kind", "attack"))
		if kind == "disabled":
			return   # 灰显的冷却/魂火不足技能不可选
		state["confirmed"] = true
		Globals.is_attack_menu_active = false
		_attack_menu_target = null
		if _bf.highlight_manager:
			_bf.highlight_manager.range_locked = false
			_bf.highlight_manager.clear_highlight()   # 解锁后清掉菜单范围格
		var skill_id : String = str(meta.get("skill_id", ""))
		popup.queue_free()
		blocker.queue_free()
		_active_attack_popup = null
		_active_attack_blocker = null

		if kind == "emergency_heal":
			call_deferred("_do_emergency_heal_async", attacker, target)
		else:
			call_deferred("_do_combat_async", attacker, target, skill_id)
	)

	popup.popup_hide.connect(func():
		if not state["confirmed"]:
			Globals.is_attack_menu_active = false
			_attack_menu_target = null
			if _bf.highlight_manager:
				_bf.highlight_manager.range_locked = false
			popup.queue_free()
			blocker.queue_free()
			_active_attack_popup = null
			_active_attack_blocker = null
			_on_attack_canceled(attacker)
	)

	popup.window_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			popup.hide()
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseMotion and Globals.is_attack_menu_active:
			# ★ v7.42：鼠标在菜单内移动 → 读当前焦点项索引，切换地图范围格。
			#   PopupMenu 无 hover 信号，只能借 MouseMotion 读 get_focused_item()。
			var idx : int = popup.get_focused_item()
			if idx >= 0 and idx < popup.get_item_count():
				var item_id : int = popup.get_item_id(idx)
				if item_id != _attack_menu_focus_id:
					_attack_menu_focus_id = item_id
					_apply_menu_item_range(attacker, target, meta_by_id, item_id)
	)

	blocker.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_LEFT:
				popup.hide()
				get_viewport().set_input_as_handled()
	)

	var mouse_pos = _bf.get_viewport().get_mouse_position()
	popup.position = Vector2i(mouse_pos)
	popup.popup()
	# ★ v7.36：菜单出现即显示当前选中项的作用范围格。
	#   弹出瞬间 current_index 可能尚未就绪，延后一帧读聚焦项；无聚焦时回退第一项（普攻/回复）。
	#   把 popup / meta_by_id 用强引用捕获，回调执行时 popup 仍有效。
	var first_id : int = popup.get_item_id(0) if popup.get_item_count() > 0 else -1
	# ★ v7.36：同步画默认项范围格，不走 call_deferred（传 PopupMenu 对象有已知坑）。
	#   popup() 内若有悬停项，id_focused 已同步触发并写入 _attack_menu_focus_id；否则回退第一项。
	var show_id : int = _attack_menu_focus_id if _attack_menu_focus_id >= 0 else first_id
	# ★ v7.36：popup() 内若有悬停项，id_focused 已同步触发并写入 _attack_menu_focus_id；否则回退第一项。
	if show_id >= 0:
		_apply_menu_item_range(attacker, target, meta_by_id, show_id)
	# ★ v8.x：popup() 之后再延迟一帧补一次目标信息——切回合/对话收尾等路径
	#   可能在弹出瞬间把面板藏掉，这里兜底把「正在被打的那个单位」重新钉回屏幕。
	call_deferred("_reassert_attack_menu_info")


## ★ v8.x：菜单仍开着且目标有效时，重新请求显示目标的信息面板。
##   _on_request_show_info 自带「同单位 + 面板稳定就早退」的缓存判断，重复调用不贵。
func _reassert_attack_menu_info() -> void:
	if not Globals.is_attack_menu_active:
		return
	if is_instance_valid(_attack_menu_target):
		SignalBus.request_show_info.emit(_attack_menu_target)


## ★ v8.x：当前攻击菜单的目标单位（供 CursorController 在面板被藏掉时补显）。
func get_attack_menu_target() -> Unit:
	return _attack_menu_target if is_instance_valid(_attack_menu_target) else null


## ★ v6.68b：自动战斗开关强制收起攻击菜单，避免弹窗吞掉空格与阻塞流水线。
func force_close_attack_menu() -> void:
	var popup: PopupMenu = _active_attack_popup
	var blocker: Control = _active_attack_blocker
	_active_attack_popup = null
	_active_attack_blocker = null
	_attack_menu_target = null
	Globals.is_attack_menu_active = false
	if _bf.highlight_manager:
		_bf.highlight_manager.range_locked = false
	if popup != null and is_instance_valid(popup):
		popup.hide()   # 触发 popup_hide 的清理回调
	elif blocker != null and is_instance_valid(blocker):
		blocker.queue_free()


func _on_attack_canceled(attacker: Unit):
	SoundManager.play_cancel_sound()
	SignalBus.request_clear_highlight.emit()
	SignalBus.request_clear_highlight_unit.emit()
	SignalBus.request_hide_info.emit()
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.selected_unit = null
	
	if is_instance_valid(attacker):
		_bf.suppress_range_for_unit(attacker)


func _update_attack_preview(unit_cell : Vector2i, from_self : bool = false):
	var unit = _pressing_unit
	if unit == null: return
	
	var s = unit.unit_stats
	if s.weapon_name == "":
		_redraw_highlights({}, _pressing_unit.grid_cell)
		return

	# 预览范围也要反映技能/爆发加成，否则玩家看不到狙击射程内的敌人。
	var max_range : int = _get_effective_max_range(unit)
	var min_range : int = s.min_attack_range
	var origin_cell : Vector2i = unit.grid_cell if from_self else unit_cell

	var attack_cells : Dictionary = {}
	
	for x in range(-max_range, max_range + 1):
		for y in range(-max_range, max_range + 1):
			var dist = abs(x) + abs(y)
			if dist < min_range or dist > max_range:
				continue
			var c = origin_cell + Vector2i(x, y)
			
			if c.x < 0 or c.x >= TerrainManager.grid_size.x: continue
			if c.y < 0 or c.y >= TerrainManager.grid_size.y: continue
			if c == origin_cell: continue
			
			var tt = TerrainManager.get_terrain(c)
			if tt == TerrainManager.TerrainType.IMPASSABLE_ALL: continue

			var occ = UnitManager.get_unit_at_cell(c)
			if occ != null and not UnitManager.is_attack_target_of(unit, occ):
				continue
				
			attack_cells[c] = true

	_redraw_highlights(attack_cells, origin_cell)

func _do_emergency_heal_async(attacker : Unit, target : Unit):
	if not is_instance_valid(attacker) or not is_instance_valid(target):
		return
	await CombatManager.execute_emergency_heal(attacker, target)
	if is_instance_valid(target):
		_bf.suppress_range_for_unit(target)


# ★ v6.71：Build 觉醒技已删除，_do_build_burst_async 一并移除。
