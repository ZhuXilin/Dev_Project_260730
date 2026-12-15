extends Node

# —— 碎片化叙事：信息面板模式 ——
enum InfoMode { GAMEPLAY, NARRATIVE }
var info_mode : InfoMode = InfoMode.GAMEPLAY

const BASE_WIDTH : int = 400
const BASE_HEIGHT : int = 240
const DEFAULT_SCALE : int = 2 # ★ 默认 2 倍（800×480），与 project.godot 的 window override 一致
const MAX_SCALE : int = 4 # 允许玩家手动放大的上限；异常超大值回退到默认 2 倍

const DISPLAY_CONFIG_PATH : String = "user://display.cfg" # ★ 窗口配置独立保存

# ★ 单位 spritesheet 色彩统一从 Config 读取（唯一真源），此处仅保留别名兼容旧调用
const TARGET_COLOR_1 = Config.SPRITESHEET_TARGET["primary"]
const TARGET_COLOR_2 = Config.SPRITESHEET_TARGET["secondary"]
const TEAM_COLORS = Config.SPRITESHEET_TEAM_COLORS
const GRAY_COLORS = Config.SPRITESHEET_GRAY

var music_volume : float = 0.2
var sound_volume : float = 0.2
var game_speed : int = 0

var unlocked_units: Array = []
var unlock_config: Dictionary = {}

var item_unlock_config: Dictionary = {}
var item_unlocked_items: Array = []
var unlocked_items: Array = []

var unlocked_talents: Array = []

const REWARD_SUMMARY_PATH = Config.PATHS.REWARD_SUMMARY_UI
const REWARD_SUMMARY_NODE_NAME = "RewardSummaryUI_Instance"
var _reward_summary_instance: CanvasLayer = null

var is_fading : bool = false
var is_auto_battle : bool = false
var is_performing_action : bool = false
var is_transitioning : bool = false
var is_dialogue_active : bool = false
var is_item_get_popup_active : bool = false
## v6.58：升级表演进行中计数（0.25s 停顿 + LV 跳字），胜利界面需等其结束再弹出。
## 用计数而非 bool：多个单位同时升级时，等所有表演都结束。
var level_up_performing_count : int = 0
## ★ v8.x：升级弹窗（InfoPanelUI level_up）正在显示 —— 由 Battlefield 的升级弹窗队列维护。
##   弹窗是模态的（整棵树暂停、等玩家点击关闭），TurnManager 据此把「自动结束回合」挂起，
##   避免击杀升级正好撞上我方最后一个单位行动结束时抢跑切到敌方回合。
var level_up_popup_active : bool = false
var is_equip_menu_active : bool = false
var suppress_sound: bool = false
var is_map_mode: bool = false
var is_non_combat_mode: bool = false
var current_battle_turn: int = 0

var is_confirm_ui_active : bool = false
var is_reward_summary_active : bool = false

var _last_increment_time: float = 0.0
var pending_save_slot: int = -1

var current_map_level_data: MapLevelData = null
var current_map_day: int = -1

var is_attack_menu_active : bool = false

## ★ v7.44：地图效果格（HP 格 / 灰烬地块）聚焦展示中，光标与镜头锁定到该格。
## Vector2i(-1,-1) 表示未展示；非该值时 CursorController 固定光标到该格，
## 同时 is_transitioning 会被置 true 屏蔽玩家操作，展示结束后恢复。
var map_effect_focus_cell : Vector2i = Vector2i(-1, -1)

## ★ 战斗测试台（GM 工具）全屏菜单弹出中：屏蔽战场输入，避免误操作
var is_battle_test_console_active : bool = false

func _ready():
	_load_display_settings() # ★ 启动时加载窗口设置，替代原来的强制设置
	_apply_game_speed()
	_load_unlock_config()
	_load_item_unlock_config()
	_load_talent_unlock_config()


# ============================================================
#  窗口尺寸读取与保存
# ============================================================
func _notification(what):
	if what == NOTIFICATION_WM_SIZE_CHANGED:
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
			save_display_settings()

