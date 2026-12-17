extends Node2D
class_name Battlefield

const BOSS_NODE_TYPE = MapNode.NodeType.BOSS
## ★ v7.50：暴击预警色统一取伤害跳字脚本的 CRIT_COLOR（改色只改 DamagePopup 一处）
const DAMAGE_POPUP_SCRIPT := preload("res://function/script/DamagePopup.gd")

@export var map_data : MapData = null
@export var transition_delay_before_fade : float = 0.5
@export var transition_delay_after_fade : float = 0.5

@onready var victory_panel : Panel = $VictoryLayer/VictoryPanel
@onready var victory_label : Label = $VictoryLayer/VictoryPanel/VictoryLabel
@onready var victory_image : TextureRect = $VictoryLayer/VictoryPanel/ResultImage
@onready var victory_button : Button = $VictoryLayer/VictoryPanel/VictoryButton
# ★ v6.72at：回合提示底图由 ColorRect 换成 Panel（8bit_style_box_info.tres），
#   节点名与路径不变，类型收到 Control 以免类型不匹配。
@onready var turn_overlay : Control = $TurnLayer/TurnRect
@onready var cursor_layer : CanvasLayer = $CursorLayer
@onready var cursor : TextureRect = $CursorLayer/Cursor
@onready var highlight_manager : HighlightManager = $HighlightManager
@onready var movement_animator : MovementAnimator = $MovementAnimator
@onready var ui_manager : UIManager = $UIManager
@onready var turnlayer_manager : TurnLayerManager = $TurnLayerManager
@onready var camera_controller : CameraController = $Camera2D
@onready var menu_blocker : ColorRect = $MenuBlocker
@onready var info_panel : PanelContainer = $Info/InfoPanel
@onready var info_text_label : RichTextLabel = $Info/InfoPanel/VBox/InfoTextLabel
@onready var soul_fire_bar : ProgressBar = $HUD/SoulFireHUD/SoulFireBar
@onready var soul_fire_label : Label = $HUD/SoulFireHUD/SoulFireLabel

# ★ v7.28：魂火 HUD 两态配色——文字与 bar 共用同一口径，不写中文状态字，只用颜色表达。
#   0 ~ <阈值 白（未爆发）/ ≥阈值 ~ max 橙（爆发）。
const SF_COLOR_NORMAL : Color = Color.WHITE                   # 未爆发
const SF_COLOR_BURST  : Color = Color(0.91, 0.49, 0.27, 1.0)  # 爆发橙
var _sf_bar_style_normal : StyleBoxFlat = null
var _sf_bar_style_burst : StyleBoxFlat = null

@onready var setting_panel : PanelContainer = $SettingBar/SettingPanel
@onready var back_camp_btn : Button = $SettingBar/SettingPanel/SettingContainer/BackCampBtn
@onready var back_to_menu_btn : Button = $SettingBar/SettingPanel/SettingContainer/BackToMenuBtn
@onready var setting_btn : Button = $SettingBar/SettingPanel/SettingContainer/SettingBtn
@onready var team_view_btn : Button = $SettingBar/SettingPanel/SettingContainer/TeamViewBtn

@onready var team_view_panel : PanelContainer = $TeamViewLayer/TeamViewPanel
@onready var team_view_container : VBoxContainer = $TeamViewLayer/TeamViewPanel/TeamViewContainer

@onready var setting_menu_panel : Panel = $SettingMenuLayer/SettingMenuPanel

@onready var speed_indicator : Label = $HUD/SpeedIndicator
@onready var turn_count_label : Label = $HUD/TurnCountIndicator
@onready var hint_label : Label = $HUD/HintLabel
@onready var relic_icon_container = $HUD/RelicIconContainer

const PERFORMANCE_DURATION : float = 0.5
# ★ v6.83：单位信息面板加宽 20px（信息换行太多）；地形面板保持 72（内容短，不必跟着宽）。
const INFO_PANEL_WIDTH : float = 92.0
const TERRAIN_PANEL_WIDTH : float = 92.0
const INFO_PANEL_MARGIN : float = 8.0
# ★ v6.86：单位面板分区——用空行留白代替横线，视觉更干净
const _INFO_DIVIDER : String = ""
# ★ v6.96：信息面板 BBCode 颜色——爆发/技能可用橙色，不可用灰色。
const _INFO_COLOR_READY : String = "#e87d44"
const _INFO_COLOR_COOLDOWN : String = "#888888"

const AVATAR_SIZE : float = 54.0
# ★ v6.83：面板加宽后头像间距略增，避免紧贴面板边框
const AVATAR_GAP : float = 6.0

const POPUP_QUEUE_INTERVAL : float = 0.15
const POPUP_STACK_HEIGHT : float = 14.0
const POPUP_MAX_STACK : int = 3

const ENEMY_THREAT_INCLUDE_OCCUPIED : bool = false

var _last_middle_click_time: int = 0
const DOUBLE_CLICK_MS: int = 300

# v5.1 输入锁死看门狗：防止偶发的 transition/lock 状态永久卡住导致无法操作
var _input_lock_watchdog_ms : int = 0
const INPUT_LOCK_WATCHDOG_TIMEOUT_MS : int = 12000

# v5.2 战斗就绪看门狗：_ready() 的 await 链若在导出包里因资源加载/信号竞态挂起，
# is_battle_ready() 会恒为 false，原看门狗在该分支直接 return，导致输入永久锁死。
var _battle_ready_watchdog_ms : int = 0
const BATTLE_READY_WATCHDOG_TIMEOUT_MS : int = 12000


# 缓存敌人危险区，避免每帧重算
var _enemy_danger_zones : Dictionary = {}
var _danger_indicators : Array[Node] = []

var _cached_info_unit: Unit = null
var _cached_info_cell: Vector2i = Vector2i(-999, -999)
var _cached_info_has_orb: bool = false   ## 该格掉落物缓存，避免静止时 tooltip 不刷新
## ★ v7.96：鼠标正悬停在遗物/光环图标上——CursorController 据此暂停每帧 hide，
##   否则遗物信息面板"mouse_entered 显示 → 同帧 force_hide 隐藏"瞬间消失。
##   public：由 PanelManager / CursorController 跨组件读写。
var relic_hovering: bool = false
var _ash_tile_layer : Node2D = null      ## ★ v7.22：灰烬地块图标层（fire001.png 序列帧循环特效）
var _ash_fx_nodes : Dictionary = {}      ## cell -> LoopingEffectSprite；差异更新用，避免每次同步重置动画
var _looping_effect_scene : PackedScene = null

var _terrain_info_panel : PanelContainer = null
var _terrain_info_label : Label = null

var _map_loader : MapLoader = null
var _non_combat_handler : NonCombatHandler = null
var _function_handler : FunctionHandler = null
var _cursor_controller : CursorController = null
var _panel_manager : PanelManager = null
var _ui_binder : UIBinder = null
var _turn_controller : TurnController = null
var _victory_handler : VictoryHandler = null
var _drag_move_controller : DragMoveController = null

var _attack_effect_layer : AttackEffectLayer = null
var _damage_popup_layer : CanvasLayer = null
var _damage_popup_queue : Dictionary = {}
var _damage_popup_busy : Dictionary = {}
var _damage_preview_panel : PanelContainer = null
var _damage_preview_label : Label = null

## ★ v8.x：升级弹窗队列——同一次攻击可能让多个单位升级（顺劈/多杀），
##   逐条弹给玩家看，队列清空才恢复游戏。暂停开关只在 _drain_level_up_queue 里动。
##   弹窗本体是通用面板 InfoPanelUI（layout_id = "level_up"），文案与配色全在
##   content/data/config/ui_panel_layouts.json，战场这边只负责「何时弹、弹什么数据」。
var _level_up_queue : Array = []
var _level_up_popup : InfoPanelUI = null
## 弹窗关闭的那一帧，战场必须继续吞掉输入：
## 弹窗的 _input 先于 Battlefield 执行，关闭瞬间 _level_up_popup 已置空、
## 树也已解除暂停，若不额外拦一帧，关闭弹窗的那次点击会漏给战场当成攻击/移动。
var _level_up_closed_frame : int = -1

var map_grid_size : Vector2i = MapConst.DEFAULT_MAP_SIZE
var _initialized : bool = false
var map_functions : Dictionary = {}
## ★ v6.58：胜利条件配置，由 MapLoader 从地图场景的 VictoryObjectiveTrigger 提取。
## ObjectiveManager 以此为准（唯一权威源），空字典=默认全灭。
var victory_objective_config : Dictionary = {}
var is_non_combat_mode: bool = false
var non_combat_back_button: Button = null
var current_node_type: int = MapNode.NodeType.NORMAL
var _victory_processed : bool = false
var _is_reward_ui_active : bool = false
var is_first_turn : bool = true

var _hint_override_text : String = ""
var _hint_override_until : float = 0.0

var _marked_targets : Dictionary = {}
var _objective_banner : Label = null

var _show_all_hp_bars : bool = true
var _suppressed_range_unit : Unit = null

var _auto_battle_manager : AllyAutoBattleManager = null

func _ready():
	TurnManager.set_battle_ready(false)
	Globals.is_transitioning = true
	# ★ v5.15：开局强制清零所有「跨场景弹窗/演出」标志。
	# 这些标志是 autoload 全局量，若上一段流程（营地/装备界面/对话）未正常收尾，
	# 会被带进战斗，使 _wait_for_ui_clear 永久等待、CursorController 锁死输入。
	Globals.is_dialogue_active = false
	Globals.is_item_get_popup_active = false
	Globals.is_confirm_ui_active = false
	Globals.is_reward_summary_active = false
	Globals.is_attack_menu_active = false
	Globals.is_equip_menu_active = false

	SoulFireManager.current = clampi(GameState.soul_fire_current, 0, SoulFireManager.get_max_carried())

	if not SoulFireManager.soul_fire_changed.is_connected(_on_soul_fire_changed):
		SoulFireManager.soul_fire_changed.connect(_on_soul_fire_changed)
	_on_soul_fire_changed(SoulFireManager.current, SoulFireManager.get_max_carried())

	# ★ v7.22/v7.40：灰烬地块图标层（fire001.png 16×16）。
	#   ★ v7.40：地块会投放在敌人所站格子，单位精灵 z_index=2；若火焰层在单位下方
	#   会被完全盖住（居中后尤其是这样）。提到 z_index=3 让灼烧标记浮在单位之上、
	#   状态图标(11)之下，确保站在地块上的敌人也能看到火焰。
	_looping_effect_scene = load(Config.PATHS.LOOPING_EFFECT_SCENE) as PackedScene
	_ash_tile_layer = Node2D.new()
	_ash_tile_layer.name = "AshTileLayer"
	_ash_tile_layer.z_index = 3
	_ash_tile_layer.z_as_relative = false
	add_child(_ash_tile_layer)
	# 保证火焰层排在地图实例节点之后：地图加载时会 move_child(...,0) 置顶到索引0，
	# 但显式再移一次到末尾，避免同 z 层级下被地图装饰物覆盖。
	call_deferred("_move_ash_layer_on_top")
	if not SignalBus.request_ash_tiles_changed.is_connected(_sync_ash_tile_visuals):
		SignalBus.request_ash_tiles_changed.connect(_sync_ash_tile_visuals)
	# ★ v8.x：外部位置变化（撤销移动等）后刷新核心特性范围光环格
	if not SignalBus.request_refresh_aura_ranges.is_connected(_on_refresh_aura_ranges):
		SignalBus.request_refresh_aura_ranges.connect(_on_refresh_aura_ranges)

	if victory_panel:
		victory_panel.visible = false
		PanelRevealer.force_hide(victory_panel)

	_victory_processed = false
	_is_reward_ui_active = false

	var node_list = {
		"victory_panel": victory_panel,
		"turn_overlay": turn_overlay,
		"cursor": cursor,
		"highlight_manager": highlight_manager,
		"menu_blocker": menu_blocker,
		"info_panel": info_panel,
		"setting_panel": setting_panel,
		"hint_label": hint_label
	}
	for node_name in node_list:
		if not node_list[node_name]:
			print("警告：节点 '", node_name, "' 未找到！")

	_cursor_controller = CursorController.new(self)
	add_child(_cursor_controller)
	_cursor_controller.set_locked(true)
	_panel_manager = PanelManager.new(self)
	add_child(_panel_manager)
	_panel_manager.init()

	_map_loader = MapLoader.new(self)
	_non_combat_handler = NonCombatHandler.new(self)
	add_child(_non_combat_handler)
	_function_handler = FunctionHandler.new(self)
	add_child(_function_handler)

	_turn_controller = TurnController.new(self)
	add_child(_turn_controller)
	_victory_handler = VictoryHandler.new(self)
	add_child(_victory_handler)

	_ui_binder = UIBinder.new(self)
	add_child(_ui_binder)

	_drag_move_controller = DragMoveController.new(self)
	add_child(_drag_move_controller)
	_drag_move_controller.setup()

	# ★ 自动战斗调度
	_auto_battle_manager = AllyAutoBattleManager.new(self)
	add_child(_auto_battle_manager)
	Globals.is_auto_battle = false

	# ★ 特效层先建、跳字层后建：同层时后建者绘制在上，伤害数字盖在特效之上。
	#   CanvasLayer 保证整体在单位 Node2D 之上、HUD(layer>=5) 之下。
	#   ★ v8.x：跳到 layer 2 —— 后处理 bloom 在 layer 1，跳字要盖在它上面才不会被糊掉。
	var layer_scene := load(Config.PATHS.ATTACK_EFFECT_LAYER_SCENE) as PackedScene
	if layer_scene:
		_attack_effect_layer = layer_scene.instantiate() as AttackEffectLayer
		if _attack_effect_layer:
			_attack_effect_layer.name = "AttackEffectLayer"
			add_child(_attack_effect_layer)
			_attack_effect_layer.initialize()

	_damage_popup_layer = CanvasLayer.new()
	_damage_popup_layer.name = "DamagePopupLayer"
	_damage_popup_layer.layer = 2
	add_child(_damage_popup_layer)

	if not UnitManager.unit_removed.is_connected(_on_unit_removed_death):
		UnitManager.unit_removed.connect(_on_unit_removed_death)
	if not UnitManager.unit_removed.is_connected(_on_unit_removed_for_vengeance):
		UnitManager.unit_removed.connect(_on_unit_removed_for_vengeance)

	if hint_label:
		hint_label.text = "双击中键结束回合"

	if _initialized:
		return
	_initialized = true
	_cursor_controller.init_cursor()

	team_view_panel.visible = false
	setting_menu_panel.visible = false

	if victory_panel:
		victory_panel.visible = false

	_ui_binder.bind_all()

	# ★ v6.34（B1）：build 觉醒仪式反馈
	if not SignalBus.build_awakened.is_connected(_on_build_awakened):
		SignalBus.build_awakened.connect(_on_build_awakened)
	# ★ v6.59：阵型系统已移除，不再监听阵型连线

	if turn_overlay:
		turn_overlay.modulate = Color(1, 1, 1, 0)
		Globals.is_fading = false

	if GameState.current_map_data:
		var map_to_load = GameState.current_map_data
		if not map_to_load.scene:
			_map_loader.load_default_map()
		else:
			_map_loader.load_map(map_to_load)
	else:
		_map_loader.load_default_map()

	if not map_data:
		var map_pixel_size = Vector2(map_grid_size.x * MapConst.CELL_SIZE, map_grid_size.y * MapConst.CELL_SIZE)
		if camera_controller:
			camera_controller.set_map_boundary(Rect2(Vector2.ZERO, map_pixel_size))

	if camera_controller:
		camera_controller.set_grid_size(MapConst.CELL_SIZE)
		var viewport_size = get_viewport().get_visible_rect().size
		camera_controller.set_edge_scroll_margin(viewport_size.x * 0.16)

	if info_panel:
		info_panel.visible = false
	if setting_panel:
		setting_panel.visible = false

	InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.current_highlight_cells = {}

	TurnManager.all_acted = false
	TurnManager.is_moving = false
	TurnManager.is_ai_moving = false
	TurnManager.clear_ai_state()
	TurnManager.last_player_unit = null
	TurnManager.current_turn_team = TurnManager.Team.PLAYER

	if highlight_manager:
		highlight_manager.clear_highlight()
		highlight_manager.clear_aura_ranges()  # ★ v8.x：换场清空常驻范围光环格
	_cursor_controller.clear_attack_indicator()

	if menu_blocker:
		menu_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
		menu_blocker.visible = false
		if not menu_blocker.gui_input.is_connected(_on_menu_blocker_clicked):
			menu_blocker.gui_input.connect(_on_menu_blocker_clicked)
		menu_blocker.size = Vector2(map_grid_size.x * MapConst.CELL_SIZE, map_grid_size.y * MapConst.CELL_SIZE)
		menu_blocker.position = Vector2.ZERO
		menu_blocker.z_index = UIConst.MENU_BLOCKER_Z_INDEX

	var is_boss : bool = GameState.current_map_data and GameState.current_map_data.node_type == MapNode.NodeType.BOSS

	var is_non_combat = GameState.current_map_data and GameState.current_map_data.node_type in [
		MapNode.NodeType.TREASURE,
		MapNode.NodeType.FORGE,
		MapNode.NodeType.CHAPEL,
	]

	if is_non_combat:
		await _non_combat_handler.setup_non_combat_mode()
		await get_tree().process_frame

		if back_camp_btn:
			for conn in back_camp_btn.pressed.get_connections():
				back_camp_btn.pressed.disconnect(conn.callable)
			back_camp_btn.pressed.connect(_on_back_camp_pressed)
			back_camp_btn.text = "回到营地"

		if back_to_menu_btn:
			for conn in back_to_menu_btn.pressed.get_connections():
				back_to_menu_btn.pressed.disconnect(conn.callable)
			back_to_menu_btn.pressed.connect(_on_back_to_menu_pressed)
			back_to_menu_btn.text = "中断游戏"

		BossMechanicManager.setup_for_node(false)
		if ObjectiveManager:
			ObjectiveManager.setup_for_config({})

		TurnManager.start_turn(TurnManager.Team.PLAYER)
		_panel_manager.update_relic_icons()
		return

	# ★ 触发 Boss 战前专属对话（仅限 unit_data.json 配置的钩子）
	if is_boss:
		for u in UnitManager.unit_list:
			if not is_instance_valid(u):
				continue
			if u.unit_stats.team_id != 1:
				continue
			if not u.unit_stats.is_boss:
				continue
			var hook_id : String = str(u.unit_stats.boss_dialogue_hooks.get("battle_start", ""))
			if hook_id != "" and StoryManager.play_dialogue_by_id(hook_id):
				# ★ v5.1 修复：不能用裸 await dialogue_finished。
				# 若对话 UI 未加载、信号在 await 建立前已发出、或对话被别处打断，
				# 该信号将永不触发 → _ready() 永久挂起 → start_turn() 不执行
				# → is_battle_ready 恒 false + is_transitioning 恒 true → 进战斗后点击/空格/拖拽全失效。
				await _await_dialogue_with_timeout(6.0)
				# 对话一结束，立刻锁死过渡状态和光标，不给任何钻空子的机会
				Globals.is_transitioning = true
				_cursor_controller.set_locked(true)
			break

	if MusicManager:
		MusicManager.stop_music()
		MusicManager._saved_stream = null
		MusicManager._saved_position = 0.0

	BossMechanicManager.setup_for_node(is_boss)

	if ObjectiveManager:
		# ★ v6.58：胜利条件以地图场景里的 VictoryObjectiveTrigger 为准
		ObjectiveManager.setup_for_config(victory_objective_config)

	if WaveManager:
		_connect_wave_signals()
		WaveManager.setup_for_node(GameState.current_map_data, self)

	await get_tree().process_frame
	TurnManager.start_turn(TurnManager.Team.PLAYER)

	if back_camp_btn:
		for conn in back_camp_btn.pressed.get_connections():
			back_camp_btn.pressed.disconnect(conn.callable)
		back_camp_btn.pressed.connect(_on_back_camp_pressed)
		back_camp_btn.text = "回到营地"

	if back_to_menu_btn:
		for conn in back_to_menu_btn.pressed.get_connections():
			back_to_menu_btn.pressed.disconnect(conn.callable)
		back_to_menu_btn.pressed.connect(_on_back_to_menu_pressed)
		back_to_menu_btn.text = "中断游戏"

	InputManager.ui_manager = ui_manager

	_panel_manager.update_relic_icons()

	_victory_processed = false
	_is_reward_ui_active = false

	if not is_non_combat_mode:
		var alive_player : int = 0
		var alive_enemy : int = 0
		for u in UnitManager.unit_list:
			if u.hit_points <= 0:
				continue
			if u.unit_stats.team_id == 0:
				alive_player += 1
			else:
				alive_enemy += 1
		if alive_player == 0:
			TurnManager.is_game_over = true
			await get_tree().process_frame
			SignalBus.request_show_victory.emit(1)
			return
		if alive_enemy == 0:
			TurnManager.is_game_over = true
			await get_tree().process_frame
			SignalBus.request_show_victory.emit(0)
			return

	_turn_controller.apply_team_buffs()
	# ★ v6.59：阵型系统已移除

	if _victory_handler:
		_victory_handler.record_battle_start_hp()

	if setting_panel:
		PanelRevealer.force_hide(setting_panel)
	if setting_menu_panel:
		PanelRevealer.force_hide(setting_menu_panel)
	if team_view_panel:
		PanelRevealer.force_hide(team_view_panel)
	if victory_panel:
		PanelRevealer.force_hide(victory_panel)

	if not ItemBattlefieldManager:
		pass

	_marked_targets.clear()
	print("Battlefield _ready 完成")
	_create_terrain_info_panel()
	_create_damage_preview_panel()
	
	is_first_turn = true

