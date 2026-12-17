extends TestPlugin

## UI 组件速览：一键拉起散落在 Camp / 结算 / 弹窗 / 战后的独立界面，
## 方便目视核对按钮皮肤、底图、布局（这些界面平时要走完整流程才看得到）。
## ★ 非阻塞：启动后立即返回，GM 面板保持隐藏；按 1 键可随时唤回换目标重测。

# 目标定义：name=显示名 / path=场景 / setup=启动前特殊处理 / need_party=是否需要队伍
const TARGETS : Dictionary = {
	"secret_merchant": {"name": "黑市商人（隐藏）", "path": "res://content/scenes/ui/SecretMerchantUI.tscn", "setup": "", "need_party": false},
	"anvil_tavern":    {"name": "灰烬铁匠 / 酒馆", "path": Config.PATHS.ANVIL_TAVERN_UI, "setup": "anvil", "need_party": false},
	"soul_altar":      {"name": "守火者 / 魂栈", "path": Config.PATHS.SOUL_ALTAR_UI, "setup": "", "need_party": false},
	"dispatch":        {"name": "游魂向导 / 派遣", "path": Config.PATHS.DISPATCH_UI, "setup": "", "need_party": true},
	"arena":           {"name": "斗技场", "path": Config.PATHS.ARENA_UI, "setup": "", "need_party": true},
	"reward_summary":  {"name": "结算面板", "path": Config.PATHS.REWARD_SUMMARY_UI, "setup": "reward", "need_party": false},
	"confirm":         {"name": "确认弹窗", "path": Config.PATHS.CONFIRM_UI, "setup": "confirm", "need_party": false},
	"talent_unlock":   {"name": "天赋解锁", "path": Config.PATHS.TALENT_UNLOCK_UI, "setup": "", "need_party": false},
	"save_select":     {"name": "存档选择", "path": Config.PATHS.SAVE_SELECT_UI, "setup": "", "need_party": false},
	"relic_select":    {"name": "战后遗物三选一", "path": Config.PATHS.RELIC_SELECT_UI, "setup": "relic", "need_party": true},
}

var _target : String = "secret_merchant"
var _ui = null
var _target_buttons : Dictionary = {}

# 遗物三选一专属参数（选中该目标时才显示）
var _slot_mode : String = "empty"   # empty=空槽直接三选一 / full=满槽替换
var _cand_mode : String = "random"  # random=真实加权抽取 / long=固定长描述候选
var _slot_buttons : Dictionary = {}
var _cand_buttons : Dictionary = {}
var _relic_params : VBoxContainer = null


func get_key() -> String: return "ui_components"
func get_category() -> String: return "UI 组件"
func get_display_name() -> String: return "界面速览"


func get_status_text() -> String:
	var name : String = str(TARGETS.get(_target, {}).get("name", "?"))
	if _target == "relic_select":
		var slot_cn : String = "空槽" if _slot_mode == "empty" else "满槽"
		var cand_cn : String = "随机" if _cand_mode == "random" else "长文本固定"
		return "%s（%s / %s）" % [name, slot_cn, cand_cn]
	return name