func save_display_settings():
	var config = ConfigFile.new()
	config.set_value("display", "window_width", DisplayServer.window_get_size().x)
	config.set_value("display", "window_height", DisplayServer.window_get_size().y)
	config.save(DISPLAY_CONFIG_PATH)
	print("窗口尺寸已保存: ", DisplayServer.window_get_size())

func _load_display_settings():
	var config = ConfigFile.new()
	var err = config.load(DISPLAY_CONFIG_PATH)
	
	var default_w = BASE_WIDTH * DEFAULT_SCALE
	var default_h = BASE_HEIGHT * DEFAULT_SCALE
	
	if err == OK:
		var w = config.get_value("display", "window_width", default_w)
		var h = config.get_value("display", "window_height", default_h)
		# 防止玩家缩得比基础分辨率还小导致 UI 挤爆
		w = maxi(w, BASE_WIDTH)
		h = maxi(h, BASE_HEIGHT)
		# ★ 防止配置里残留异常超大尺寸（如 5515×3309）导致 F5 窗口离谱：
		#   超过 MAX_SCALE 倍就回退到默认 2 倍（800×480，实际像素 2 倍）。
		if w > BASE_WIDTH * MAX_SCALE or h > BASE_HEIGHT * MAX_SCALE:
			w = default_w
			h = default_h
		DisplayServer.window_set_size(Vector2i(w, h))
	else:
		# 首次运行，应用默认 2 倍尺寸（800×480）
		DisplayServer.window_set_size(Vector2i(default_w, default_h))


func _input(event: InputEvent):
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var vp := get_viewport()
	if vp == null:
		return
	var focus := vp.gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or focus is SpinBox:
		return

	var step := 0
	if event.keycode == KEY_UP:
		step = 1
	elif event.keycode == KEY_DOWN:
		step = -1

	if step != 0:
		set_game_speed(game_speed + step)
		vp.set_input_as_handled()


func get_time_scale(speed_val: int) -> float:
	if speed_val >= 0:
		return 1.0 + float(speed_val)
	return 1.0 / (1.0 - float(speed_val))


func _apply_game_speed():
	Engine.time_scale = get_time_scale(game_speed)


func set_game_speed(new_val: int):
	var clamped = clamp(new_val, -2, 4)
	if game_speed == clamped:
		return
	game_speed = clamped
	_apply_game_speed()
	SignalBus.speed_changed.emit(game_speed)


# ============================================================
#  游戏状态重置
# ============================================================
func reset_all_game_state():
	InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.current_highlight_cells = {}

	TurnManager.all_acted = false
	TurnManager.is_moving = false
	TurnManager.is_ai_moving = false
	TurnManager.clear_ai_state()
	TurnManager.last_player_unit = null
	TurnManager.current_turn_team = TurnManager.Team.PLAYER
	TurnManager.is_game_over = false

	UnitManager.clear_all_units()

	is_non_combat_mode = false


func get_team_color(team_id: int, primary: bool = true) -> Color:
	return Config.get_team_color(team_id, primary)


func get_gray_color(primary: bool = true) -> Color:
	return Config.get_idle_color(0, primary)


func reset_battle_turn():
	current_battle_turn = 0


func increment_battle_turn():
	var now = Time.get_ticks_msec() / 1000.0
	if now - _last_increment_time < 0.05:
		return
	_last_increment_time = now
	current_battle_turn += 1


# ============================================================
#  单位解锁
# ============================================================
func _load_unlock_config():
	var path = Config.PATHS.UNIT_UNLOCK
	var default_units = ["swordsman", "spearman", "axeman"]

	if not FileAccess.file_exists(path):
		unlock_config = { "default_unlocked": default_units }
		unlocked_units = _filter_valid_unit_keys(default_units)
		return

	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	file.close()
	var data = JSON.parse_string(content)

	if data and data is Dictionary:
		unlock_config = data
		var arr: Array = []
		# ★ 测试期：开关开启时默认解锁全部非 boss 单位（动态取，新增单位自动纳入）
		if bool(data.get("unlock_all_non_boss", false)):
			arr = get_all_unlockable_unit_keys()
		else:
			var raw = data.get("default_unlocked", default_units)
			for item in raw:
				if item is String:
					arr.append(item)
		unlocked_units = _filter_valid_unit_keys(arr)
	else:
		unlock_config = { "default_unlocked": default_units }
		unlocked_units = _filter_valid_unit_keys(default_units)