func _build_battle_start_context() -> Dictionary:
	var md: MapData = GameState.current_map_data
	var node_type: int = md.node_type if md != null else MapNode.NodeType.NORMAL
	var is_boss: bool = (node_type == MapNode.NodeType.BOSS)
	var is_elite: bool = (node_type == MapNode.NodeType.ELITE)
	var is_start: bool = false  # ★ v6.47：START节点类型已废弃

	# ★ v6.75：单位不再带流派标签，改从防具统计
	var tags: Array = SetBonusManager.get_team_armor_tag_counts().keys()

	return {
		"node_type": node_type,
		"is_boss": is_boss,
		"is_elite": is_elite,
		"is_start": is_start,
		"current_day": GameState.current_day,
		"map_name": md.map_name if md != null else "",
		"tutorial_stage": GameState.tutorial_stage,
		"total_run_count": GameState.total_run_count,
		"team_tags": tags,
	}


# ============================================================
#  提示条
# ============================================================
func _set_hint_override(text : String, duration : float = 1.0):
	_hint_override_text = text
	_hint_override_until = Time.get_ticks_msec() / 1000.0 + duration

func _update_hint_label():
	if hint_label == null: return
	var now := Time.get_ticks_msec() / 1000.0

	# 0. 强制覆盖提示（优先级最高）
	if now < _hint_override_until and _hint_override_text != "":
		hint_label.text = _hint_override_text
		return

	# 0.5 自动战斗提示（轮流播报，不再提示中键）
	if Globals.is_auto_battle:
		if _auto_battle_manager and _auto_battle_manager.is_pending():
			hint_label.text = "自动战斗待生效（空格键关闭）"
			return
		var cycle = int(Time.get_ticks_msec() / 3000.0) % 2
		if cycle == 0:
			hint_label.text = "空格键取消自动战斗"
		else:
			hint_label.text = "自动战斗中"
		return

	# 1. 非玩家回合 / AI行动中 / 播放动画时，统一显示"不可操作"
	if TurnManager.current_turn_team != TurnManager.Team.PLAYER or TurnManager.is_ai_moving or Globals.is_performing_action:
		hint_label.text = "不可操作"
		return

	# 2. 拖拽中提示
	if _drag_move_controller and _drag_move_controller.is_dragging():
		var hint := _drag_move_controller.get_drag_hint()
		if hint == "":
			hint = "释放左键移动 / 攻击"
		hint_label.text = hint
		return

	# 是否有可撤销操作（已移动且未攻击）
	var last_moved = TurnManager.last_moved_unit
	var can_undo = last_moved != null and is_instance_valid(last_moved) and last_moved.has_moved and not last_moved.has_attacked

	# 3. 已选中单位
	var sel = InputManager.selected_unit
	if sel != null and is_instance_valid(sel) and sel.hit_points > 0:
		if sel.unit_stats.team_id != 0:
			hint_label.text = "不可操作单位"
		else:
			if not sel.can_act_this_turn or sel.has_acted:
				hint_label.text = "待机单位"
			elif sel.remaining_move <= 0:
				hint_label.text = "双击待机 / 拖拽攻击"
			else:
				hint_label.text = "按住左键拖拽单位"
		return

	# 4. 鼠标悬停单位
	var mouse_cell := world_to_grid(get_global_mouse_position())
	var hover_unit := UnitManager.get_unit_at_cell(mouse_cell)
	if hover_unit != null and is_instance_valid(hover_unit) and hover_unit.hit_points > 0:
		if hover_unit.unit_stats.team_id != 0:
			hint_label.text = "不可操作单位"
		else:
			if not hover_unit.can_act_this_turn or hover_unit.has_acted:
				hint_label.text = "待机单位"
			elif hover_unit.remaining_move <= 0:
				hint_label.text = "双击待机 / 拖拽攻击"
			else:
				hint_label.text = "按住左键拖拽单位"
		return

	# 5. 可撤销操作：独立提示，不与其他信息组合
	if can_undo:
		hint_label.text = "右键撤销"
		return

	# 6. 默认状态（轮流播报常规操作）
	var cycle_default = int(Time.get_ticks_msec() / 3000.0) % 2
	if cycle_default == 0:
		hint_label.text = "中键双击结束回合"
	else:
		hint_label.text = "空格键开启自动战斗"

# ============================================================
#  选中 / 取消选中
# ============================================================
func select_unit(unit: Unit):
	if not is_instance_valid(unit):
		return

	InputManager.selected_unit = unit
	InputManager.interaction_phase = InputManager.Phase.IDLE

	_on_request_show_info(unit)
	_show_unit_ranges(unit)
	SoundManager.play_select_sound()


func deselect_unit():
	InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	SignalBus.request_hide_info.emit()
	SignalBus.request_clear_highlight.emit()

# ============================================================
#  信号回调
# ============================================================
func _on_unit_removed_for_vengeance(unit: Unit, team: int):
	if team != 0: return
	if not is_instance_valid(unit): return
	for u in UnitManager.unit_list:
		if not is_instance_valid(u): continue
		if u.unit_stats.team_id != 0: continue
		if u == unit: continue
		if u.vengeance_triggered: continue
		var inst = u.get_talent_instance("vengeance")
		if inst and inst.is_active:
			u.buff_attack_percent += 0.30
			u.vengeance_triggered = true


func _on_unit_removed_death(unit: Unit, team: int):
	# ★ v8.x：光环提供者（壁垒/龙威）阵亡 → 它的范围格必须消失，全体箭头重算。
	#   其余单位阵亡不影响任何范围格，不触发刷新。
	if _turn_controller:
		_turn_controller.refresh_aura_after_remove(unit)
	if team != 0: return
	if not is_instance_valid(unit): return
	if unit.hit_points > 0: return

	# ★ 新增：我方单位阵亡 → 补偿大量魂火（让玩家有机会反打/魂火爆发）
	if SoulFireManager:
		var gain : int = SoulFireManager.ALLY_DEATH_GAIN
		if gain > 0:
			SoulFireManager.add(gain)
			SignalBus.request_hint_override.emit("★ 队友阵亡，魂火 +%d" % gain, 1.5)

	# v5.1：阵亡单位不走战后同步，先在此把临时属性增量从持久层扣回
	unit.revert_battle_temp_stats()

	for ud in GameState.party:
		if ud.unit_name == unit.unit_stats.unit_name and ud.display_name == unit.unit_stats.display_name:
			ud.is_dead = true
			ud.hit_points = 0
			break

func _on_request_clear_highlight():
	var mouse_cell = world_to_grid(get_global_mouse_position())
	highlight_manager.clear_highlight(mouse_cell)

func _exit_tree():
	# v5.1：兜底回滚全场临时属性加成，覆盖战斗失败 / 放弃 / 中途退出路径。
	# 胜利路径已在 PartyState.sync_units_from_battlefield 回滚过，计数已清零，此处幂等。
	if UnitManager:
		for u in UnitManager.unit_list:
			if not is_instance_valid(u): continue
			if u.unit_stats == null: continue
			if u.unit_stats.team_id != 0: continue
			u.revert_battle_temp_stats()
	Globals.is_fading = false
	Globals.is_transitioning = false
	Globals.is_performing_action = false
	Globals.is_dialogue_active = false
	Globals.is_item_get_popup_active = false
	Globals.is_equip_menu_active = false

	# ★ v8.x 兜底：升级弹窗暂停过整棵树，若因切场景/退出被直接释放，
	#   必须把 paused 清掉——它是 SceneTree 级别状态，不随场景销毁而复位，
	#   留着会让下一场战斗整局卡死不动。
	_level_up_queue.clear()
	_level_up_popup = null
	Globals.level_up_popup_active = false
	if get_tree() != null and get_tree().paused:
		get_tree().paused = false

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if cursor:
		cursor.visible = false
	if _cursor_controller:
		_cursor_controller.cleanup()

	if InputManager.ui_manager == ui_manager:
		InputManager.ui_manager = null
	if InputManager.selected_unit != null:
		InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.current_highlight_cells = {}
	InputManager.pending_attack_cells = {}
	InputManager.current_move_attack_targets = {}

	if _turn_controller:
		_turn_controller.force_unlock()

	if TurnManager:
		TurnManager.set_battle_ready(false)

	if SoulFireManager and SoulFireManager.soul_fire_changed.is_connected(_on_soul_fire_changed):
		SoulFireManager.soul_fire_changed.disconnect(_on_soul_fire_changed)

	if ObjectiveManager:
		ObjectiveManager.setup_for_config({})

	if WaveManager:
		WaveManager.reset()
		_disconnect_wave_signals()

	disable_auto_battle()


# ============================================================
#  主循环
# ============================================================
func _process(_delta):
	_cursor_controller.update_cursor_and_mouse()
	_update_hint_label()
	_refresh_objective_status()
	_watchdog_check_input_lock()

	var should_pause = (
		victory_panel.visible or
		info_panel.visible or
		TurnManager.is_moving or
		TurnManager.is_ai_moving or
		TurnManager.current_turn_team == TurnManager.Team.ENEMY or
		Globals.is_fading or
		Globals.is_transitioning or
		Globals.is_performing_action or
		Globals.is_dialogue_active or
		Globals.is_item_get_popup_active or
		Globals.is_attack_menu_active or # ★ 新增：弹窗时暂停镜头
		InputManager.is_focus_lock() or # ★ v7.09：聚焦过渡期暂停相机，避免边缘滚动跳动
		camera_controller.is_smooth_moving()
	)
	camera_controller.set_paused(should_pause)


