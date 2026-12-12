extends Control

var _center_base_top: float = 0.0
var _center_base_bottom: float = 0.0
var _refreshing: bool = false
var _refresh_pending: bool = false

func _ready():
	MusicManager.play_main_menu_music()
	var center: CenterContainer = $CenterContainer
	_center_base_top = center.offset_top
	_center_base_bottom = center.offset_bottom
	visibility_changed.connect(_on_visibility_changed)
	# 首帧布局完成后再测量坐标，避免在排版前拿到错误的 y。
	await get_tree().process_frame
	if is_inside_tree():
		_refresh_continue_button()

func _on_visibility_changed():
	if visible and is_inside_tree():
		call_deferred("_refresh_continue_button")

func _refresh_continue_button():
	# 读档会切场景并释放本菜单，延迟回调可能在节点已离树后触发。
	if not is_inside_tree():
		return
	if _refreshing:
		_refresh_pending = true
		return
	_refreshing = true

	var center: CenterContainer = $CenterContainer
	var continue_button: Button = $CenterContainer/VBoxContainer/ContinueButton
	# 每次刷新都先还原初始布局，避免多次进出菜单后偏移累加。
	center.offset_top = _center_base_top
	center.offset_bottom = _center_base_bottom
	continue_button.show()
	await get_tree().process_frame
	if not is_inside_tree():
		_refreshing = false
		return

	# 有可继续的存档：保持“继续游戏”显示，按钮回到原始位置。
	if SaveManager.find_latest_save_slot() != -1:
		_finish_refresh()
		return

	# 无存档：隐藏“继续游戏”，并把剩余按钮上移到它原来的顶部位置。
	var old_y: float = continue_button.global_position.y
	continue_button.hide()
	await get_tree().process_frame
	if not is_inside_tree():
		_refreshing = false
		return
	var vbox: VBoxContainer = $CenterContainer/VBoxContainer
	for child in vbox.get_children():
		if child is Button and child.visible:
			var delta: float = old_y - child.global_position.y
			center.offset_top += delta
			center.offset_bottom += delta
			break
	_finish_refresh()

func _finish_refresh():
	_refreshing = false
	if _refresh_pending and is_inside_tree():
		_refresh_pending = false
		call_deferred("_refresh_continue_button")

func _on_start_pressed():
	SaveManager.reset_current_slot()
	Globals.pending_save_slot = -1
	var slot = SaveManager.find_empty_slot()
	if slot == -1:
		Globals.show_confirm(  # ← 这里已经用了 show_confirm，没有问题
			self,
			"所有存档槽已满，请先删除一个存档。",
			"确定",
			"",
			func(): pass,
			func(): pass,
			false
		)
		return
	Globals.pending_save_slot = slot
	GameState.reset_all()
	# v5.16 修复：开局计数/新手福利/埋点 begin_run 统一由 UnitSelectUI 确认队伍后
	# 的 start_new_cycle() 触发一次。此处若调用会让一次新游戏累计 +3 局、
	# 首局误领 +600 魂。这里只重置状态并存入营地。
	GameState.interrupt_state = GameState.InterruptState.CAMP
	SaveManager.save_game(slot, false)
	SaveManager.current_slot = slot
	get_tree().change_scene_to_file(Config.PATHS.CAMP)

func _on_continue_pressed():
	# ★ 肉鸽「继续游戏」：一键回到最近保存的进度（按 save_time，而非 restart 归零的 current_slot）
	var slot: int = SaveManager.find_latest_save_slot()
	if slot == -1:
		_show_continue_error("没有找到可继续的存档，请先新建游戏。")
		return
	var save_data: SaveData = SaveManager.load_save_data(slot)
	# 战斗中中断档沿用现有语义：提示后回营地，临时资源丢弃
	if save_data and save_data.interrupt_state == GameState.InterruptState.BATTLEFIELD:
		Globals.show_confirm(
			self,
			"最近的存档在战斗中，无法恢复战斗进度。\n是否回到营地继续？\n（战场上的临时资源将丢失）",
			"回到营地", "取消",
			func(): SaveManager.load_and_enter(slot, "camp"),
			func(): pass
		)
		return
	SaveManager.load_and_enter(slot, "auto")


func _on_load_pressed():
	# 读取存档：进列表选槽（列表只读/删，不再开新档）
	var save_ui = load(Config.PATHS.SAVE_SELECT_UI).instantiate()
	add_child(save_ui)
	# 存档列表是叠加在本菜单上的，返回时主菜单不会重新 _ready，
	# 所以等它退出后主动刷新按钮状态。
	save_ui.tree_exited.connect(_on_save_ui_closed)

func _on_save_ui_closed():
	if is_inside_tree():
		call_deferred("_refresh_continue_button")

func _on_quit_pressed():
	get_tree().quit()

func _show_continue_error(message: String):
	Globals.show_confirm(
		self,
		message,
		"确定",
		"",
		func(): pass,
		func(): pass,
		false
	)