## ★ 测试期：返回全部可解锁单位 key（排除 is_boss 单位）。
## 动态读取 unit_data，新增非 boss 单位会自动纳入；boss 永不计入。
func get_all_unlockable_unit_keys() -> Array:
	var result : Array = []
	for key in UnitDataManager.get_all_unit_ids():
		if not (key is String):
			continue
		var data : Dictionary = UnitDataManager.get_unit_data(key)
		if data.is_empty():
			continue
		if bool(data.get("is_boss", false)):
			continue
		result.append(key)
	return result


func _filter_valid_unit_keys(keys: Array) -> Array:
	var result : Array = []
	for k in keys:
		if not (k is String) or k == "":
			continue
		var key : String = UnitDataManager.normalize_unit_key(k)
		var data : Dictionary = UnitDataManager.get_unit_data(key)
		if data.is_empty():
			print("[Globals] 忽略未定义单位：%s" % k)
			continue
		# ★ boss 单位永不解锁（配置/存档/GM 均过滤）
		if bool(data.get("is_boss", false)):
			continue
		if key not in result:
			result.append(key)
	return result


func is_unit_unlocked(unit_name: String) -> bool:
	var key : String = UnitDataManager.normalize_unit_key(unit_name)
	return key in unlocked_units


func unlock_unit(unit_name: String):
	var key : String = UnitDataManager.normalize_unit_key(unit_name)
	if key == "":
		return
	var data : Dictionary = UnitDataManager.get_unit_data(key)
	if data.is_empty():
		print("[Globals] unlock_unit 忽略未定义单位：%s" % key)
		return
	if bool(data.get("is_boss", false)):
		return
	if key not in unlocked_units:
		unlocked_units.append(key)


func get_unlocked_units() -> Array:
	return unlocked_units.duplicate()


# ============================================================
#  单位资格层（地图/剧情/事件解锁，需守火者花魂正式解锁）
# ============================================================
func make_unit_eligible(unit_name: String):
	var key : String = UnitDataManager.normalize_unit_key(unit_name)
	if key == "":
		return
	if UnitDataManager.get_unit_data(key).is_empty():
		print("[Globals] make_unit_eligible 忽略未定义单位：%s" % key)
		return
	if key in GameState.eligible_units:
		return
	GameState.eligible_units.append(key)
	print("[Globals] 残魂资格解锁：%s" % key)


func is_unit_eligible(unit_name: String) -> bool:
	var key : String = UnitDataManager.normalize_unit_key(unit_name)
	return key in GameState.eligible_units


func get_eligible_units() -> Array:
	return GameState.eligible_units.duplicate()


# ============================================================
#  地图解锁单位 → 可唤醒单位映射
# ============================================================

func get_map_unlock_units() -> Array:
	var raw : Array = unlock_config.get("map_unlock_units", [])
	var result : Array = []
	for k in raw:
		if not (k is String) or k == "":
			continue
		var key : String = UnitDataManager.normalize_unit_key(k)
		if key not in result:
			result.append(key)
	return result


func is_map_unlock_unit(unit_name: String) -> bool:
	var key : String = UnitDataManager.normalize_unit_key(unit_name)
	return key in get_map_unlock_units()


func get_map_unlock_mapping() -> Dictionary:
	var raw : Variant = unlock_config.get("map_unlock_mapping", {})
	if not (raw is Dictionary):
		return {}
	var result : Dictionary = {}
	var d : Dictionary = raw
	for k in d:
		if not (k is String) or k == "":
			continue
		var key : String = UnitDataManager.normalize_unit_key(k)
		var arr : Variant = d[k]
		var resolved : Array = []
		if arr is Array:
			for u in arr:
				if u is String and u != "":
					var uk : String = UnitDataManager.normalize_unit_key(u)
					if uk not in resolved:
						resolved.append(uk)
		result[key] = resolved
	return result


func get_initial_candidates() -> Array:
	var raw : Variant = unlock_config.get("initial_candidates", [])
	var result : Array = []
	if raw is Array:
		for k in raw:
			if not (k is String) or k == "":
				continue
			var key : String = UnitDataManager.normalize_unit_key(k)
			if key not in result:
				result.append(key)
	return result