## v5.1 看门狗：我方回合、战斗已就绪、且无任何正当阻塞 UI 时，
## 若 is_transitioning / 光标锁定状态持续超过阈值，判定为偶发死锁并强制恢复。
## 覆盖 _turn_changed_locked 重入提前 return、await 链中途异常等导致的永久锁输入。
func _watchdog_check_input_lock() -> void:
	# 只在玩家回合 + 战斗已就绪时监督
	if not TurnManager.is_battle_ready():
		# v5.2 兜底：导出包里 _ready() 的 await 链（Boss 对话/UI 清理）
		# 可能因资源加载时序差异挂起，start_turn() 永远执行不到。
		# 原逻辑在此直接 return，使「未就绪」成为永久锁死状态且看门狗永不介入。
		# 这里按真实时间计时，超时后强制解锁并进入玩家回合。
		var now_ms : int = Time.get_ticks_msec()
		if _battle_ready_watchdog_ms == 0:
			_battle_ready_watchdog_ms = now_ms
			return
		if now_ms - _battle_ready_watchdog_ms < BATTLE_READY_WATCHDOG_TIMEOUT_MS:
			return
		push_warning("[Battlefield] 战斗就绪看门狗触发：导出环境 await 链超时，强制进入玩家回合")
		Globals.is_dialogue_active = false
		Globals.is_item_get_popup_active = false
		Globals.is_fading = false
		Globals.is_transitioning = false
		Globals.is_performing_action = false
		if _cursor_controller:
			_cursor_controller.set_locked(false)
		if _turn_controller:
			_turn_controller.force_unlock()
		TurnManager.start_turn(TurnManager.Team.PLAYER)
		_battle_ready_watchdog_ms = 0
		return

	_battle_ready_watchdog_ms = 0
	if TurnManager.is_game_over:
		_input_lock_watchdog_ms = 0
		return
	if TurnManager.current_turn_team != TurnManager.Team.PLAYER:
		_input_lock_watchdog_ms = 0
		return

	# 存在正当阻塞（对话/弹窗/过场动画/战斗表演）时不干预
	var legit_blocked : bool = (
		Globals.is_dialogue_active or
		Globals.is_item_get_popup_active or
		Globals.is_fading or
		Globals.is_attack_menu_active or
		Globals.is_confirm_ui_active or
		Globals.is_reward_summary_active or
		Globals.is_performing_action or
		Globals.map_effect_focus_cell != Vector2i(-1, -1) or  # ★ v7.44：地图效果格聚焦展示中
		TurnManager.is_moving or
		TurnManager.is_ai_moving or
		camera_controller.is_smooth_moving() or
		(turn_overlay and turn_overlay.visible) or
		victory_panel.visible
	)
	var input_locked : bool = Globals.is_transitioning or (_cursor_controller and _cursor_controller.is_locked)
	if legit_blocked or not input_locked:
		_input_lock_watchdog_ms = 0
		return

	var now : int = Time.get_ticks_msec()
	if _input_lock_watchdog_ms == 0:
		_input_lock_watchdog_ms = now
		return
	if now - _input_lock_watchdog_ms < INPUT_LOCK_WATCHDOG_TIMEOUT_MS:
		return

	push_warning("[Battlefield] 看门狗触发：玩家回合输入锁定超时，强制恢复操作")
	Globals.is_transitioning = false
	Globals.is_fading = false
	Globals.is_performing_action = false
	TurnManager.is_moving = false
	TurnManager.is_ai_moving = false
	if _turn_controller:
		_turn_controller.force_unlock()
	if _cursor_controller:
		_cursor_controller.set_locked(false)
	if turn_overlay:
		turn_overlay.visible = false
		turn_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	InputManager.interaction_phase = InputManager.Phase.IDLE
	_input_lock_watchdog_ms = 0


func _input(event: InputEvent):
	# ★ v8.x：升级弹窗显示中（整棵树已暂停）→ 战场不接受任何输入，
	#   点击只用于关闭弹窗（由 InfoPanelUI 自己处理）。
	#   关闭的那一帧也要继续吞（见 _level_up_closed_frame 注释），否则同一次点击会漏下去。
	if _level_up_popup != null or _level_up_closed_frame == Engine.get_process_frames():
		get_viewport().set_input_as_handled()
		return

	# ★ 战斗测试台全屏菜单弹出时：屏蔽一切战场输入（空格/回车/鼠标等），
	#   仅放行测试台自己的 Esc（由 BattleTestConsole 的 _input 处理开关）。
	if Globals.is_battle_test_console_active:
		if event is InputEventKey and event.keycode == KEY_ESCAPE:
			return
		get_viewport().set_input_as_handled()
		return

	# ★ v6.68b：空格是自动战斗专用开关，先于面板/过场判断处理，
	#   避免被攻击菜单、对话、await 链或过场标志吞掉。结算/确认页优先。
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_SPACE:
		# ★ v7.44：地图效果格展示期间禁止一切玩家操作（空格是过场例外，这里补上）
		if Globals.map_effect_focus_cell != Vector2i(-1, -1):
			get_viewport().set_input_as_handled()
			return
		var focus = get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		if Globals.is_confirm_ui_active or Globals.is_reward_summary_active:
			return
		if victory_panel and victory_panel.visible:
			return
		_toggle_auto_battle()
		get_viewport().set_input_as_handled()
		return

	# ★ 若攻击菜单激活，拦截除了鼠标点击外的所有快捷键、滚轮和中键
	if Globals.is_attack_menu_active:
		if event is InputEventKey and event.pressed and not event.echo:
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_MIDDLE or event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				get_viewport().set_input_as_handled()
				return

	if TurnManager and not TurnManager.is_battle_ready():
		return
	if Globals.is_transitioning or Globals.is_fading or Globals.is_dialogue_active:
		return

	# ★ 新增：回车键结束回合（且必须是玩家回合、非自动战斗时有效）
	if event is InputEventKey and event.pressed and not event.echo:
		if (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER) and not Globals.is_auto_battle:
			if TurnManager.current_turn_team == TurnManager.Team.PLAYER:
				_end_player_turn()
				get_viewport().set_input_as_handled()
				return

	if Globals.is_item_get_popup_active:
		return

	# ---- 面板打开时：右键逐级回撤 / 左键点战场空白关闭全部 ----
	if team_view_panel.visible or setting_panel.visible or setting_menu_panel.visible:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_RIGHT:
				_on_request_setting_right_click()
				get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_LEFT:
				var hovered = get_viewport().gui_get_hovered_control()
				# 点在面板外的战场空白（MenuBlocker/Cursor/无控件）→ 关闭全部设置面板。
				# 点在面板内按钮/滑块上 → hovered 是那些控件，不触发关闭。
				if hovered == null or hovered.name in ["MenuBlocker", "Cursor"]:
					_on_request_hide_setting()
					# ★ 修复：必须同步重置 InputManager 状态机，否则 interaction_phase 卡在
					#   Phase.SETTING，后续 handle_click 第49行直接 return，再也打不开设置面板。
					InputManager.interaction_phase = InputManager.Phase.IDLE
					InputManager.current_empty_cell = Vector2i(-1, -1)
					SoundManager.play_cancel_sound()
					get_viewport().set_input_as_handled()
		return

	# ★ 自动战斗期间：只拦「直接操纵战场」的鼠标事件
	if Globals.is_auto_battle and event is InputEventMouseButton:
		get_viewport().set_input_as_handled()
		return

	if _drag_move_controller and _drag_move_controller.handle_input(event):
		return

	# ---- 中键双击结束回合（自动战斗时已被上面的鼠标拦截挡住）----
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_MIDDLE:
		if TurnManager.current_turn_team == TurnManager.Team.PLAYER \
				and not Globals.is_fading and not Globals.is_transitioning \
				and not Globals.is_dialogue_active:
			var now = Time.get_ticks_msec()
			if now - _last_middle_click_time < DOUBLE_CLICK_MS:
				_last_middle_click_time = 0
				_end_player_turn()
			else:
				_last_middle_click_time = now
				SignalBus.request_hint_override.emit("双击中键结束回合", 0.5)
			return

	# ---- TAB 切换 HP 显示 ----
	if event is InputEventKey and event.keycode == KEY_TAB:
		if event.pressed and not event.echo:
			_show_all_hp_bars = not _show_all_hp_bars
			for u in UnitManager.unit_list:
				if is_instance_valid(u):
					u.set_hp_bar_visible(_show_all_hp_bars)
					u.set_burst_icon_visible(_show_all_hp_bars)  # 闪电+倒数与血条同开关
			get_viewport().set_input_as_handled()
		return

	if Globals.is_transitioning or Globals.is_fading:
		return

	# ---- 滚轮切换单位 ----
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP \
				or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if TurnManager.is_game_over:
				return
			if TurnManager.current_turn_team == TurnManager.Team.PLAYER \
					and not TurnManager.is_moving and not TurnManager.is_ai_moving \
					and not Globals.is_performing_action:
				var direction = -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
				InputManager.handle_wheel(direction)
			return

	# ★ 如果鼠标悬停在 UI 上，拦截左键/右键
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			var hovered = get_viewport().gui_get_hovered_control()
			if hovered != null:
				if hovered.name not in ["MenuBlocker", "Cursor"]:
					return

	if TurnManager.current_turn_team != TurnManager.Team.PLAYER:
		return
	if TurnManager.all_acted:
		return
	if TurnManager.is_moving:
		return

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			InputManager.handle_input(event, map_grid_size, MapConst.CELL_SIZE)
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			var mouse_pos = get_global_mouse_position()
			var clicked_cell = world_to_grid(mouse_pos)
			InputManager.handle_click(clicked_cell)
	else:
		InputManager.handle_input(event, map_grid_size, MapConst.CELL_SIZE)

# ============================================================
#  移动信号
# ============================================================
func _on_instant_move(unit: Unit, cell: Vector2i):
	if is_instance_valid(unit):
		unit.position = grid_to_world(cell)
		unit.grid_cell = cell
		unit.update_position(cell)


## ★ v8.x：外部位置变化（撤销移动/击退）后按「被移动的单位」决定刷新粒度：
##   光环提供者 → 全量重绘；我方普通单位 → 只刷它自己的头顶箭头；敌方 → 不刷。
func _on_refresh_aura_ranges(unit = null):
	if _turn_controller: _turn_controller.refresh_aura_after_move(unit)


func _on_request_move_along_path(unit: Unit, path: Array):
	camera_controller.follow_unit(unit)
	# ★ v8.x：只有光环提供者移动才收起范围格（其余单位移动不影响任何范围格，收起再展开是无意义闪烁）
	if highlight_manager and _turn_controller and _turn_controller.unit_provides_aura(unit):
		highlight_manager.collapse_aura_ranges()
	movement_animator.play_movement(unit, path, grid_to_world)


func _on_ai_move_along_path(unit: Unit, path: Array):
	camera_controller.follow_unit(unit)
	# ★ v8.x：只有光环提供者移动才收起范围格
	if highlight_manager and _turn_controller and _turn_controller.unit_provides_aura(unit):
		highlight_manager.collapse_aura_ranges()
	movement_animator.play_ai_movement(unit, path, grid_to_world)


func _on_player_movement_finished(unit: Unit):
	_function_handler.clear_function_trigger(unit)
	# ★ v8.x：按移动者决定刷新粒度（提供者全量 / 我方普通单位只刷自己 / 敌方不刷）
	if _turn_controller: _turn_controller.refresh_aura_after_move(unit)
	TurnManager.on_movement_finished(unit)
	CombatManager.drop_ash_tile(unit)     # ★ v6.2 灰烬：离开的格子留下地块
	CombatManager.drop_ash_land_tile(unit) # ★ v7.22 龙领主【灰烬之地】：占据过的格子留下延迟地块
	CombatManager.trigger_ash_tile(unit)  # ★ v6.2 灰烬：踩中敌方地块受伤
	if PositionManager.zoc_stop_on_enter() and PositionManager.is_zoc_cell(unit, unit.grid_cell):
		SignalBus.request_hint_override.emit(PositionManager.zoc_hint(), 1.0)  # ★ v6.68 ZOC
	camera_controller.follow_mouse()
	SignalBus.request_clear_highlight.emit()
	ItemBattlefieldManager.try_pickup(unit)
	

func _on_ai_movement_finished(unit: Unit):
	_function_handler.clear_function_trigger(unit)
	# ★ v8.x：按移动者决定刷新粒度（敌方移动不刷新我方范围格）
	if _turn_controller: _turn_controller.refresh_aura_after_move(unit)
	TurnManager.on_ai_movement_finished(unit)
	CombatManager.drop_ash_tile(unit)
	CombatManager.drop_ash_land_tile(unit)  # ★ v7.22 龙领主【灰烬之地】
	CombatManager.trigger_ash_tile(unit)
	if PositionManager.zoc_stop_on_enter() and PositionManager.is_zoc_cell(unit, unit.grid_cell):
		SignalBus.request_hint_override.emit(PositionManager.zoc_hint(), 1.0)  # ★ v6.68 ZOC
	camera_controller.follow_mouse()
	SignalBus.request_clear_highlight.emit()


func _on_menu_blocker_clicked(event: InputEvent):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		InputManager.selected_unit = null
		InputManager.interaction_phase = InputManager.Phase.IDLE


# ============================================================
#  坐标换算
# ============================================================
func grid_to_world(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * MapConst.CELL_SIZE + MapConst.CELL_SIZE / 2.0,
				   cell.y * MapConst.CELL_SIZE + MapConst.CELL_SIZE / 2.0)


func world_to_grid(world_pos: Vector2) -> Vector2i:
	return Vector2i(floor(world_pos.x / MapConst.CELL_SIZE), floor(world_pos.y / MapConst.CELL_SIZE))


# ============================================================
#  其他信号
# ============================================================
func _on_request_screen_shake(duration: float, intensity: float, direction: Vector2 = Vector2.ZERO):
	var shake_node = $Camera2D.get_node_or_null("ScreenShake") as ScreenShake
	if shake_node:
		shake_node.shake(duration, intensity, direction)


## ★ v6.58：单位升级仪式感——get_item 音效 + 0.25s 真实时间停顿 + 单位上方白色 LV 跳字
## ★ v8.x：再加一层「等级提升」模态框——暂停战场、逐条列出本级增量，左键/右键关闭。
##   多单位同回合升级（顺劈/多杀）时走队列，逐条弹，队列清空才恢复游戏。
func _on_request_level_up_popup(unit_name: String, new_level: int, deltas: Dictionary = {}) -> void:
	if _damage_popup_layer == null:
		return
	# ★ v6.58：标记升级表演进行中，胜利界面会等计数归零再弹出
	Globals.level_up_performing_count += 1
	_play_level_up_ritual(unit_name, new_level)   # 不 await：演出自己跑完自己减计数

	# 入队并立刻尝试弹出（已有弹窗在显示时什么都不做，关闭回调会继续排空队列）
	_level_up_queue.append({
		"unit_name": unit_name,
		"new_level": new_level,
		"deltas": deltas if deltas != null else {},
	})
	_drain_level_up_queue()


## 升级演出：音效 + 0.25s 停顿 + LV 跳字，结束后把 performing_count 减回去。
## 全程用 process_always / ignore_time_scale 的计时器——即使升级弹窗把树暂停了，
## 这段演出也要能自己走完，否则 performing_count 永远不归零，胜利界面会被卡死。
func _play_level_up_ritual(unit_name: String, new_level: int) -> void:
	var target : Unit = null
	for u in UnitManager.unit_list:
		if is_instance_valid(u) and u.unit_stats != null \
				and u.unit_stats.team_id == 0 and u.unit_stats.unit_name == unit_name:
			target = u
			break
	var world_pos : Vector2 = target.global_position if target != null else Vector2.ZERO

	# 升级音效播完再把背景曲接回来；弹窗会暂停整棵树，音乐节点已设为 ALWAYS。
	MusicManager.pause_and_save()
	SoundManager.play_get_item_sound()
	var stinger_len : float = 0.8
	if SoundManager.config != null and SoundManager.config.get_item != null:
		stinger_len = maxf(0.25, SoundManager.config.get_item.get_length())
	await get_tree().create_timer(stinger_len, true, false, true).timeout
	MusicManager.resume_saved()
	# 0.25 秒真实时间停顿，不受倍速影响
	await get_tree().create_timer(0.25, true, false, true).timeout
	if not is_inside_tree():
		Globals.level_up_performing_count = maxi(0, Globals.level_up_performing_count - 1)
		return

	# 白色 LV 跳字（与伤害跳字同字号 12，custom_text 走白色分支）
	if _damage_popup_layer != null:
		var popup = preload(Config.PATHS.DAMAGE_POPUP_SCRIPT).new()
		_damage_popup_layer.add_child(popup)
		popup.setup(world_pos, 0, false, false, false, -8.0, "LV%d" % new_level)

	# 等跳字动画完成（上浮0.3+停留0.15≈0.45s）再结束表演，之后胜利界面才可出现
	await get_tree().create_timer(0.45, true, false, true).timeout
	Globals.level_up_performing_count = maxi(0, Globals.level_up_performing_count - 1)


