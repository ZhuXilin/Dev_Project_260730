extends TestPlugin

## BattleTestPlugin — 战斗专项测试入口
##
## 进入真实 Battlefield（复用地图 / 单位 / EnemyAI / TurnManager），叠加
## BattleTestConsole 提供位移、击退、数值伤害、debuff/DOT、敌方 AI 单步测试。
## 单位选择用头像按钮、装备选择用 ItemManager 解锁列表（复用现有 UI 组件）。

const CONSOLE_SCRIPT := preload("res://function/tool/checker/BattleTestConsole.gd")
## 测试专用地图（独立副本，不污染正式关卡池）
const TEST_MAP_PATH := "res://content/scenes/maps/testmap/testmap.tres"

var _console: Node = null
var _day: int = 1
var _day_buttons: Array = []


func get_key() -> String: return "battle_test"
func get_category() -> String: return "战斗测试"
func get_display_name() -> String: return "战斗专项测试"


func get_status_text() -> String:
	return "第%d天 · 位移/数值/异常/AI" % _day


func build_params(container: VBoxContainer, on_ready: Callable):
	container.add_child(_make_label("进入测试战场（独立地图），叠加测试控制台：", 7))
	container.add_child(_make_label("地图固定为 testmap，天数仅作战斗配置标识。", 6))
	var day_row := HBoxContainer.new()
	day_row.add_theme_constant_override("separation", 4)
	for d in [1, 2, 3]:
		var b := _make_button("第%d天" % d, 8)
		b.toggle_mode = true
		b.button_pressed = (d == _day)
		b.custom_minimum_size = Vector2(40, 0)
		b.pressed.connect(_on_day.bind(d))
		day_row.add_child(b)
		_day_buttons.append({"d": d, "b": b})
	container.add_child(day_row)

	var hint := _make_label("启动后进战场，自动弹出全屏测试菜单。\n按 Esc 关闭后即可正常操作战场；再按 Esc 重新打开。\n按 1 键可唤回 GM 面板换配置。", 6)
	hint.modulate = Color(0.75, 0.75, 0.75)
	container.add_child(hint)
	on_ready.call()


func _on_day(d: int) -> void:
	_day = d
	for it in _day_buttons:
		var b: Variant = it.get("b")
		if b is Button and is_instance_valid(b):
			(b as Button).button_pressed = (int(it.get("d", -1)) == _day)
	_notify_status_changed()


func validate() -> String:
	return ""


func launch():
	_close_console()
	set_keep_hidden(true)
	var harness := _get_harness()
	if harness:
		harness.visible = false

	# 准备测试队伍（我方 3 人）
	GameState.party.clear()
	GameState.current_faction = "王国"
	for key in ["swordsman", "spearman", "axeman"]:
		var ud := UnitDataManager.create_unit_data(key)
		# ★ 与正常流程(GameState._reset_run)一致：装入 base_soul_skill 主动技能槽。
		#   缺这步 → talent_slots 只有被动词条 → get_ready_active_skills 恒空 →
		#   自动战斗/手动都只普攻(skill=-)，永不进魂火爆发 → 爆发带击退的
		#   swordsman/spearman 永远推不动敌人，魂火技能也用不出来。
		BuildManager.reset_unit_build(ud)
		GameState.party.append(ud)
	GameState.main_unit_name = "swordsman"

	# 固定使用测试专用地图（独立副本），不再复用正式关卡池
	var map_data = load(TEST_MAP_PATH) as MapData
	if map_data == null:
		push_error("[BattleTestPlugin] 测试地图加载失败: " + TEST_MAP_PATH)
		return
	GameState.current_map_data = map_data
	GameState.current_day = _day
	GameState.should_advance_day = false
	GameState.resume_node_id = ""
	GameState.is_map_mode = false
	Globals.is_map_mode = false
	Globals.reset_all_game_state()

	# 监听场景切换完成，切到战场后叠加控制台
	var tree := _get_tree()
	if tree:
		if not tree.node_added.is_connected(_on_node_added):
			tree.node_added.connect(_on_node_added)
	_change_scene(Config.PATHS.BATTLEFIELD_SCENE)
	print("[BattleTestPlugin] 进入战场（第%d天），控制台将在战场就绪后叠加" % _day)


func _on_node_added(node: Node) -> void:
	# Battlefield 根节点进树后，延迟叠加控制台（等它的 _ready 建好单位）
	if node is Node2D and node.scene_file_path == Config.PATHS.BATTLEFIELD_SCENE:
		call_deferred("_attach_console")


func _attach_console() -> void:
	var tree := _get_tree()
	if tree == null:
		return
	# 等两帧，确保战场单位已生成
	for i in range(3):
		await tree.process_frame
	if is_instance_valid(_console):
		return
	_console = CONSOLE_SCRIPT.new()
	tree.root.add_child(_console)
	print("[BattleTestPlugin] 控制台已叠加")


func _close_console() -> void:
	if is_instance_valid(_console):
		_console.queue_free()
	_console = null
	var tree := _get_tree()
	if tree and tree.node_added.is_connected(_on_node_added):
		tree.node_added.disconnect(_on_node_added)


func on_deactivate():
	_close_console()