func resolve_map_unlock_units(map_unlock_ids: Array) -> Array:
	var mapping : Dictionary = get_map_unlock_mapping()
	var result : Array = []
	for raw in map_unlock_ids:
		if not (raw is String) or raw == "":
			continue
		var key : String = UnitDataManager.normalize_unit_key(raw)
		var to_unlock : Array = []
		
		if mapping.has(key) and not mapping[key].is_empty():
			for u in mapping[key]:
				to_unlock.append(u)
		else:
			to_unlock.append(key)
			
		for u in to_unlock:
			if u not in result:
				result.append(u)
	return result
	

# ============================================================
#  道具解锁
# ============================================================
func _load_item_unlock_config():
	var path = Config.PATHS.ITEM_UNLOCK
	var raw_items = []
	if not FileAccess.file_exists(path):
		raw_items = ["iron_sword", "steel_spear", "battle_axe", "longbow", "healing_staff", "fire_spellbook", "wooden_shield"]
	else:
		var file = FileAccess.open(path, FileAccess.READ)
		var content = file.get_as_text()
		file.close()
		var data = JSON.parse_string(content)
		if data and data is Dictionary:
			raw_items = data.get("default_unlocked", [])
		else:
			raw_items = ["iron_sword", "steel_spear", "battle_axe", "longbow", "healing_staff", "fire_spellbook", "wooden_shield"]

	var arr: Array = []
	for item in raw_items:
		if item is String:
			arr.append(item)
	item_unlocked_items = arr

	merge_default_unlocked_items()


## ★ v8.x：把 item_unlock.json 的默认解锁并入当前 unlocked_items（合并式：默认项永远保留）。
##   旧存档里的 unlocked_items 可能残留旧版本道具 id（如 wooden_shield / iron_armor），
##   读档后必须再并一次默认项，否则防具图鉴与商店池会缩水成几件。
func merge_default_unlocked_items():
	for item_id in item_unlocked_items:
		if item_id not in unlocked_items:
			unlocked_items.append(item_id)


func is_item_unlocked(item_id: String) -> bool:
	return item_id in unlocked_items


func unlock_item(item_id: String):
	if item_id not in unlocked_items:
		unlocked_items.append(item_id)


func get_unlocked_items() -> Array:
	return unlocked_items.duplicate()


# ============================================================
#  特技解锁
# ============================================================
func _load_talent_unlock_config():
	unlocked_talents.clear()
	var stage : int = GameState.tutorial_stage
	var default_talents : Array = TalentManager.get_default_unlocked_talents()
	for tid in default_talents:
		var data = TalentManager.get_talent_data(tid)
		if data and data.tutorial_stage <= stage:
			unlocked_talents.append(tid)
	print("[Globals] 加载默认词条解锁：stage=%d，共 %d 个" % [stage, unlocked_talents.size()])


func is_talent_unlocked(talent_id: String) -> bool:
	return talent_id in unlocked_talents


func unlock_talent(talent_id: String):
	if talent_id not in unlocked_talents:
		unlocked_talents.append(talent_id)
		print("词条解锁：", talent_id)


func get_unlocked_talents() -> Array:
	return unlocked_talents.duplicate()


# ★ v5.16 废弃：魂解锁天赋通道已移除，改由地图进度解锁（ProgressUnlockManager）。
# 以下接口保留签名以兼容旧存档 / 编辑器 / 外部调用，不再消耗魂、不再直接解锁。
func can_soul_unlock_talent(_talent_id: String) -> bool:
	return false


func get_talent_soul_cost(_talent_id: String) -> int:
	return -1


func soul_unlock_talent(talent_id: String) -> bool:
	push_warning("[Globals] 魂解锁天赋已废弃（%s），请通过地图进度解锁" % talent_id)
	return false


func is_talent_story_locked(talent_id: String) -> bool:
	if talent_id in unlocked_talents:
		return false
	var data = TalentManager.get_talent_data(talent_id)
	if not data:
		return false
	return data.unlock_type == "story"