## 队列排空：没有弹窗在显示就取一条弹出来；队列空了就解除暂停。
## 暂停只在这里开关——弹窗自己不动 get_tree().paused，
## 避免连续两条弹窗之间出现「假恢复」的一帧让战场偷偷往前跑。
func _drain_level_up_queue() -> void:
	var tree := get_tree()
	if tree == null:
		return
	if _level_up_popup != null and is_instance_valid(_level_up_popup):
		return
	_level_up_popup = null

	if _level_up_queue.is_empty():
		Globals.level_up_popup_active = false
		if tree.paused:
			tree.paused = false
		# ★ v8.x：弹窗队列真的清空了 → 通知回合管理器补做被挂起的「自动结束回合」
		#   （击杀升级正好撞上我方最后一个单位行动结束时，auto_end_turn 会被挂起等这里）。
		if TurnManager != null:
			TurnManager.flush_pending_auto_end_turn()
		return

	var item : Dictionary = _level_up_queue.pop_front()
	var popup : InfoPanelUI = _instantiate_info_panel()
	if popup == null:
		# 场景缺失/加载失败时绝不能把游戏永久暂停住——清空队列并恢复
		push_error("[Battlefield] 通用信息面板不可用，跳过升级弹窗")
		_level_up_queue.clear()
		Globals.level_up_popup_active = false
		if tree.paused:
			tree.paused = false
		if TurnManager != null:
			TurnManager.flush_pending_auto_end_turn()
		return

	popup.name = "LevelUpPopup"
	popup.setup("level_up", item.get("deltas", {}), {
		# 副标题由布局里的 subtitle_format 决定，这里只给格式参数
		"subtitle_args": [
			str(item.get("unit_name", "")),
			maxi(1, int(item.get("new_level", 1)) - 1),
			int(item.get("new_level", 1)),
		],
	})
	popup.closed.connect(_on_level_up_popup_closed)
	tree.root.add_child(popup)
	# 明确置顶：层级 128 已是模态层，再放到 root 末尾确保压住同层的回合/结算 UI。
	tree.root.move_child(popup, tree.root.get_child_count() - 1)
	_level_up_popup = popup
	# ★ v8.x：标记「升级弹窗正在显示」——TurnManager 据此把自动结束回合挂起，
	#   等队列排空（_drain_level_up_queue 空分支）后再切回合。
	Globals.level_up_popup_active = true
	# 战场自绘光标在暂停期间不会跟随鼠标，留着会和系统光标「双影」，直接藏掉
	if cursor != null:
		cursor.visible = false
	tree.paused = true