func build_params(container: VBoxContainer, on_ready: Callable):
	container.add_child(_make_label("选择要预览的界面，点启动直接打开：", 7))
	container.add_child(_make_label("启动后 GM 面板自动隐藏；按 1 键唤回换目标。", 6))

	for key in TARGETS:
		var b := _make_button(str(TARGETS[key].get("name", key)), 7)
		b.toggle_mode = true
		b.button_pressed = (key == _target)
		b.pressed.connect(_on_target_selected.bind(key))
		container.add_child(b)
		_target_buttons[key] = b

	# 遗物三选一专属参数区
	_relic_params = VBoxContainer.new()
	_relic_params.add_theme_constant_override("separation", 2)
	_relic_params.add_child(_make_label("— 遗物三选一参数 —", 7))
	_relic_params.add_child(_make_label("槽位状态：", 7))
	var slot_row := HBoxContainer.new()
	slot_row.add_theme_constant_override("separation", 4)
	for item in [["empty", "空槽（直接三选一）"], ["full", "满槽（替换流程）"]]:
		var b := _make_button(str(item[1]), 7)
		b.toggle_mode = true
		b.button_pressed = (_slot_mode == str(item[0]))
		b.pressed.connect(_on_slot_mode.bind(str(item[0])))
		slot_row.add_child(b)
		_slot_buttons[str(item[0])] = b
	_relic_params.add_child(slot_row)
	_relic_params.add_child(_make_label("候选来源：", 7))
	var cand_row := HBoxContainer.new()
	cand_row.add_theme_constant_override("separation", 4)
	for item in [["random", "随机（真实抽取）"], ["long", "固定长描述（测对齐）"]]:
		var b := _make_button(str(item[1]), 7)
		b.toggle_mode = true
		b.button_pressed = (_cand_mode == str(item[0]))
		b.pressed.connect(_on_cand_mode.bind(str(item[0])))
		cand_row.add_child(b)
		_cand_buttons[str(item[0])] = b
	_relic_params.add_child(cand_row)
	_relic_params.visible = (_target == "relic_select")
	container.add_child(_relic_params)

	container.add_child(_make_label("会自动补全测试队伍 / 解锁内容，避免空数据。", 6))
	on_ready.call()


func _on_target_selected(key: String):
	_target = key
	for k in _target_buttons:
		var b: Button = _target_buttons[k] as Button
		if is_instance_valid(b):
			b.button_pressed = (str(k) == key)
	if _relic_params:
		_relic_params.visible = (key == "relic_select")
	_notify_status_changed()


func _on_slot_mode(m: String):
	_slot_mode = m
	for k in _slot_buttons:
		var b: Button = _slot_buttons[k] as Button
		if is_instance_valid(b):
			b.button_pressed = (str(k) == m)
	_notify_status_changed()


func _on_cand_mode(m: String):
	_cand_mode = m
	for k in _cand_buttons:
		var b: Button = _cand_buttons[k] as Button
		if is_instance_valid(b):
			b.button_pressed = (str(k) == m)
	_notify_status_changed()


func on_deactivate():
	_close_ui()


func _close_ui():
	if is_instance_valid(_ui):
		_ui.queue_free()
	_ui = null


func launch():
	_close_ui()
	set_keep_hidden(true)
	var harness := _get_harness()
	if harness:
		harness.visible = false

	var cfg : Dictionary = TARGETS.get(_target, {})
	if cfg.is_empty():
		push_error("[UIComponentTestPlugin] 未知目标: " + _target)
		return

	_prepare_data(bool(cfg.get("need_party", false)))

	match str(cfg.get("setup", "")):
		"reward":
			_launch_reward_summary()
			return
		"confirm":
			_launch_confirm()
			return
		"relic":
			_launch_relic_select()
			return

	var path : String = str(cfg.get("path", ""))
	if not ResourceLoader.exists(path):
		push_error("[UIComponentTestPlugin] 场景不存在: " + path)
		return
	var scene = load(path)
	if not scene:
		push_error("[UIComponentTestPlugin] 加载失败: " + path)
		return

	_ui = scene.instantiate()
	_attach_to_root(_ui)

	# AnvilTavern 需要 setup(tab)；2 = ARMOR_CODEX（防具图鉴，界面默认页签）
	if str(cfg.get("setup", "")) == "anvil" and _ui.has_method("setup"):
		_ui.call("setup", 2)

	# 通用关闭信号清理引用
	if _ui.has_signal("closed") and not _ui.closed.is_connected(_on_ui_closed):
		_ui.closed.connect(_on_ui_closed)

	print("[UIComponentTestPlugin] 已启动：%s" % str(cfg.get("name", _target)))


func _on_ui_closed():
	_ui = null


