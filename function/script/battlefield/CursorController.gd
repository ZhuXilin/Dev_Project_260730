class_name CursorController
extends Node

var _bf : Node2D
var _viewport_scale : float = 1.0
var _attack_indicator : TextureRect = null
var _hovered_unit : Unit = null

var is_locked : bool = false

func _init(bf: Node2D):
	_bf = bf

func init_cursor() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_bf.cursor.visible = true
	if _bf.cursor.texture == null:
		var path = Config.PATHS.CURSOR_TEXTURE
		if ResourceLoader.exists(path):
			_bf.cursor.texture = load(path)
		else:
			push_error("光标图片不存在：", path)
			
	_viewport_scale = get_viewport_scale()
	var target_size = round(MapConst.CELL_SIZE * _viewport_scale)
	_bf.cursor.size = Vector2(target_size, target_size)
	_bf.cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bf.cursor.z_index = 0 

	_attack_indicator = TextureRect.new()
	if _bf.cursor and _bf.cursor.texture:
		_attack_indicator.texture = _bf.cursor.texture
	_attack_indicator.size = Vector2(MapConst.CELL_SIZE, MapConst.CELL_SIZE)
	_attack_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_attack_indicator.z_index = UIConst.ATTACK_INDICATOR_Z_INDEX
	_attack_indicator.visible = false
	_bf.add_child(_attack_indicator)

func get_viewport_scale() -> float:
	return get_viewport().get_canvas_transform().get_scale().x

func cleanup() -> void:
	if _attack_indicator and is_instance_valid(_attack_indicator):
		_attack_indicator.queue_free()
		_attack_indicator = null

func show_attack_indicator(unit) -> void:
	if not is_instance_valid(unit) or not _attack_indicator: return
	clear_attack_indicator()
	var target_size = MapConst.CELL_SIZE * _viewport_scale
	_attack_indicator.size = Vector2(target_size, target_size)
	var world_pos = _bf.grid_to_world(unit.grid_cell)
	_attack_indicator.position = world_pos - _attack_indicator.size / 2
	_attack_indicator.visible = true

func clear_attack_indicator() -> void:
	if _attack_indicator:
		_attack_indicator.visible = false

func set_locked(locked: bool) -> void:
	is_locked = locked
	if is_locked:
		_bf.cursor.visible = false
		_set_hovered_unit(null)
		SignalBus.request_hide_info.emit()