## 从 Config.PATHS 实例化通用信息面板；任何一步失败都返回 null，由调用方兜底。
func _instantiate_info_panel() -> InfoPanelUI:
	var path : String = str(Config.PATHS.get("INFO_PANEL_UI", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var scene : PackedScene = load(path) as PackedScene
	if scene == null:
		return null
	return scene.instantiate() as InfoPanelUI


func _on_level_up_popup_closed() -> void:
	_level_up_popup = null
	_level_up_closed_frame = Engine.get_process_frames()
	_drain_level_up_queue()
	# 队列真的空了才把自绘光标还回来（还有下一条时保持隐藏）
	if _level_up_popup == null and cursor != null:
		cursor.visible = true


## 攻击命中特效：在敌方受击格播放一次，播完自动释放（不 loop）。
## tint_color = 攻击者流派色（alpha<=0 时保留特效原黄色）。
func _on_request_attack_effect(effect_id: String, world_pos: Vector2,
		tint_color: Color = Color(0, 0, 0, 0)) -> void:
	if _attack_effect_layer == null:
		return
	_attack_effect_layer.play(effect_id, world_pos, tint_color)


func _on_request_damage_popup(world_pos: Vector2, damage: int, is_crit: bool, is_miss: bool, is_heal: bool):
	if _damage_popup_layer == null:
		return
	var key := "%d_%d" % [int(world_pos.x / 4.0), int(world_pos.y / 4.0)]
	if not _damage_popup_queue.has(key):
		_damage_popup_queue[key] = []
	_damage_popup_queue[key].append({
		"world_pos": world_pos,
		"damage": damage,
		"is_crit": is_crit,
		"is_miss": is_miss,
		"is_heal": is_heal,
	})
	if _damage_popup_busy.get(key, false):
		return
	_damage_popup_busy[key] = true
	_process_popup_queue(key)


## ★ v7.56：异常引爆/融化/降解跳字——白色带机制名，和暴击红字彻底区分。
func _on_request_reaction_popup(world_pos: Vector2, damage: int, label: String):
	if _damage_popup_layer == null:
		return
	var key := "%d_%d" % [int(world_pos.x / 4.0), int(world_pos.y / 4.0)]
	if not _damage_popup_queue.has(key):
		_damage_popup_queue[key] = []
	_damage_popup_queue[key].append({
		"world_pos": world_pos,
		"damage": damage,
		"is_crit": false,
		"is_miss": false,
		"is_heal": false,
		"custom_text": "%s %d" % [label, damage],
	})
	if _damage_popup_busy.get(key, false):
		return
	_damage_popup_busy[key] = true
	_process_popup_queue(key)


func _process_popup_queue(key: String) -> void:
	var queue : Array = _damage_popup_queue.get(key, [])
	var index : int = 0
	while queue.size() > 0:
		if not is_inside_tree():
			break
		var data : Dictionary = queue.pop_front()
		var popup = preload(Config.PATHS.DAMAGE_POPUP_SCRIPT).new()
		_damage_popup_layer.add_child(popup)
		var stack : int = index % (POPUP_MAX_STACK + 1)
		var offset : float = -float(stack) * POPUP_STACK_HEIGHT
		popup.setup(
			data.world_pos, data.damage,
			data.is_crit, data.is_miss, data.is_heal,
			offset, str(data.get("custom_text", ""))
		)
		index += 1
		await get_tree().create_timer(POPUP_QUEUE_INTERVAL, true, false, true).timeout
	_damage_popup_busy[key] = false
	_damage_popup_queue.erase(key)


# ============================================================
#  InfoPanel —— 悬停即显示信息 + 移动范围/攻击范围高亮
# ============================================================
func _is_panel_stable(panel: Control) -> bool:
	return panel != null and panel.visible and panel.mouse_filter == Control.MOUSE_FILTER_STOP


func _is_panel_fading_out(panel: Control) -> bool:
	return panel != null and panel.visible and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE


func suppress_range_for_unit(unit: Unit) -> void:
	if is_instance_valid(unit):
		_suppressed_range_unit = unit

func clear_suppressed_range() -> void:
	_suppressed_range_unit = null

func get_suppressed_range_unit() -> Unit:
	if not is_instance_valid(_suppressed_range_unit):
		_suppressed_range_unit = null
	return _suppressed_range_unit


## ★ v6.31：主动技能在信息面板上的 CD 状态标签。
##   冷却中显示剩余回合数（醒目），就绪显示 ★，零冷却未就绪（同回合刚放）标注待机。
## ★ v6.34（B1）：build 觉醒仪式反馈——震屏 + 流派色飘字 + 单位高亮。
##   防具 roll 多在战后结算触发，此时战场可能无对应单位；hint 始终生效，高亮仅在单位存在时执行。
func _on_build_awakened(unit_data, school: String, new_level: int, color: Color) -> void:
	var tag := "觉醒"
	if new_level >= BuildManager.ACTIVATION_MIN_PIECES:
		tag = "激活"
	if new_level >= 3:
		tag += " · 三件套"
	SignalBus.request_hint_override.emit("★ %s · %s %s！" % [_display_name_of(unit_data), school, tag], 1.6)
	SignalBus.request_screen_shake.emit(0.25, 5.0, Vector2.ZERO)
	# 战场存在该单位则高亮其所在格
	var uname := str(unit_data.unit_name) if unit_data != null else ""
	var live_unit: Unit = null
	for u in UnitManager.unit_list:
		if is_instance_valid(u) and str(u.unit_stats.unit_name) == uname:
			live_unit = u
			break
	if live_unit != null and highlight_manager != null:
		# show_move_highlight 会自行管理高亮生命周期；传单格字典做短促高亮，随后交给正常流程清理
		highlight_manager.show_move_highlight({live_unit.grid_cell: true}, Color(color.r, color.g, color.b, 0.55), -1, true)


func _display_name_of(unit_data) -> String:
	if unit_data == null:
		return "单位"
	var dn := str(unit_data.display_name)
	return dn if dn != "" else str(unit_data.unit_name)


## ★ v6.59：阵型系统已移除——阵型连线层及相关函数一并删除

## ★ v6.96：技能是否可用——供信息面板着色，与旧 _active_cd_tag 的判定同口径。
## 技能行/头顶的"可用"着色判定——只看【冷却 + 魂火】，不看单位待机(is_ready)。
## ★ v7.14：单位待机(has_acted/is_ready=false)不应让魂火技能和爆发的文字颜色变灰；
##   颜色只反映魂火是否够放、是否在冷却。
func _skill_is_ready(inst: TalentInstance) -> bool:
	if inst == null:
		return false
	if inst.cooldown_remaining > 0:
		return false
	# ★ v7.13：魂火不足也算不可用（之前只看冷却，导致消耗3/库内2仍显示橙色）
	var tdata = TalentManager.get_talent_data(inst.talent_id)
	if tdata and tdata.is_active_skill:
		var cost : int = CombatManager._get_active_skill_cost(tdata)
		if not SoulFireManager.can_spend(cost):
			return false
	return true


func _on_request_show_info(unit: Unit):
	# ★ 核心修复：如果光标被锁定，或者在开场过渡中，绝对不处理任何悬停请求，防止 Boss 头像闪烁
	if _cursor_controller and _cursor_controller.is_locked:
		return
	
	# 失效引用兜底
	if not is_instance_valid(_cached_info_unit):
		_cached_info_unit = null

	# ★ 节点缺失保护
	if info_text_label == null or info_panel == null:
		return

	var is_dragging := _drag_move_controller != null and _drag_move_controller.is_dragging()

	# 缓存判断（★ v6.82：地形面板也要稳定，避免同一单位反复悬停时地形面板没跟上）
	if unit != null:
		if unit == _cached_info_unit and _is_panel_stable(info_panel) \
				and _is_panel_stable(_terrain_info_panel):
			return
	else:
		var mouse_pos = get_global_mouse_position()
		var t_cell = world_to_grid(mouse_pos)
		# ★ 掉落物在鼠标静止时生成/消失，格子不变也需刷新，故把 has_orb 纳入缓存键
		var now_has_orb : bool = ItemBattlefieldManager.has_orb(t_cell)
		if t_cell == _cached_info_cell and _cached_info_unit == null \
				and _cached_info_has_orb == now_has_orb \
				and _is_panel_stable(_terrain_info_panel):
			return

	# 类型切换（单位 ⇄ 地形）→ 强制重扫
	var prev_is_unit : bool = (_cached_info_unit != null)
	var curr_is_unit : bool = (unit != null)
	var force_replay : bool = (prev_is_unit != curr_is_unit)

	# 更新缓存
	if unit != null:
		_cached_info_unit = unit
		_cached_info_cell = Vector2i(-999, -999)
	else:
		_cached_info_cell = world_to_grid(get_global_mouse_position())
		_cached_info_unit = null
		_cached_info_has_orb = ItemBattlefieldManager.has_orb(_cached_info_cell)

	var avatar_rect := get_node_or_null("Info/AvatarRect") as TextureRect
	var avatar_bg := get_node_or_null("Info/AvatarBg") as Panel

	# ---- 地形 ----
	if unit == null:
		# ★ 单位面板 + 头像一起扫出
		_hide_unit_info_panel()
		_hide_avatar(avatar_rect, avatar_bg)

		# ★ 地形信息走独立面板（同款 stylebox + 同款 PanelRevealer）
		if _terrain_info_label == null:
			return

		# ★ 掉落物优先于地形：复用同一面板/标签/动画，描述来自 JSON 不硬编码
		var orb_info : Dictionary = ItemBattlefieldManager.get_orb_info(_cached_info_cell)
		if not orb_info.is_empty():
			var orb_name : String = str(orb_info.get("name", "掉落物"))
			var orb_desc : String = str(orb_info.get("description", ""))
			# {v} 占位符用 heal_percent*100 替换，数值仍由 JSON 的 heal_percent 决定
			if orb_desc.contains("{v}"):
				orb_desc = orb_desc.format({"v": int(float(orb_info.get("heal_percent", 0.25)) * 100)})
			_terrain_info_label.text = orb_name + "\n" + orb_desc
			_adjust_terrain_info_panel(force_replay)
			if not is_dragging:
				highlight_manager.clear_highlight()
			return

		var t_type = TerrainManager.get_terrain(_cached_info_cell)
		var t_name = TerrainManager.get_terrain_name(t_type)
		var td : Dictionary = TerrainManager.TERRAIN_DATA.get(t_type, {})
		var hover_phys : float = float(td.get("physical_reduction", 0.0))
		var hover_mag  : float = float(td.get("magic_reduction", 0.0))
		_terrain_info_label.text = "地形: " + t_name \
			+ "\n物减 +%d%%" % int(hover_phys * 100) \
			+ "  魔减 +%d%%" % int(hover_mag * 100)
		_adjust_terrain_info_panel(force_replay)

		if not is_dragging:
			highlight_manager.clear_highlight()
		return

	if not is_instance_valid(unit) or unit.unit_stats == null:
		return

	# ---- 单位 ----
	# ★ v6.82：单位所在地形走独立地形面板，与单位面板同时显示；
	#   位置放到单位面板的对侧（由 _adjust_info_panel 的 align_left_side 决定）。
	if _terrain_info_label != null:
		var unit_cell : Vector2i = unit.grid_cell
		var t_type = TerrainManager.get_terrain(unit_cell)
		var t_name = TerrainManager.get_terrain_name(t_type)
		var td : Dictionary = TerrainManager.TERRAIN_DATA.get(t_type, {})
		var t_phys : float = float(td.get("physical_reduction", 0.0))
		var t_mag : float = float(td.get("magic_reduction", 0.0))
		_terrain_info_label.text = "地形: " + t_name \
			+ "\n物减 +%d%%" % int(t_phys * 100) \
			+ "  魔减 +%d%%" % int(t_mag * 100)
		_adjust_terrain_info_panel(force_replay, _terrain_opposite_of(unit))

	# ★ 头像：我方走存档逻辑，敌方只有 Boss 才显示
	var show_avatar : bool = false
	var avatar_id : String = ""
	if unit.unit_stats.team_id == 0:
		avatar_id = GameState.get_unit_avatar(unit.unit_stats.unit_name)
	else:
		if unit.unit_stats.is_boss:
			avatar_id = unit.unit_stats.avatar_override
			if avatar_id == "":
				avatar_id = unit.unit_stats.avatar

	if avatar_id != "" and avatar_rect != null:
		var tex = IconManager.get_icon_or_null(avatar_id)
		if tex:
			if avatar_rect.texture != tex:
				avatar_rect.texture = tex
			avatar_rect.custom_minimum_size = Vector2(48, 48)
			avatar_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			show_avatar = true

	if show_avatar:
		_show_avatar(avatar_rect, avatar_bg, force_replay)
	else:
		_hide_avatar(avatar_rect, avatar_bg)

	var lines : Array = []
	var display_name = UnitDataManager.get_display_name(unit.unit_stats.unit_name)
	var unit_key = unit.unit_stats.unit_name
	var type_name = UnitDataManager.get_unit_type_display_name(unit_key)
	var faction = unit.unit_stats.faction
	
	if unit.unit_stats.display_name != "" and unit.unit_stats.display_name != unit_key:
		display_name = unit.unit_stats.display_name
		
	if display_name == unit_key:
		display_name = "未知单位"
		
	if faction == "":
		faction = "无阵营"
		
	var header_str : String = ""
	
	if unit.unit_stats.team_id == 1 and not unit.unit_stats.is_boss:
		header_str = type_name if type_name != unit_key else display_name
	else:
		header_str = display_name
		if faction != "无阵营":
			header_str += " | " + faction
		if type_name != display_name and type_name != unit_key:
			header_str += " | " + type_name
		
	lines.append(header_str)
	lines.append("HP: " + str(unit.hit_points) + "/" + str(unit.unit_stats.max_hp))

	# ★ v6.78：敌我双方都显示 LV。我方显示等级上限与经验进度；敌方只显示当前等级结论值（不带最大等级）。
	#   敌方等级由 UnitSpawner.apply_enemy_level_growth 写入 stats.level（天数+强度+节点档）。
	var us = unit.unit_stats
	if us.team_id == 0:
		if us.level >= BuildManager.LEVEL_CAP:
			lines.append("Lv %d / %d  MAX" % [us.level, BuildManager.LEVEL_CAP])
		else:
			lines.append("Lv %d / %d  经验 %d/%d" % [
				us.level, BuildManager.LEVEL_CAP, us.experience,
				BuildManager.exp_to_next_level(us.level)])
	else:
		lines.append("Lv %d" % us.level)

	var status_str : String = ""
	if unit.hit_points <= 0: status_str = "【已阵亡】"
	elif unit.has_acted or not unit.can_act_this_turn: status_str = "【单位待机】"
	elif unit.has_attacked: status_str = "【已攻击】"
	else: status_str = "【可行动】"
	lines.append("状态: " + status_str)

	# ★ v7.98：异常状态及剩余回合——头顶文字标记已关闭，改在信息面板集中显示。
	#   口径与 UnitStatusIcons 头顶图标一致（灼烧/冻寒/中毒/眩晕/减速/禁疗/易伤）。
	var active_statuses : Array = UnitStatusIcons.collect_active_statuses(unit)
	if not active_statuses.is_empty():
		var status_parts : Array = []
		for st in active_statuses:
			if st is Dictionary:
				status_parts.append("%s%d" % [str(st.get("name", "")), int(st.get("turns", 0))])
		if not status_parts.is_empty():
			lines.append("异常: " + " ".join(status_parts))

	# ★ v8.x（第20条）：已激活流派（同流派词条 ≥2 条）——只列已激活，带件数，按流派色着色。
	#   每条词条的独立倍率在装备配置悬停面板里逐条展示（流派本身不再有固定倍率）。
	var act_schools : Array = BuildManager.get_activated_schools(unit)
	if not act_schools.is_empty():
		var school_parts : Array = []
		for sc in act_schools:
			var scol : Color = sc.get("color", Color.WHITE)
			school_parts.append("[color=#%s]%s %d件[/color]" % [
				scol.to_html(false), str(sc.get("school", "")), int(sc.get("count", 0))])
		lines.append("流派: " + " ".join(school_parts))

	# ★ v6.89：魂火是我方机制——敌方不吃魂火，相关加成/标签一律按未激活处理。
	var is_player_team : bool = (us.team_id == 0)
	# ★ v6.81：魂火特性变量（提前到状态下方，供物减/魂火/属性共用）。
	# ★ v7.09：burning 与 bursting 已统一为同一状态，只保留 bursting。
	var bursting : bool = is_player_team and SoulFireManager.is_bursting(us.unit_name, us.advanced_class)
	# ★ v7.07：burn_trait 已合并进 burst_trait，流派标签 burst_label 已删。
	var burst_t : Dictionary = SoulFireIdentity.get_burst_trait(us.unit_name, us.advanced_class)

	# ★ v6.91：物减、魔减统一取 CombatManager 的唯一减伤计算——
	#   不再自己拼装防具/词条/buff/地形，避免与伤害链口径漂移。
	#   爆发护盾减伤已写入 buff_damage_reduction、燃烧减伤已进 soulfire 项，均已含在 total 内，不再单列。
	var phys_red : float = CombatManager.calculate_reduction(unit, false)["total"]
	var mag_red : float = CombatManager.calculate_reduction(unit, true)["total"]
	lines.append("物减 %d%% | 魔减 %d%%" % [int(phys_red*100), int(mag_red*100)])
	lines.append(_INFO_DIVIDER)   # ★ v6.86：分区留白（减伤 ⇄ 魂火）

	# ★ v7.07：单一爆发状态、无流派标签——面板只显示一行"爆发：效果"。
	#   burn_trait 已并入 burst_trait，效果只读一份；生效=橙色，未生效=灰色。
	if is_player_team:
		var effect_desc : String = _condense_trait(burst_t)
		var state_color : String = _INFO_COLOR_READY if bursting else _INFO_COLOR_COOLDOWN
		var burst_line : String = "爆发：" + (effect_desc if effect_desc != "" else "无特效")
		lines.append("[color=%s]%s[/color]" % [state_color, burst_line])

	# ★ v6.97：技能行魂火消耗写"魂火N"；整行统一颜色（含"技能:"前缀），
	#   任一技能可用即整行橙色、全部冷却才灰色，避免前缀白/内容橙的割裂感。
	var active_skill_parts : Array = []
	var passive_parts : Array = []
	var any_skill_ready : bool = false
	if unit.talent_slots != null:
		for inst in unit.talent_slots:
			if inst and inst.is_active:
				var tdata = TalentManager.get_talent_data(inst.talent_id)
				if tdata:
					if tdata.is_active_skill:
						var cost : int = CombatManager._get_active_skill_cost(tdata)
						active_skill_parts.append("%s 魂火%d" % [tdata.display_name, cost])
						if _skill_is_ready(inst): any_skill_ready = true
					else:
						passive_parts.append(tdata.display_name)
	if unit.advanced_talent_inst and unit.advanced_talent_inst.is_active:
		var adv_tdata = TalentManager.get_talent_data(unit.advanced_talent_inst.talent_id)
		if adv_tdata:
			if adv_tdata.is_active_skill:
				var adv_cost : int = CombatManager._get_active_skill_cost(adv_tdata)
				active_skill_parts.append("★%s 魂火%d" % [adv_tdata.display_name, adv_cost])
				if _skill_is_ready(unit.advanced_talent_inst): any_skill_ready = true
			else:
				passive_parts.append("★" + adv_tdata.display_name)
	# ★ v6.89：魂火技能只属我方——敌方不显示"技能:"行；词条（被动）仍保留。
	if is_player_team and active_skill_parts.size() > 0:
		var skill_color : String = _INFO_COLOR_READY if any_skill_ready else _INFO_COLOR_COOLDOWN
		lines.append("[color=%s]技能: %s[/color]" % [skill_color, ", ".join(active_skill_parts)])
	# ★ v8.x：初始魂火技能的「常驻被动」单独一行写明效果（slot0 固定装配即生效，不看魂火就绪）。
	#   敌方单位（同单位数据）同样显示，方便判断为什么打不动/该怎么打。
	var init_passive_desc : String = TalentManager.get_initial_passive_desc(unit)
	if init_passive_desc != "":
		lines.append("常驻被动: " + init_passive_desc)
	if passive_parts.size() > 0:
		lines.append("词条: " + ", ".join(passive_parts))
	# ★ v7.64：攻击相关被动词条（大魔导灭杀/咒术师咒穿/灰烬剑圣吸血）在技能行下方写出效果说明。
	#   只列这三个"影响怎么打"的攻击型词条；其余常驻词条沿用上面名字行，避免面板冗长。
	var attack_passive_desc : Array = []
	for pid in ["pass_annihilate", "pass_silence", "pass_lifesteal"]:
		if TalentManager.has_passive(unit, pid):
			var pd = TalentManager.get_talent_data(pid)
			if pd:
				attack_passive_desc.append("%s %s" % [str(pd.display_name), str(pd.description)])
	if attack_passive_desc.size() > 0:
		lines.append("攻击词条: " + "; ".join(attack_passive_desc))

	# ★ v8.x：直接给出「攻击」结果值，不让玩家自己算。
	#   物理单位攻击 = 力量，魔法/治疗单位攻击 = 智力（敏捷只决定追击次数，不进攻击）。
	#   但攻击还要叠防具 attack_flat / 遗物 / buff / 光环，所以仍然显示计算后的总值，
	#   而不是简单照抄力量那一行。
	if us.weapon_name != "":
		lines.append("攻击 %d" % int(CombatManager.get_current_attack_base(unit)))

	# ★ v6.83：攻击范围——放在力量上方；与拖拽判定同口径（min ~ max + 装备/技能射程加成）
	var min_r : int = int(us.min_attack_range)
	var burst_range : int = CombatManager.get_burst_range_bonus(unit)
	var max_r : int = int(us.attack_range) + unit.bonus_attack_range \
		+ CombatManager.get_active_skill_range_bonus(unit) + burst_range
	var range_line : String = "攻击范围: %d-%d" % [min_r, max_r]
	if bursting and burst_range > 0:
		range_line += " [color=%s]+%d[/color]" % [_INFO_COLOR_READY, burst_range]
	lines.append(range_line)

	# ★ v8.x：属性行只给「基础(含升级/转职) + 防具/遗物」的**一段总和**。
	#   旧写法 6+1+2 三段（基础 / 防具 / 爆发）太碎，且爆发加成上面「爆发:」行已逐项列出，
	#   这里不再重复标注，避免同一份加成在面板里出现两次。
	var total_stats := unit.get_total_stats()
	lines.append("力量 " + str(int(total_stats["strength"])))
	lines.append("敏捷 " + str(int(total_stats["dexterity"])))
	lines.append("智力 " + str(int(total_stats["intelligence"])))
	lines.append("信仰 " + str(int(total_stats["faith"])))
	# 移动：数值里已含爆发加成，这里单独用橙色标注
	var move_line : String = "移动 " + str(unit.get_total_move_range())
	if bursting:
		var move_bonus : int = int(burst_t.get("move_bonus_override", 0))
		if move_bonus > 0:
			move_line += " [color=%s]+%d[/color]" % [_INFO_COLOR_READY, move_bonus]
	lines.append(move_line)

	# ★ 武器信息（仅显示名字，去掉冗余参数）
	var s = unit.unit_stats
	if s.weapon_name != "":
		lines.append("武器: " + s.weapon_name)
	else:
		lines.append("武器: 无")

	# 防具
	var armor_slots : Array = unit.get_armor_slots()
	if armor_slots != null:
		var armor_lines : Array = []
		for i in range(armor_slots.size()):
			var inst = armor_slots[i]
			if inst:
				var data = ItemManager.get_item_data(inst.item_id)
				if data: armor_lines.append("  槽" + str(i+1) + ": " + data.name)
				else: armor_lines.append("  槽" + str(i+1) + ": （未知）")
			else: armor_lines.append("  槽" + str(i+1) + ": （空）")
		if armor_lines.size() > 0:
			lines.append("防具:")
			lines.append_array(armor_lines)

	# ★ v6.84：阵型系统已移除，不再显示阵型配合

	# ★ v6.82：地形信息不再塞进单位面板，改由独立地形面板与单位面板同时显示（见 _on_request_show_info 单位分支）。

	info_text_label.text = "\n".join(lines)
	_adjust_info_panel(info_text_label, info_panel, unit, show_avatar, force_replay)

	# ★ v7.36：攻击方式菜单激活时，鼠标在单位/菜单间移动会每帧发 request_show_info，
	#   若在这里重算高亮会清掉/覆盖菜单项的范围格（表现为"范围框跳出一下就消失"）。
	#   菜单自身负责范围格显示与切换，这里直接跳过。
	if Globals.is_attack_menu_active:
		return
	if not is_dragging:
		if unit == _suppressed_range_unit:
			highlight_manager.clear_highlight()
		else:
			_show_unit_ranges(unit)


## ★ v6.82：地形面板应放的一侧——与单位面板相反。
##   单位面板在屏幕右半 → 地形面板放左；单位面板在左半 → 地形面板放右。
func _terrain_opposite_of(ref_unit: Unit) -> bool:
	if ref_unit == null or not is_instance_valid(ref_unit):
		return false   # 无参照时固定右（地形悬停的原行为）
	var vp_size := get_viewport().get_visible_rect().size
	var xform := get_viewport().get_canvas_transform()
	var screen_x : float = (xform * ref_unit.global_position).x
	# 单位面板：screen_x >= 半屏 → 面板放左；否则放右。地形取反。
	return screen_x < vp_size.x * 0.5


func _adjust_info_panel(label: Control, panel: PanelContainer,
		ref_unit: Unit = null, show_avatar: bool = false, force_replay: bool = false):
	var vp_size := get_viewport().get_visible_rect().size
	var avatar_rect := get_node_or_null("Info/AvatarRect") as TextureRect
	var avatar_bg := get_node_or_null("Info/AvatarBg") as Panel

	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	if avatar_bg: avatar_bg.set_anchors_preset(Control.PRESET_TOP_LEFT)
	if avatar_rect: avatar_rect.set_anchors_preset(Control.PRESET_TOP_LEFT)

	# ★ 修复：原逻辑把"单位在屏幕左侧"判断为面板也放左侧，结果正好挡住单位附近的视野。
	#   正确做法：单位在哪一侧，面板就放到**对侧**，让单位附近的画面保持清爽。
	var align_left_side : bool = false
	if ref_unit != null and is_instance_valid(ref_unit):
		var xform := get_viewport().get_canvas_transform()
		var screen_x : float = (xform * ref_unit.global_position).x
		align_left_side = (screen_x >= vp_size.x * 0.5)
	else:
		align_left_side = false

	if align_left_side:
		panel.offset_left = INFO_PANEL_MARGIN
		panel.offset_right = panel.offset_left + INFO_PANEL_WIDTH
	else:
		panel.offset_right = vp_size.x - INFO_PANEL_MARGIN
		panel.offset_left = panel.offset_right - INFO_PANEL_WIDTH

	panel.offset_top = INFO_PANEL_MARGIN

	# ★ v6.96：信息面板改 RichTextLabel（支持 BBCode 局部着色），Label 专有属性按类型分别设置。
	if label is RichTextLabel:
		var rtl := label as RichTextLabel
		rtl.fit_content = true
		rtl.scroll_active = false
		rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rtl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	else:
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		if label is Label:
			(label as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var panel_style = panel.get_theme_stylebox("panel")
	var margin_top = panel_style.get_margin(SIDE_TOP) if panel_style else 0.0
	var margin_bottom = panel_style.get_margin(SIDE_BOTTOM) if panel_style else 0.0
	var margin_left = panel_style.get_margin(SIDE_LEFT) if panel_style else 0.0
	var margin_right = panel_style.get_margin(SIDE_RIGHT) if panel_style else 0.0

	var panel_width = panel.offset_right - panel.offset_left - margin_left - margin_right
	label.size.x = panel_width

	var label_min_height = label.get_minimum_size().y
	var panel_height = maxf(label_min_height + margin_top + margin_bottom, 36.0)
	panel.offset_bottom = panel.offset_top + panel_height

	if show_avatar:
		if avatar_bg:
			avatar_bg.size = Vector2(AVATAR_SIZE, AVATAR_SIZE)
			var target_x : float
			if align_left_side:
				target_x = panel.offset_right + AVATAR_GAP
			else:
				target_x = panel.offset_left - AVATAR_GAP - AVATAR_SIZE
			avatar_bg.offset_left = target_x
			avatar_bg.offset_right = target_x + AVATAR_SIZE
			avatar_bg.offset_top = INFO_PANEL_MARGIN
			avatar_bg.offset_bottom = INFO_PANEL_MARGIN + AVATAR_SIZE
		if avatar_rect:
			avatar_rect.size = Vector2(48, 48)
			var target_x2 : float
			if align_left_side:
				target_x2 = panel.offset_right + AVATAR_GAP + 3.0
			else:
				target_x2 = panel.offset_left - AVATAR_GAP - AVATAR_SIZE + 3.0
			avatar_rect.offset_left = target_x2
			avatar_rect.offset_right = target_x2 + 48.0
			avatar_rect.offset_top = INFO_PANEL_MARGIN + 3.0
			avatar_rect.offset_bottom = INFO_PANEL_MARGIN + 3.0 + 48.0

	if force_replay or not panel.visible or _is_panel_fading_out(panel):
		PanelRevealer.show_panel(panel)

func _on_request_hide_info():
	_hide_unit_info_panel()
	_hide_terrain_info_panel()

	# 重置缓存，以便再次悬停时重新触发
	_cached_info_unit = null
	_cached_info_cell = Vector2i(-999, -999)
	_cached_info_has_orb = false

	if _drag_move_controller == null or not _drag_move_controller.is_dragging():
		highlight_manager.clear_highlight() # ★ 不传参数，它会自动使用上面记录的中心点


# ============================================================
#  头像显隐
# ============================================================
func _show_avatar(avatar_rect: TextureRect, bg_rect: Panel, force_replay: bool = false):
	if avatar_rect and is_instance_valid(avatar_rect):
		var need_show := force_replay \
			or not avatar_rect.visible \
			or _is_panel_fading_out(avatar_rect)
		if need_show:
			avatar_rect.visible = true
			PanelRevealer.show_panel(avatar_rect)

	if bg_rect and is_instance_valid(bg_rect):
		var need_show2 := force_replay \
			or not bg_rect.visible \
			or _is_panel_fading_out(bg_rect)
		if need_show2:
			bg_rect.visible = true
			PanelRevealer.show_panel(bg_rect)


func _hide_avatar(avatar_rect: TextureRect, bg_rect: Panel):
	if _is_panel_stable(avatar_rect):
		PanelRevealer.hide_panel(avatar_rect)
	if _is_panel_stable(bg_rect):
		PanelRevealer.hide_panel(bg_rect)


# ============================================================
#  设置栏
# ============================================================
## ★ v6.99：设置类面板贴屏幕左右边沿显示，与触发时鼠标同侧（与单位信息面板的对侧逻辑相反）。
##   鼠标在屏幕右半 → 面板贴右边；在左半 → 贴左边。留边用 INFO_PANEL_MARGIN。
##   这样面板出现在鼠标就近一侧，减少鼠标移动距离。
func _place_setting_panel_at_mouse_side(panel: Control) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var vp_size := get_viewport().get_visible_rect().size
	var mouse_x : float = get_viewport().get_mouse_position().x
	# 先取宽高再改锚点；隐藏中的面板 size 一般仍有效，为首次打开加 offset 兜底。
	var panel_w : float = panel.size.x
	var panel_h : float = panel.size.y
	if panel_w <= 0.0:
		panel_w = panel.offset_right - panel.offset_left
	if panel_h <= 0.0:
		panel_h = panel.offset_bottom - panel.offset_top
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	if mouse_x >= vp_size.x * 0.5:
		panel.offset_right = vp_size.x - INFO_PANEL_MARGIN
		panel.offset_left = panel.offset_right - panel_w
	else:
		panel.offset_left = INFO_PANEL_MARGIN
		panel.offset_right = panel.offset_left + panel_w
	panel.offset_top = INFO_PANEL_MARGIN
	panel.offset_bottom = panel.offset_top + panel_h


func _on_request_show_setting():
	if _is_panel_stable(setting_panel):
		return

	# info_panel 走扫出动画
	if _is_panel_stable(info_panel):
		PanelRevealer.hide_panel(info_panel)

	# ★ 地形面板与 setting_panel 位置可能重叠，必须瞬间消失（和 avatar 同款 force_hide）
	_force_hide_terrain_info_panel()

	# avatar 与 setting_panel 位置重叠，必须瞬间消失
	var avatar_rect := get_node_or_null("Info/AvatarRect") as TextureRect
	var avatar_bg := get_node_or_null("Info/AvatarBg") as Panel
	if avatar_rect:
		PanelRevealer.force_hide(avatar_rect)
	if avatar_bg:
		PanelRevealer.force_hide(avatar_bg)

	if _is_panel_stable(team_view_panel):
		PanelRevealer.hide_panel(team_view_panel)
	if _is_panel_stable(setting_menu_panel):
		PanelRevealer.hide_panel(setting_menu_panel)

	# ★ v6.99：按点击地面的鼠标位置同侧贴边显示
	_place_setting_panel_at_mouse_side(setting_panel)
	PanelRevealer.show_panel(setting_panel)


func _on_request_hide_setting():
	if _is_panel_stable(setting_panel):
		PanelRevealer.hide_panel(setting_panel)
	if _is_panel_stable(team_view_panel):
		PanelRevealer.hide_panel(team_view_panel)
	if _is_panel_stable(setting_menu_panel):
		PanelRevealer.hide_panel(setting_menu_panel)


func _move_ash_layer_on_top() -> void:
	if _ash_tile_layer != null and is_instance_valid(_ash_tile_layer):
		move_child(_ash_tile_layer, get_child_count() - 1)


## ★ v7.22：同步灰烬地块火焰（fire001 已改为 3 帧序列图，循环播放）。
## ★ 差异更新：只增删变化的格子，已有地块不重建 → 动画不会每次同步都从头开始。
func _sync_ash_tile_visuals() -> void:
	if _ash_tile_layer == null or not is_instance_valid(_ash_tile_layer): return
	# 每次同步把火焰层移到子节点末尾，确保盖在地图装饰物/单位之上
	if get_child(get_child_count() - 1) != _ash_tile_layer:
		move_child(_ash_tile_layer, get_child_count() - 1)
	if _looping_effect_scene == null:
		_looping_effect_scene = load(Config.PATHS.LOOPING_EFFECT_SCENE) as PackedScene
	if _looping_effect_scene == null: return

	var live_cells : Array = CombatManager.ash_tiles.keys()

	# 清掉已失效 / 地块已消失的节点
	for cell in _ash_fx_nodes.keys():
		var node = _ash_fx_nodes[cell]
		if not live_cells.has(cell) or not is_instance_valid(node):
			if is_instance_valid(node):
				node.queue_free()
			_ash_fx_nodes.erase(cell)

	# 新增新地块；已有地块保留原节点，动画继续播
	for cell in live_cells:
		if _ash_fx_nodes.has(cell) and is_instance_valid(_ash_fx_nodes[cell]):
			continue
		var fx := _looping_effect_scene.instantiate() as LoopingEffectSprite
		if fx == null: continue
		fx.position = grid_to_world(cell)   # grid_to_world 返回格中心；场景里已设 centered=true
		_ash_tile_layer.add_child(fx)
		fx.setup("fire001")
		_ash_fx_nodes[cell] = fx


func _on_soul_fire_changed(current: int, max_carried: int):
	# ★ v7.28：文字与 bar 统一判定——纯粹按是否爆发分两态，0 也是未爆发白。
	var is_burst : bool = SoulFireManager.is_bursting()
	if soul_fire_bar and is_instance_valid(soul_fire_bar):
		soul_fire_bar.max_value = max_carried
		soul_fire_bar.value = current
		var bar_style : StyleBoxFlat
		if is_burst:
			if _sf_bar_style_burst == null:
				_sf_bar_style_burst = _make_soul_fire_bar_style(SF_COLOR_BURST)
			bar_style = _sf_bar_style_burst
		else:
			if _sf_bar_style_normal == null:
				_sf_bar_style_normal = _make_soul_fire_bar_style(SF_COLOR_NORMAL)
			bar_style = _sf_bar_style_normal
		soul_fire_bar.add_theme_stylebox_override("fill", bar_style)
	if soul_fire_label and is_instance_valid(soul_fire_label):
		soul_fire_label.text = "%d/%d" % [current, max_carried]
		# 不叠加任何中文状态字；用 font_color override 而非 modulate——后者可能被 theme/父节点叠加成白色。
		soul_fire_label.add_theme_color_override("font_color", SF_COLOR_BURST if is_burst else SF_COLOR_NORMAL)

	# ★ v7.14：魂火数量一变化就刷新当前单位信息面板——
	#   爆发行颜色(橙/灰)、技能行可用性(魂火够不够)、属性爆发+N 都依赖魂火，必须实时更新。
	#   清缓存绕过 _on_request_show_info 的稳定判断，强制重扫当前单位。
	if is_instance_valid(_cached_info_unit) and info_panel != null and info_panel.visible:
		var cached_unit : Unit = _cached_info_unit
		_cached_info_unit = null
		_on_request_show_info(cached_unit)


## ★ v7.00：生成魂火条 fill 用的纯色样式（无圆角、无边距，贴合 HUD 6px 高的细条）。
func _make_soul_fire_bar_style(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	return sb


func _on_speed_changed(new_speed: int):
	if speed_indicator == null: return
	if new_speed == 0:
		speed_indicator.visible = false
	else:
		speed_indicator.visible = true
		var prefix = "+" if new_speed > 0 else ""
		speed_indicator.text = prefix + str(new_speed) + "X"


func _on_show_enemy_preview(move_cells: Dictionary, attack_cells: Dictionary, attack_color: Color):
	highlight_manager.clear_highlight()
	highlight_manager.show_enemy_preview(move_cells, attack_cells, attack_color)


# ============================================================
#  结束回合
# ============================================================
func _end_player_turn():
	if TurnManager.is_game_over:
		return
	if TurnManager.current_turn_team != TurnManager.Team.PLAYER:
		return
	if Globals.is_transitioning or Globals.is_fading:
		return
	if _is_any_ui_active():
		return

	SignalBus.request_hide_info.emit()
	SignalBus.request_hide_setting.emit()
	SignalBus.request_clear_highlight.emit()

	var allies = []
	for unit in UnitManager.unit_list:
		if unit.unit_stats.team_id == 0 and unit.hit_points > 0:
			allies.append(unit)
	for ally in allies:
		ally.can_act_this_turn = false
		ally.set_gray(true)

	InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.current_highlight_cells = {}

	TurnManager.start_turn(TurnManager.Team.ENEMY)


## v5.1 修复：等待战前对话结束，带超时兜底 + 信号竞态保护。
## 覆盖三种会永久挂起的场景：
##  1) play_dialogue_by_id 返回 true 但 DialogueUI 未加载 → 信号永不发出
##  2) dialogue_finished 在 await 建立前就发出 → await 永远等不到
##  3) 对话被其他系统中途打断/重置 → 信号丢失
func _await_dialogue_with_timeout(timeout_sec: float = 6.0) -> void:
	# 场景 2：进入时对话已经结束，直接返回，不再等待
	if not Globals.is_dialogue_active:
		return
	# v5.5：GDScript 的 lambda 捕获是「按值」的，在 lambda 里给外部局部变量赋值
	# 既不会生效、也会触发 CONFUSABLE_CAPTURE_REASSIGNMENT 编译错误。
	# 改用单元素字典做 holder（与 Arena.gd 的 holder["value"] 写法一致），引用语义可写。
	var holder : Dictionary = {"finished": false}
	var on_finished := func(): holder["finished"] = true
	if not DialogueManager.dialogue_finished.is_connected(on_finished):
		DialogueManager.dialogue_finished.connect(on_finished, CONNECT_ONE_SHOT)

	var start_ms : int = Time.get_ticks_msec()
	var timeout_ms : int = int(timeout_sec * 1000.0)
	while not holder["finished"] and Globals.is_dialogue_active:
		if not is_inside_tree():
			break
		if Time.get_ticks_msec() - start_ms > timeout_ms:
			push_warning("[Battlefield] 战前对话等待超时(%ds)，强制关闭以避免输入锁死" % int(timeout_sec))
			DialogueManager.reset()
			Globals.is_dialogue_active = false
			break
		await get_tree().process_frame
	if DialogueManager.dialogue_finished.is_connected(on_finished):
		DialogueManager.dialogue_finished.disconnect(on_finished)


func _wait_for_ui_clear(timeout_ms: int = 5000) -> void:
	var start = Time.get_ticks_msec()
	# ★ 核心修改：去除对 Globals.is_transitioning 的判断，只等待真正需要玩家交互的 UI
	# 因为 is_transitioning 是 TurnController 接下来要自己处理的状态，不能用来阻塞自己
	while Globals.is_dialogue_active or Globals.is_item_get_popup_active \
			or Globals.level_up_performing_count > 0 \
			or (_level_up_popup != null and is_instance_valid(_level_up_popup)):
		if not is_inside_tree():
			return
		# ★ v8.x：升级弹窗是「等玩家点击」的模态面板，不是残留 UI——
		#   超时看门狗只清残留标志，绝不强关还开着的升级弹窗，也不把它计入超时。
		#   （修复前这里还有缩进 bug：清标志 / 强关弹窗 / break 全落在超时 if 之外，
		#     循环第一帧就把弹窗 hide+queue_free 并走关闭链——玩家没点，弹窗却瞬间消失，
		#     紧接着直接切回合 / 弹结算，这就是「升级面板自动跳过」的直接根因。）
		if _level_up_popup != null and is_instance_valid(_level_up_popup):
			await get_tree().process_frame
			continue
		if Time.get_ticks_msec() - start > timeout_ms:
			# ★ v5.15：超时说明标志异常残留，必须强制清除。
			# 原逻辑仅 break、标志仍为 true → CursorController 持续锁光标、
			# 看门狗 legit_blocked 恒真不介入 → 换回合后永久无法操作单位。
			push_warning("Battlefield: 等待 UI 结束超时，强制清理残留 UI 状态")
			if Globals.is_dialogue_active:
				DialogueManager.reset()
			Globals.is_dialogue_active = false
			Globals.is_item_get_popup_active = false
			Globals.level_up_performing_count = 0   # ★ v6.58：超时兜底，避免胜利永久被卡
			break
		await get_tree().process_frame


func _is_any_ui_active() -> bool:
	return (
		Globals.is_dialogue_active or
		Globals.is_item_get_popup_active or
		(_level_up_popup != null and is_instance_valid(_level_up_popup)) or
		Globals.is_fading or
		Globals.is_transitioning or
		Globals.is_performing_action
	)


func _on_back_camp_pressed():
	PanelRevealer.force_hide(setting_panel)
	PanelRevealer.force_hide(team_view_panel)
	PanelRevealer.force_hide(setting_menu_panel)

	InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.current_empty_cell = Vector2i(-1, -1)
	SignalBus.request_clear_highlight.emit()
	SignalBus.request_hide_info.emit()

	SoundManager.play_select_sound()
	GameState.show_abandon_confirmation(self)


func _on_back_to_menu_pressed():
	PanelRevealer.force_hide(setting_panel)
	PanelRevealer.force_hide(team_view_panel)
	PanelRevealer.force_hide(setting_menu_panel)

	InputManager.selected_unit = null
	InputManager.interaction_phase = InputManager.Phase.IDLE
	InputManager.current_empty_cell = Vector2i(-1, -1)
	SoundManager.play_select_sound()

	var current_scene = get_tree().current_scene
	var scene_path : String = ""
	if current_scene:
		scene_path = current_scene.scene_file_path

	if scene_path.ends_with("Battlefield.tscn"):
		GameState.undo_battle_entry()
		GameState.interrupt_state = GameState.InterruptState.MAP
	else:
		GameState.interrupt_state = GameState.InterruptState.MAP

	SaveManager.save_game(SaveManager.current_slot, false)
	get_tree().change_scene_to_file("res://content/scenes/ui/MainMenu.tscn")


func _on_request_setting_right_click():
	var is_tv_open = _is_panel_stable(team_view_panel)
	var is_sm_open = _is_panel_stable(setting_menu_panel)
	var is_setting_open = _is_panel_stable(setting_panel)

	if is_tv_open:
		PanelRevealer.hide_panel(team_view_panel)
		PanelRevealer.show_panel(setting_panel)
		SoundManager.play_cancel_sound()
		return

	if is_sm_open:
		PanelRevealer.hide_panel(setting_menu_panel)
		PanelRevealer.show_panel(setting_panel)
		SoundManager.play_cancel_sound()
		return

	if is_setting_open:
		PanelRevealer.hide_panel(setting_panel)
		SignalBus.request_hide_info.emit()
		SoundManager.play_cancel_sound()
		InputManager.interaction_phase = InputManager.Phase.IDLE
		InputManager.current_empty_cell = Vector2i(-1, -1)
		return


# ============================================================
#  胜利目标可视化 + 状态 HUD
# ============================================================
var _objective_marker_layer : Node2D = null
var _objective_status_label : Label = null
var _last_obj_status_text : String = ""


func _render_objective_markers():
	if _objective_marker_layer and is_instance_valid(_objective_marker_layer):
		_objective_marker_layer.queue_free()
	_objective_marker_layer = null

	if ObjectiveManager == null:
		return
	var obj_type : int = ObjectiveManager.get_objective_type()
	if obj_type == MapData.ObjectiveType.ANNIHILATE:
		return

	_objective_marker_layer = Node2D.new()
	_objective_marker_layer.name = "ObjectiveMarkerLayer"
	_objective_marker_layer.z_index = 0
	add_child(_objective_marker_layer)

	match obj_type:
		MapData.ObjectiveType.CAPTURE:
			_render_capture_marker()
		MapData.ObjectiveType.FLAG:
			_render_flag_markers()
		MapData.ObjectiveType.ASSAULT:
			_render_assault_marker()


func _render_capture_marker():
	var cell : Vector2i = ObjectiveManager.get_capture_cell()
	if cell == Vector2i(-1, -1):
		return
	_draw_cell_marker(cell, Color(1.0, 0.85, 0.3, 0.35), "★", Color(1.0, 0.85, 0.3))


func _render_flag_markers():
	var flag_cell : Vector2i = ObjectiveManager.get_flag_cell()
	var goal_cell : Vector2i = ObjectiveManager.get_flag_goal_cell()
	if flag_cell != Vector2i(-1, -1):
		_draw_cell_marker(flag_cell, Color(0.9, 0.3, 0.3, 0.4), "旗", Color(1.0, 0.4, 0.4))
	if goal_cell != Vector2i(-1, -1):
		_draw_cell_marker(goal_cell, Color(0.3, 0.9, 0.3, 0.4), "终", Color(0.4, 1.0, 0.4))


func _render_assault_marker():
	pass


func _draw_cell_marker(cell: Vector2i, bg_color: Color, text: String, text_color: Color):
	if _objective_marker_layer == null or not is_instance_valid(_objective_marker_layer):
		return

	var px : float = float(cell.x) * MapConst.CELL_SIZE
	var py : float = float(cell.y) * MapConst.CELL_SIZE

	var rect := ColorRect.new()
	rect.color = bg_color
	rect.size = Vector2(MapConst.CELL_SIZE, MapConst.CELL_SIZE)
	rect.position = Vector2(px, py)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objective_marker_layer.add_child(rect)

	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 8)
	label.add_theme_color_override("font_color", text_color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 2)
	label.size = Vector2(MapConst.CELL_SIZE, MapConst.CELL_SIZE)
	label.position = Vector2(px, py)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objective_marker_layer.add_child(label)


func _create_objective_status_label():
	if _objective_status_label and is_instance_valid(_objective_status_label):
		return
	if ObjectiveManager == null:
		return
	if ObjectiveManager.is_annihilate():
		return

	_objective_status_label = Label.new()
	_objective_status_label.name = "ObjectiveStatusLabel"
	_objective_status_label.add_theme_font_size_override("font_size", 7)
	_objective_status_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	_objective_status_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_objective_status_label.add_theme_constant_override("outline_size", 2)
	_objective_status_label.anchor_left = 0.5
	_objective_status_label.anchor_right = 0.5
	_objective_status_label.offset_left = -100
	_objective_status_label.offset_right = 100
	_objective_status_label.offset_top = 46
	_objective_status_label.offset_bottom = 60
	_objective_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective_status_label.z_index = 99
	_objective_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_objective_status_label)
	_last_obj_status_text = ""
	_refresh_objective_status()


func _refresh_objective_status():
	if not _objective_status_label or not is_instance_valid(_objective_status_label):
		return
	if ObjectiveManager == null:
		if _last_obj_status_text != "":
			_objective_status_label.text = ""
			_last_obj_status_text = ""
		return

	var new_text : String = ""
	match ObjectiveManager.get_objective_type():
		MapData.ObjectiveType.CAPTURE:
			var cur : int = ObjectiveManager.get_capture_progress()
			var need : int = ObjectiveManager.get_capture_hold_turns()
			new_text = "占领 %d / %d" % [cur, need]
		MapData.ObjectiveType.FLAG:
			if ObjectiveManager.get_flag_carrier() != null:
				new_text = "已拾旗 → 带回终点"
			else:
				new_text = "未拾旗 → 前往旗帜位置"
		MapData.ObjectiveType.ASSAULT:
			new_text = "击杀目标 Boss"
		_:
			new_text = ""

	if new_text != _last_obj_status_text:
		_objective_status_label.text = new_text
		_last_obj_status_text = new_text


# ============================================================
#  Boss 情报 banner
# ============================================================
var _intel_banner : Label = null


func _deferred_show_boss_intel():
	return # ★ 关闭显示


func _show_intel_banner(text : String):
	if _intel_banner and is_instance_valid(_intel_banner):
		_intel_banner.queue_free()

	var lb := Label.new()
	lb.name = "IntelBanner"
	lb.text = "⚡ 情报：" + text
	lb.add_theme_font_size_override("font_size", 9)
	lb.add_theme_color_override("font_color", Color(0.8, 0.7, 1.0))
	lb.add_theme_color_override("font_outline_color", Color.BLACK)
	lb.add_theme_constant_override("outline_size", 3)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.anchor_left = 0.5
	lb.anchor_right = 0.5
	lb.offset_left = -180
	lb.offset_right = 180
	lb.offset_top = 76
	lb.offset_bottom = 104
	lb.z_index = 100
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lb)
	_intel_banner = lb

	var tw := create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(lb, "modulate:a", 0.0, 0.8).set_delay(4.0)
	tw.tween_callback(func():
		if is_instance_valid(lb):
			lb.queue_free()
		if _intel_banner == lb:
			_intel_banner = null
	)


# ============================================================
#  波次 HUD + 增援警告 banner
# ============================================================
var _wave_hud_label : Label = null
var _wave_warning_banner : Label = null


func _connect_wave_signals():
	pass # ★ 已废弃：不再需要波次 UI 提示

func _disconnect_wave_signals():
	pass # ★ 已废弃：不再需要波次 UI 提示

func _ensure_wave_hud():
	if _wave_hud_label and is_instance_valid(_wave_hud_label):
		return
	_wave_hud_label = Label.new()
	_wave_hud_label.name = "WaveIndicator"
	_wave_hud_label.add_theme_font_size_override("font_size", 8)
	_wave_hud_label.add_theme_color_override("font_color", Color(0.9, 0.75, 1.0))
	_wave_hud_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_wave_hud_label.add_theme_constant_override("outline_size", 2)
	_wave_hud_label.position = Vector2(240, 208)
	_wave_hud_label.size = Vector2(80, 14)
	_wave_hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_wave_hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_wave_hud_label)