func _launch_reward_summary():
	var summary = Globals.get_reward_summary()
	if summary == null:
		push_error("[UIComponentTestPlugin] RewardSummaryUI 未找到")
		return
	_ui = summary
	summary.setup_reward(500, 3, [], false, "测试结算")
	summary.open()
	if summary.has_signal("confirmed") and not summary.confirmed.is_connected(_on_ui_closed):
		summary.confirmed.connect(_on_ui_closed)
	print("[UIComponentTestPlugin] 已启动：结算面板")


func _launch_confirm():
	var tree := _get_tree()
	if tree == null:
		push_error("[UIComponentTestPlugin] 无法获取 SceneTree")
		return
	var inst = Globals.show_confirm(
		tree.root,
		"这是一个测试确认弹窗，用于核对按钮皮肤与尺寸。",
		"确定", "取消",
		func(): print("[UIComponentTestPlugin] 确认"),
		func(): print("[UIComponentTestPlugin] 取消"),
		true
	)
	_ui = inst
	print("[UIComponentTestPlugin] 已启动：确认弹窗")


func _launch_relic_select():
	# 解锁全部遗物，避免候选池不足 3 个而走「跳过」分支
	RelicManager.set_unlocked_relics(RelicManager.get_all_relic_ids())
	_setup_slots()

	var scene = load(Config.PATHS.RELIC_SELECT_UI)
	if not scene:
		push_error("[UIComponentTestPlugin] RelicSelectUI 未找到")
		return

	_ui = scene.instantiate()
	_attach_to_root(_ui)

	if _cand_mode == "long" and _ui.has_method("_build_candidates"):
		_force_long_desc_options(_ui)
	else:
		var owned : Array = []
		for r in GameState.get_relics_from_passives():
			owned.append(r.item_id)
		_ui.setup_options(owned)

	if _ui.has_signal("relic_selected") and not _ui.relic_selected.is_connected(_on_relic_selected):
		_ui.relic_selected.connect(_on_relic_selected)
	print("[UIComponentTestPlugin] 遗物三选一已启动：%s / %s" % [_slot_mode, _cand_mode])


func _on_relic_selected(relic_id: String):
	print("[UIComponentTestPlugin] 选择结果：", relic_id if relic_id != "" else "（放弃/跳过）")


func _setup_slots():
	GameState.init_passive_slots()
	if _slot_mode != "full":
		return
	# 满槽：塞满 6 个遗物实例；长文本固定模式下避开被强制展示的候选
	var forced : Array = _long_desc_ids(3)
	var pool : Array = []
	for rid in RelicManager.get_all_relic_ids():
		if str(rid) not in forced:
			pool.append(rid)
	if pool.is_empty():
		return
	for i in range(6):
		var rid : String = str(pool[i % pool.size()])
		var inst := ItemInstance.new()
		inst.item_id = rid
		inst.count = 1
		GameState.set_passive_at_slot(i, inst)


func _long_desc_ids(count: int) -> Array:
	var ids : Array = RelicManager.get_all_relic_ids()
	ids.sort_custom(func(a, b):
		var da : String = str(RelicManager.get_relic_data(str(a)).get("description", ""))
		var db : String = str(RelicManager.get_relic_data(str(b)).get("description", ""))
		return da.length() > db.length()
	)
	return ids.slice(0, mini(count, ids.size()))


func _force_long_desc_options(ui: Node):
	# 绕过加权随机，直接把描述最长的三个作为候选，便于目视验证「选择」按钮对齐
	ui.set("_slots_full", GameState.is_passive_full())
	ui.set("_relic_options", _long_desc_ids(3))
	var buttons : Dictionary = ui.get("_candidate_buttons")
	buttons.clear()
	ui.call("_build_candidates")
	buttons = ui.get("_candidate_buttons")
	ui.set("_no_options", buttons.is_empty())
	ui.call("_update_ui_state")


func _prepare_data(need_party: bool):
	# 只补队伍，不动解锁进度（天赋解锁界面需要保留未解锁词条才有内容）
	if need_party and GameState.party.is_empty():
		for key in ["swordsman", "spearman", "axeman"]:
			GameState.party.append(UnitDataManager.create_unit_data(key))
		GameState.main_unit_name = "swordsman"