func update_cursor_and_mouse() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# ★ v7.44：地图效果格（HP 格 / 灰烬地块）展示中——光标固定在目标格。
	#   即使回合链把光标锁住/置 is_transitioning，这里也必须让光标可见，
	#   否则玩家看不到伤害/回血发生在哪一格；玩家操作由 is_transitioning 统一拦截。
	if Globals.map_effect_focus_cell != Vector2i(-1, -1):
		var focus_cell : Vector2i = Globals.map_effect_focus_cell
		var world_pos : Vector2 = _bf.grid_to_world(focus_cell)
		var focus_screen_pos : Vector2 = get_viewport().get_canvas_transform() * world_pos
		_bf.cursor.visible = true
		_bf.cursor.position = (focus_screen_pos - _bf.cursor.size / 2).floor()
		_bf.cursor.modulate = Color.WHITE
		var focus_unit : Unit = UnitManager.get_unit_at_cell(focus_cell)
		if is_instance_valid(focus_unit) and focus_unit.hit_points > 0:
			SignalBus.request_show_info.emit(focus_unit)
		else:
			SignalBus.request_show_info.emit(null)
		return

	# ★ 最高优先级拦截：如果正在过场、淡入淡出、或者有对话，直接隐藏光标并拦截一切交互
	if Globals.is_transitioning or Globals.is_fading or Globals.is_dialogue_active:
		_bf.cursor.visible = false
		_set_hovered_unit(null)
		return

	if is_locked:
		_bf.cursor.visible = false
		_set_hovered_unit(null)
		SignalBus.request_hide_info.emit()
		return

	var force_hide = false
	# ★ v8.x：攻击方式菜单弹出时，只隐藏自绘光标，**保留单位信息面板**——
	#   玩家要靠面板上的攻/防/减伤数据判断该选普攻还是技能、能打多少血。
	#   此前这里 force_hide 后直接 request_hide_info，面板会在菜单弹出瞬间消失。
	var keep_info = false

	if Globals.is_attack_menu_active: # ★ 新增：拦截悬停
		force_hide = true
		keep_info = true
	elif Globals.is_confirm_ui_active or Globals.is_reward_summary_active or _bf._is_reward_ui_active:
		force_hide = true
	elif Globals.is_dialogue_active or Globals.is_performing_action or Globals.is_item_get_popup_active or _bf.victory_panel.visible or TurnManager.current_turn_team == TurnManager.Team.ENEMY or TurnManager.is_ai_moving or TurnManager.is_moving or Globals.is_fading or Globals.is_transitioning or is_locked:
		force_hide = true
	elif _bf.setting_panel.visible or _bf.team_view_panel.visible or _bf.setting_menu_panel.visible:
		force_hide = true
	elif InputManager.is_focus_lock():  # ★ v7.05：滚轮冷却 + 菜单聚焦 warp 过渡期都隐藏光标，避免跳动
		force_hide = true

	if not force_hide and _bf.relic_icon_container and is_instance_valid(_bf.relic_icon_container):
		var relic_rect = _bf.relic_icon_container.get_global_rect().grow(4.0)
		if relic_rect.has_point(get_viewport().get_mouse_position()):
			force_hide = true

	var drag_ctrl = _bf._drag_move_controller
	if not force_hide and drag_ctrl and drag_ctrl.is_dragging():
		var vp_size = get_viewport().get_visible_rect().size
		var mouse_screen = get_viewport().get_mouse_position()
		if drag_ctrl.is_mouse_out_of_range() or mouse_screen.x < 0 or mouse_screen.x > vp_size.x or mouse_screen.y < 0 or mouse_screen.y > vp_size.y:
			force_hide = true

	if force_hide:
		_set_hovered_unit(null)
		_bf.cursor.visible = false
		# ★ v7.96：鼠标在遗物/光环图标上时，PanelManager 已显示对应信息面板，
		#   这里不能再每帧 emit hide——否则面板"显示后同帧被隐藏"瞬间消失。
		#   移出图标由 mouse_exited → _hide_relic_hover_info 负责隐藏并清标志。
		if _bf.relic_hovering:
			return
		_bf.relic_hovering = false
		# ★ v8.x：攻击菜单期间保留面板，钉在菜单的目标单位上（不是「冻结在弹出前的那个」——
		#   弹出前玩家可能正悬停自己的单位）。若面板被别的路径（切回合/对话收尾）藏掉了，
		#   这里按菜单目标补回来，保证玩家始终能看到敌方攻/防/减伤来算伤害。
		if keep_info:
			var atk_target : Unit = null
			if drag_ctrl != null and drag_ctrl.has_method("get_attack_menu_target"):
				atk_target = drag_ctrl.get_attack_menu_target()
			if is_instance_valid(atk_target) and (_bf.info_panel == null or not _bf.info_panel.visible):
				SignalBus.request_show_info.emit(atk_target)
			return
		SignalBus.request_hide_info.emit()
		return

	var cursor_world_pos : Vector2
	var world_mouse = _bf.get_global_mouse_position()
	var grid_pos = _bf.world_to_grid(world_mouse)
	grid_pos.x = clamp(grid_pos.x, 0, _bf.map_grid_size.x - 1)
	grid_pos.y = clamp(grid_pos.y, 0, _bf.map_grid_size.y - 1)

	if drag_ctrl and drag_ctrl.is_dragging():
		cursor_world_pos = _bf.grid_to_world(grid_pos)
	elif InputManager.selected_unit != null and is_instance_valid(InputManager.selected_unit):
		cursor_world_pos = _bf.grid_to_world(InputManager.selected_unit.grid_cell)
	else:
		cursor_world_pos = _bf.grid_to_world(grid_pos)

	_bf.cursor.visible = true
	var screen_pos = get_viewport().get_canvas_transform() * cursor_world_pos
	_bf.cursor.position = (screen_pos - _bf.cursor.size / 2).floor()

	var new_scale = get_viewport_scale()
	if new_scale != _viewport_scale:
		_viewport_scale = new_scale
		var target_size = round(MapConst.CELL_SIZE * _viewport_scale)
		_bf.cursor.size = Vector2(target_size, target_size)
		if _attack_indicator: _attack_indicator.size = Vector2(target_size, target_size)

	_update_hovered_unit_from_mouse()

	var should_be_pink = false
	if InputManager.selected_unit != null and is_instance_valid(InputManager.selected_unit) and InputManager.selected_unit.unit_stats.team_id == 0:
		should_be_pink = true
	var target_color = Color.FUCHSIA if should_be_pink else Color.WHITE
	if _bf.cursor.modulate != target_color:
		_bf.cursor.modulate = target_color

func _update_hovered_unit_from_mouse() -> void:
	if TurnManager.is_game_over:
		_set_hovered_unit(null)
		SignalBus.request_hide_info.emit()
		return
		
	var world_mouse = _bf.get_global_mouse_position()
	var grid_pos = _bf.world_to_grid(world_mouse)
	
	if grid_pos.x < 0 or grid_pos.x >= _bf.map_grid_size.x or grid_pos.y < 0 or grid_pos.y >= _bf.map_grid_size.y:
		_set_hovered_unit(null)
		SignalBus.request_hide_info.emit()
		return
		
	var new_unit = UnitManager.get_unit_at_cell(grid_pos)
	if not is_instance_valid(new_unit): new_unit = null

	var suppressed = _bf.get_suppressed_range_unit()
	if not is_instance_valid(suppressed): suppressed = null
	if suppressed != null and new_unit != suppressed: _bf.clear_suppressed_range()
	if not is_instance_valid(_hovered_unit): _hovered_unit = null
		
	if _hovered_unit != new_unit:
		if is_instance_valid(_hovered_unit): _hovered_unit.show_hp_label(false)
		if is_instance_valid(new_unit) and new_unit.hit_points > 0: new_unit.show_hp_label(true)
		_hovered_unit = new_unit
		
	if is_instance_valid(new_unit) and new_unit.hit_points > 0:
		SignalBus.request_show_info.emit(new_unit)
	else:
		SignalBus.request_show_info.emit(null)

func _set_hovered_unit(new_unit: Unit) -> void:
	if not is_instance_valid(new_unit): new_unit = null
	if not is_instance_valid(_hovered_unit): _hovered_unit = null
	if new_unit == _hovered_unit: return
		
	if is_instance_valid(_hovered_unit): _hovered_unit.show_hp_label(false)
	if is_instance_valid(new_unit) and new_unit.hit_points > 0: new_unit.show_hp_label(true)
	_hovered_unit = new_unit