func _on_wave_advanced(_current : int, _total : int):
	return # ★ 用户要求：不在战场上显示跟随地图的文字

func _on_wave_warning(_next_wave : int, _total : int):
	return # ★ 用户要求：不在战场上显示跟随地图的文字


func _show_wave_warning_banner(text : String):
	if _wave_warning_banner and is_instance_valid(_wave_warning_banner):
		_wave_warning_banner.queue_free()

	var lb := Label.new()
	lb.name = "WaveWarningBanner"
	lb.text = text
	lb.add_theme_font_size_override("font_size", 10)
	lb.add_theme_color_override("font_color", Color(1.0, 0.5, 0.35))
	lb.add_theme_color_override("font_outline_color", Color.BLACK)
	lb.add_theme_constant_override("outline_size", 3)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.anchor_left = 0.5
	lb.anchor_right = 0.5
	lb.offset_left = -140
	lb.offset_right = 140
	lb.offset_top = 104
	lb.offset_bottom = 128
	lb.z_index = 100
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lb)
	_wave_warning_banner = lb

	var tw := create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(lb, "modulate:a", 0.0, 0.5).set_delay(2.5)
	tw.tween_callback(func():
		if is_instance_valid(lb):
			lb.queue_free()
		if _wave_warning_banner == lb:
			_wave_warning_banner = null
	)