func reload_talent_unlock():
	var stage : int = GameState.tutorial_stage
	var default_talents : Array = TalentManager.get_default_unlocked_talents()

	var preserved : Array = []
	for tid in unlocked_talents:
		var data = TalentManager.get_talent_data(tid)
		if data and data.unlock_type != "default":
			preserved.append(tid)

	unlocked_talents.clear()
	for tid in default_talents:
		var data = TalentManager.get_talent_data(tid)
		if data and data.tutorial_stage <= stage:
			unlocked_talents.append(tid)

	for tid in preserved:
		if tid not in unlocked_talents:
			unlocked_talents.append(tid)

	print("[Globals] 词条解锁重载：stage=%d，共 %d 个" % [stage, unlocked_talents.size()])


# ============================================================
#  确认对话框
# ============================================================
func show_confirm(parent: Node, message: String, confirm_text: String = "确定", cancel_text: String = "取消", confirm_cb: Callable = Callable(), cancel_cb: Callable = Callable(), show_cancel: bool = true, esc_cancel: bool = true):
	for child in parent.get_children():
		if child is CanvasLayer:
			var scr = child.get_script()
			if scr and scr.resource_path.ends_with("ConfirmUI.gd"):
				return
	var ui = load(Config.PATHS.CONFIRM_UI)
	if not ui:
		return
	var instance = ui.instantiate()
	parent.add_child(instance)
	instance.show_confirm(message, confirm_text, cancel_text, confirm_cb, cancel_cb, show_cancel, 0, esc_cancel)
	return instance  # ★ v5.13：返回实例，调用方可设置奖励图标等额外内容


## ★ v6.53：双选项选择面板（强化/转向），data_a/data_b 见 ConfirmUI.show_choice
func show_choice(parent: Node, title: String, data_a: Dictionary, data_b: Dictionary, cancel_cb: Callable = Callable(), horizontal: bool = false):
	for child in parent.get_children():
		if child is CanvasLayer:
			var scr = child.get_script()
			if scr and scr.resource_path.ends_with("ConfirmUI.gd"):
				return null
	var ui = load(Config.PATHS.CONFIRM_UI)
	if not ui:
		return null
	var instance = ui.instantiate()
	parent.add_child(instance)
	instance.show_choice(title, data_a, data_b, cancel_cb, horizontal)
	return instance


# ============================================================
#  结算面板
# ============================================================
func get_reward_summary() -> CanvasLayer:
	if _reward_summary_instance != null and is_instance_valid(_reward_summary_instance):
		return _reward_summary_instance

	var root = get_tree().root
	var existing = root.get_node_or_null(REWARD_SUMMARY_NODE_NAME)
	if existing:
		_reward_summary_instance = existing
		return existing

	var scene = load(REWARD_SUMMARY_PATH)
	if not scene:
		return null
	var inst = scene.instantiate()
	inst.name = REWARD_SUMMARY_NODE_NAME
	root.add_child(inst)
	_reward_summary_instance = inst
	return inst


# ============================================================
#  遗物转发
# ============================================================
func is_relic_unlocked(relic_id: String) -> bool:
	return RelicManager.is_relic_unlocked(relic_id)


func unlock_relic(relic_id: String):
	RelicManager.unlock_relic(relic_id)


func get_unlocked_relics() -> Array:
	return RelicManager.get_unlocked_relics()


# ============================================================
#  本轮结算
# ============================================================
func show_cycle_reward() -> void:
	MusicManager.play_defeat_music()

	var earned_soul : int = max(0, GameState.soul - GameState.cycle_start_soul)

	var summary = get_reward_summary()
	if not summary:
		return

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	summary.setup_reward(0, earned_soul, [], true, "本轮结算")
	summary.open()
	await summary.confirmed
	summary.close()


func get_unit_unlock_cost(unit_type: String) -> int:
	var key : String = UnitDataManager.normalize_unit_key(unit_type)
	var costs = unlock_config.get("unlock_costs", {})
	return int(costs.get(key, 50))


func toggle_info_mode():
	info_mode = InfoMode.NARRATIVE if info_mode == InfoMode.GAMEPLAY else InfoMode.GAMEPLAY
	SignalBus.info_mode_changed.emit(info_mode)