func _deferred_show_objective_banner():
	return # ★ 关闭显示


func _show_objective_banner():
	if _objective_banner and is_instance_valid(_objective_banner):
		_objective_banner.queue_free()

	var text : String = "★ 目标：" + ObjectiveManager.get_description()
	var lb := Label.new()
	lb.name = "ObjectiveBanner"
	lb.text = text
	lb.add_theme_font_size_override("font_size", 11)
	lb.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	lb.add_theme_color_override("font_outline_color", Color.BLACK)
	lb.add_theme_constant_override("outline_size", 3)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.anchor_left = 0.5
	lb.anchor_right = 0.5
	lb.offset_left = -180
	lb.offset_right = 180
	lb.offset_top = 16
	lb.offset_bottom = 42
	lb.z_index = 100
	add_child(lb)
	_objective_banner = lb

	var tw := create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(lb, "modulate:a", 0.0, 0.8).set_delay(3.0)
	tw.tween_callback(func():
		if is_instance_valid(lb):
			lb.queue_free()
		if _objective_banner == lb:
			_objective_banner = null
	)


# 用于挂载/更新头像和文字
func _update_unit_display_info(unit_type: String, stats_text: String, avatar_bg: Panel, avatar_rect: TextureRect, stats_label: Label):
	if stats_label:
		stats_label.text = stats_text

	var avatar_id = GameState.get_unit_avatar(unit_type)
	var has_avatar = false

	if avatar_id != "":
		var tex = IconManager.get_icon_or_null(avatar_id)
		if tex:
			if avatar_rect.texture != tex:
				avatar_rect.texture = tex
			has_avatar = true

	if has_avatar:
		avatar_rect.custom_minimum_size = Vector2(50, 50)
		avatar_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		avatar_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_show_avatar(avatar_rect, avatar_bg)
	else:
		_hide_avatar(avatar_rect, avatar_bg)


# ============================================================
#  地形信息面板（与单位信息面板同款样式 + PanelRevealer 开关）
# ============================================================
func _create_terrain_info_panel():
	var info_root = get_node_or_null("Info")
	if info_root == null:
		push_warning("[Battlefield] 未找到 Info 节点，地形信息面板无法创建")
		return

	_terrain_info_panel = PanelContainer.new()
	_terrain_info_panel.name = "TerrainInfoPanel"
	_terrain_info_panel.visible = false
	_terrain_info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stylebox = load(Config.PATHS.STYLEBOX_8BIT)
	if stylebox:
		_terrain_info_panel.add_theme_stylebox_override("panel", stylebox)
	info_root.add_child(_terrain_info_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	_terrain_info_panel.add_child(vbox)

	_terrain_info_label = Label.new()
	_terrain_info_label.add_theme_font_size_override("font_size", 6)
	_terrain_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_terrain_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_terrain_info_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vbox.add_child(_terrain_info_label)


func _adjust_terrain_info_panel(force_replay: bool = false, align_left_side: bool = false):
	if _terrain_info_panel == null or not is_instance_valid(_terrain_info_panel):
		return
	if _terrain_info_label == null or not is_instance_valid(_terrain_info_label):
		return

	var vp_size := get_viewport().get_visible_rect().size

	_terrain_info_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# ★ v6.82：默认仍固定右（纯地形悬停）；单位悬停时传对侧，避免与单位面板重叠。
	# ★ v6.83：地形面板用自己的窄宽度，避免跟着单位面板一起变宽占屏。
	if align_left_side:
		_terrain_info_panel.offset_left = INFO_PANEL_MARGIN
		_terrain_info_panel.offset_right = _terrain_info_panel.offset_left + TERRAIN_PANEL_WIDTH
	else:
		_terrain_info_panel.offset_right = vp_size.x - INFO_PANEL_MARGIN
		_terrain_info_panel.offset_left = _terrain_info_panel.offset_right - TERRAIN_PANEL_WIDTH
	_terrain_info_panel.offset_top = INFO_PANEL_MARGIN

	_terrain_info_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_terrain_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_terrain_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_terrain_info_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var panel_style = _terrain_info_panel.get_theme_stylebox("panel")
	var margin_top = panel_style.get_margin(SIDE_TOP) if panel_style else 0.0
	var margin_bottom = panel_style.get_margin(SIDE_BOTTOM) if panel_style else 0.0
	var margin_left = panel_style.get_margin(SIDE_LEFT) if panel_style else 0.0
	var margin_right = panel_style.get_margin(SIDE_RIGHT) if panel_style else 0.0

	var panel_width = _terrain_info_panel.offset_right - _terrain_info_panel.offset_left - margin_left - margin_right
	_terrain_info_label.size.x = panel_width

	var label_min_height = _terrain_info_label.get_minimum_size().y
	var panel_height = maxf(label_min_height + margin_top + margin_bottom, 28.0)
	_terrain_info_panel.offset_bottom = _terrain_info_panel.offset_top + panel_height

	if force_replay or not _terrain_info_panel.visible or _is_panel_fading_out(_terrain_info_panel):
		PanelRevealer.show_panel(_terrain_info_panel)


func _hide_terrain_info_panel():
	if _terrain_info_panel and is_instance_valid(_terrain_info_panel):
		if _is_panel_stable(_terrain_info_panel):
			PanelRevealer.hide_panel(_terrain_info_panel)


func _force_hide_terrain_info_panel():
	if _terrain_info_panel and is_instance_valid(_terrain_info_panel):
		PanelRevealer.force_hide(_terrain_info_panel)


## 隐藏单位信息面板 + 头像（走扫出，与地形面板显示对称）
func _hide_unit_info_panel():
	if info_panel and is_instance_valid(info_panel):
		if _is_panel_stable(info_panel):
			PanelRevealer.hide_panel(info_panel)
	var avatar_rect := get_node_or_null("Info/AvatarRect") as TextureRect
	var avatar_bg := get_node_or_null("Info/AvatarBg") as Panel
	if _is_panel_stable(avatar_bg):
		PanelRevealer.hide_panel(avatar_bg)
	if _is_panel_stable(avatar_rect):
		PanelRevealer.hide_panel(avatar_rect)


func _create_damage_preview_panel():
	var canvas = CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)

	_damage_preview_panel = PanelContainer.new()
	var stylebox = load(Config.PATHS.STYLEBOX_8BIT)
	if stylebox:
		_damage_preview_panel.add_theme_stylebox_override("panel", stylebox)
	_damage_preview_panel.visible = false
	_damage_preview_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_damage_preview_panel)

	var margin = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_bottom", 4)
	_damage_preview_panel.add_child(margin)

	_damage_preview_label = Label.new()
	_damage_preview_label.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	_damage_preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_damage_preview_label.add_theme_color_override("font_color", Color.WHITE)
	margin.add_child(_damage_preview_label)


## ★ v6.81：爆发态普攻特性的短标签（无实际爆发效果时返回空串）。
##   用于预览/菜单里把"特性名"贴在攻击/回复数值前，不单列冗长说明。
## ★ v7.07：流派标签 burst_label 已删除——伤害预览不再贴"坚守/秘法"等前缀，恒返回空串。
##   保留函数与调用点，避免改动伤害预览的大量拼接逻辑。
func _burst_preview_tag(_unit: Unit) -> String:
	return ""


## ★ v6.81：把特性字典压成一行短标签（已挂到属性行的字段跳过，避免重复）。
func _condense_trait(cfg: Dictionary) -> String:
	if cfg.is_empty():
		return ""
	var parts : Array = []
	# ★ v7.65：爆发面板不再显示给敌人挂状态（灼烧/眩晕已移除），只列战场数值/自生/辅助效果。
	if int(cfg.get("knockback", 0)) > 0: parts.append("击退%d" % int(cfg["knockback"]))
	if int(cfg.get("cleanse", 0)) > 0: parts.append("净化%d" % int(cfg["cleanse"]))
	if float(cfg.get("team_heal_ratio", 0.0)) > 0.0: parts.append("全队+%d%%HP" % int(float(cfg["team_heal_ratio"]) * 100.0))
	if int(cfg.get("soulfire_gain", 0)) > 0: parts.append("回%d魂火" % int(cfg["soulfire_gain"]))
	if int(cfg.get("soulfire_on_heal", 0)) > 0: parts.append("治疗回%d魂火" % int(cfg["soulfire_on_heal"]))
	if int(cfg.get("soulfire_gain_on_kill", 0)) > 0: parts.append("击杀回%d魂火" % int(cfg["soulfire_gain_on_kill"]))
	if bool(cfg.get("reset_action_on_kill", false)): parts.append("击杀再动")
	if bool(cfg.get("counter_boost", false)): parts.append("反击强化")
	if float(cfg.get("reflect", 0.0)) > 0.0: parts.append("反弹%d%%" % int(float(cfg["reflect"]) * 100.0))
	if float(cfg.get("defense_shred", 0.0)) > 0.0: parts.append("破甲%d%%" % int(float(cfg["defense_shred"]) * 100.0))
	# ★ v7.04：补燃烧常驻效果——之前面板漏显示这三项。
	if float(cfg.get("damage_reduction", 0.0)) > 0.0: parts.append("减伤%d%%" % int(float(cfg["damage_reduction"]) * 100.0))
	if float(cfg.get("heal_bonus", 0.0)) > 0.0: parts.append("治疗+%d%%" % int(float(cfg["heal_bonus"]) * 100.0))
	if int(cfg.get("move_bonus_override", 0)) > 0: parts.append("移动+%d" % int(cfg["move_bonus_override"]))
	# ★ v7.08：新爆发增益字段的面板显示。
	for attr_key in ["strength", "dexterity", "intelligence", "faith"]:
		var bv : int = int(cfg.get(attr_key + "_bonus", 0))
		if bv > 0:
			var cn : String = str(UIConst.ATTR_LABELS.get(attr_key, attr_key))
			parts.append("%s+%d" % [cn, bv])
	if int(cfg.get("attack_range_bonus", 0)) > 0: parts.append("射程+%d" % int(cfg["attack_range_bonus"]))
	if float(cfg.get("shield_hp_ratio", 0.0)) > 0.0: parts.append("减伤%d%%" % int(float(cfg["shield_hp_ratio"]) * 100.0))
	if int(cfg.get("extra_action", 0)) > 0: parts.append("每回合再动")
	if float(cfg.get("damage_mult", 1.0)) > 1.0: parts.append("伤害×%.2f" % float(cfg["damage_mult"]))
	return " ".join(parts)


func show_damage_preview(attacker: Unit, defender: Unit):
	if _damage_preview_panel == null or not is_instance_valid(attacker) or not is_instance_valid(defender):
		return

	var text : String = ""
	var tag : String = _burst_preview_tag(attacker)
	var tag_prefix : String = (tag + " ") if tag != "" else ""

	if attacker.unit_stats.team_id == defender.unit_stats.team_id:
		# ★ 友军分支（v6.81：统一"回复/急救 +XHP 魂火-N"口径）
		var is_healer : bool = (attacker.get_weapon_type() == "staff")
		var is_full_hp : bool = defender.hit_points >= defender.unit_stats.max_hp
		var emergency_cost : int = SoulFireManager.get_emergency_heal_cost()
		var emergency_ready : bool = SoulFireManager.can_spend(emergency_cost) and not is_full_hp

		if is_healer:
			if is_full_hp:
				text = "目标满血"
			else:
				var actual_heal : int = CombatManager.get_expected_heal_preview(attacker, defender)
				text = "回复 %s+%dHP" % [tag_prefix, actual_heal]

			if emergency_ready:
				var em_amt : int = CombatManager.get_expected_emergency_heal(attacker, defender)
				var actual_em : int = mini(defender.hit_points + em_amt, defender.unit_stats.max_hp) - defender.hit_points
				var em_line : String = "急救 +%dHP 魂火-%d" % [actual_em, emergency_cost]
				text = em_line if text == "目标满血" else (text + "\n" + em_line)
		else:
			if is_full_hp:
				text = "目标满血"
			elif emergency_ready:
				var heal_amt : int = CombatManager.get_expected_emergency_heal(attacker, defender)
				var actual_heal : int = mini(defender.hit_points + heal_amt, defender.unit_stats.max_hp) - defender.hit_points
				text = "急救 +%dHP 魂火-%d" % [actual_heal, emergency_cost]
			else:
				text = "魂火不足"
	else:
		# ★ 敌军分支（v6.81：普攻只写"攻击 -XHP"，爆发态带特性名）
		var dmg = CombatManager.calculate_damage(attacker, defender)
		text = "攻击 %s-%dHP" % [tag_prefix, dmg]
		if defender.can_counter() and defender.get_weapon_type() != "staff":
			var counter_dmg = CombatManager.calculate_damage(defender, attacker)
			text += "\n反击 -%dHP" % counter_dmg

	# 更新文本和界面
	_damage_preview_label.text = text
	_damage_preview_panel.size = _damage_preview_panel.get_combined_minimum_size()
	_damage_preview_panel.visible = true

	# 位置计算
	var screen_pos = get_viewport().get_canvas_transform() * defender.global_position
	var target_pos = screen_pos + Vector2(-_damage_preview_panel.size.x / 2.0, -45)

	var vp_size = get_viewport().get_visible_rect().size
	if target_pos.x < 4.0: target_pos.x = 4.0
	if target_pos.x + _damage_preview_panel.size.x > vp_size.x - 4.0:
		target_pos.x = vp_size.x - _damage_preview_panel.size.x - 4.0

	_damage_preview_panel.global_position = target_pos


func hide_damage_preview():
	if _damage_preview_panel:
		_damage_preview_panel.visible = false


func disable_auto_battle() -> void:
	if _auto_battle_manager != null:
		_auto_battle_manager.set_enabled(false)
	else:
		Globals.is_auto_battle = false


func _toggle_auto_battle():
	if _auto_battle_manager == null:
		return
	_auto_battle_manager.request_toggle()


## ★ v6.68b：开启自动战斗时主动收掉会挡住操作的瞬态面板，
##   供 AllyAutoBattleManager 在开关切换时调用。
func force_close_transient_ui() -> void:
	if _drag_move_controller and _drag_move_controller.has_method("force_close_attack_menu"):
		_drag_move_controller.force_close_attack_menu()
	if setting_panel:
		PanelRevealer.force_hide(setting_panel)
	if team_view_panel:
		PanelRevealer.force_hide(team_view_panel)
	if setting_menu_panel:
		PanelRevealer.force_hide(setting_menu_panel)
	SignalBus.request_hide_setting.emit()
	SignalBus.request_hide_info.emit()
	
	
## 敌方威胁区是客观静态数据：只由当前已激活敌人的位置、移动力与射程决定，
## 与玩家光标 / 预览落点无关。旧实现把玩家单位临时瞬移到光标格再计算，
## 会改变 UnitManager.get_reachable_cells 的占位阻挡，使红点随鼠标移动漂移（v5.9 修复）。
## 每次进入选中 / 拖拽会话刷新一次，会话内全程复用同一份结果。
func refresh_enemy_danger_zones() -> void:
	_enemy_danger_zones = _calc_enemy_danger_zones()
	
	
# ============================================================
# 危险区计算与提示
# ============================================================
func _calc_enemy_danger_zones() -> Dictionary:
	var danger_map: Dictionary = {}
	for u in UnitManager.unit_list:
		if not is_instance_valid(u) or u.unit_stats.team_id != 1 or u.hit_points <= 0:
			continue
		if not u.visible: # ★ 核心修复：跳过隐藏的波次敌人
			continue
			
		var move_range = u.get_total_move_range()
		var reach = UnitManager.get_reachable_cells(u.grid_cell, move_range, u)
		
		var stats = u.unit_stats
		if stats.weapon_name == "":
			continue
			
		var max_r = stats.attack_range + u.bonus_attack_range + CombatManager.get_burst_range_bonus(u)
		var min_r = stats.min_attack_range
		
		for r_cell in reach.keys():
			for x in range(-max_r, max_r + 1):
				for y in range(-max_r, max_r + 1):
					var dist = abs(x) + abs(y)
					if dist >= min_r and dist <= max_r:
						var t_cell = r_cell + Vector2i(x, y)
						if TerrainManager.get_terrain(t_cell) != TerrainManager.TerrainType.IMPASSABLE_ALL:
							if not danger_map.has(t_cell):
								danger_map[t_cell] = []
							if u not in danger_map[t_cell]:
								danger_map[t_cell].append(u)
	return danger_map


## ★ v7.50：暴击预警——攻击表演前在攻击单位头顶显示白描边感叹号，
##   文字/大小复用敌方危险提示的 "!"，颜色与暴击跳字统一，短暂停留后消失。
func show_crit_indicator(unit: Unit) -> void:
	if not is_instance_valid(unit):
		return
	var lb := Label.new()
	lb.text = "!"
	lb.add_theme_font_size_override("font_size", 14)
	lb.add_theme_color_override("font_color", DAMAGE_POPUP_SCRIPT.CRIT_COLOR)
	lb.add_theme_color_override("font_outline_color", Color.WHITE)
	lb.add_theme_constant_override("outline_size", 4)
	lb.z_index = 100
	lb.z_as_relative = false
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.size = Vector2(16, 16)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.position = unit.global_position + Vector2(-8, -18)
	add_child(lb)
	# 短暂停留，让玩家看清是哪个单位触发了暴击
	await get_tree().create_timer(0.28, true, false, true).timeout
	if is_instance_valid(lb):
		lb.queue_free()


func show_danger_indicators(attackers: Array) -> void:
	clear_danger_indicators()
	for enemy in attackers:
		if not is_instance_valid(enemy): continue
		var lb := Label.new()
		lb.text = "!"
		lb.add_theme_font_size_override("font_size", 14) 
		
		lb.add_theme_color_override("font_color", Color(MapConst.HIGHLIGHT_ATTACK.r, MapConst.HIGHLIGHT_ATTACK.g, MapConst.HIGHLIGHT_ATTACK.b, 1.0))
		lb.add_theme_color_override("font_outline_color", Color.WHITE)
		lb.add_theme_constant_override("outline_size", 4)
		
		lb.z_index = 100
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		
		lb.size = Vector2(16, 16)
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.position = enemy.global_position + Vector2(-8, -18)
		
		add_child(lb)
		_danger_indicators.append(lb)


func clear_danger_indicators() -> void:
	for lb in _danger_indicators:
		if is_instance_valid(lb):
			lb.queue_free()
	_danger_indicators.clear()

func _show_unit_ranges(unit: Unit):
	# ★ 核心修复：使用剩余移动力 remaining_move，而不是总移动力
	var move_range : int = unit.remaining_move
	
	# 如果处于非玩家回合或者单位不可行动，则不显示移动范围（避免误导）
	if unit.unit_stats.team_id == 0 and (not unit.can_act_this_turn or unit.has_acted):
		move_range = 0
		
	var reachable = UnitManager.get_reachable_cells(unit.grid_cell, move_range, unit)

	# 修复：直接读内联字段
	var s = unit.unit_stats
	if s == null or s.weapon_name == "":
		highlight_manager.clear_highlight(unit.grid_cell)
		highlight_manager.show_move_highlight(reachable, MapConst.HIGHLIGHT_MOVE, -1, true, unit.grid_cell)
		return

	var max_range : int = s.attack_range + unit.bonus_attack_range + CombatManager.get_burst_range_bonus(unit)
	var min_range : int = s.min_attack_range

	var threat_cells : Dictionary = {}
	for move_cell in reachable.keys():
		for x in range(-max_range, max_range + 1):
			for y in range(-max_range, max_range + 1):
				var dist = abs(x) + abs(y)
				if dist < min_range or dist > max_range: continue
				var c = move_cell + Vector2i(x, y)
				if c.x < 0 or c.x >= TerrainManager.grid_size.x: continue
				if c.y < 0 or c.y >= TerrainManager.grid_size.y: continue

				var tt : int = TerrainManager.get_terrain(c)
				if tt == TerrainManager.TerrainType.IMPASSABLE_ALL: continue

				if reachable.has(c): continue

				var occ = UnitManager.get_unit_at_cell(c)
				if occ != null and not UnitManager.is_attack_target_of(unit, occ): continue
				threat_cells[c] = true

	# ★ 统一使用攻击红色
	var color = MapConst.HIGHLIGHT_ATTACK
	var danger_color = Color(MapConst.HIGHLIGHT_ATTACK.r, MapConst.HIGHLIGHT_ATTACK.g, MapConst.HIGHLIGHT_ATTACK.b, 1.0)
	
	var danger_cells = {}
	if unit.unit_stats.team_id == 0:
		refresh_enemy_danger_zones()
		danger_cells = _enemy_danger_zones
		
	# 过滤掉不在移动范围内的危险区，只显示移动范围内可能被打的格子
	var filtered_danger = {}
	for c in danger_cells:
		if reachable.has(c):
			filtered_danger[c] = danger_cells[c]
		
	highlight_manager.clear_highlight(unit.grid_cell)
	highlight_manager.show_enemy_preview(reachable, threat_cells, color, unit.grid_cell, false, filtered_danger, danger_color)

# ★ 新增：移动完全部单位且无目标时的结束回合确认
func _show_end_turn_confirm():
	if TurnManager.current_turn_team != TurnManager.Team.PLAYER:
		return
		
	var popup := PopupMenu.new()
	var stylebox = load(Config.PATHS.STYLEBOX_8BIT)
	if stylebox:
		popup.add_theme_stylebox_override("panel", stylebox)
	popup.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_NORMAL)
	popup.add_theme_constant_override("v_separation", 4)
	popup.add_theme_constant_override("h_separation", 4)
	add_child(popup)
	
	popup.add_item("移动完毕，无可攻击目标", 0)
	popup.set_item_disabled(0, true) # 标题文本不可点击
	popup.add_separator()
	popup.add_item("结束回合 (进入敌方回合)", 1)
	
	popup.id_pressed.connect(func(id):
		if id == 1:
			# 确认结束回合
			TurnManager.start_turn(TurnManager.Team.ENEMY)
			InputManager.selected_unit = null
			InputManager.interaction_phase = InputManager.Phase.IDLE
	)
	
	# 右键或点击外部自动关闭，不做任何处理，相当于取消
	var mouse_pos = get_viewport().get_mouse_position()
	popup.position = Vector2i(mouse_pos)
	popup.popup()
