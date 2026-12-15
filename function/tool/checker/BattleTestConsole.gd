extends CanvasLayer
## BattleTestConsole — 战斗专项测试控制台（配合 BattleTestPlugin）
##
## 全屏弹出菜单（仿 GM 面板 TestHarness）：默认弹出，Esc 打开 / 关闭。
## 弹出时用全屏遮罩挡住战场点击，并置 Globals.is_battle_test_console_active=true
## 让 Battlefield._input 早退，彻底屏蔽战场操作。
## 提供四类专项测试 + 敌我单位选择 + 装备选择：
##   1) 位移与击退：手动移动 / 触发 GridPushManager.push 看落点伤害
##   2) 数值伤害：改 HP / 普攻伤害跳字
##   3) debuff 与 DOT：挂异常（持续回合）/ 引爆 / tick 掉血
##   4) 敌方 AI 单步：跑一次 EnemyAI 决策
## 纯测试工具，路径在 function/tool/ 下，UIButtonManager 不套皮肤。

const CELL: int = 16
var _status_label: RichTextLabel = null
var _hint_label: Label = null
var _selected: Unit = null

var _overlay: ColorRect = null       # 全屏遮罩，拦截战场点击
var _panel: Panel = null             # 居中主面板
var _avatar_row: HFlowContainer = null
var _equip_scroll: ScrollContainer = null
var _equip_list: VBoxContainer = null
var _equip_filter: int = 4   # 0=灼烧 1=冰冻 2=中毒 3=守护 4=全部（默认全显示）
var _push_cells: int = 1     # 击退格数，可调（默认 1 格，与游戏内爆发击退口径一致）
var _push_info_label: Label = null
var _open: bool = false


func _ready() -> void:
	layer = 210
	process_mode = Node.PROCESS_MODE_ALWAYS
	build_ui()
	# 进入战场后默认弹出菜单，屏蔽战场操作；Esc 可关闭后操作战场
	_set_open(true)


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var k: int = (event as InputEventKey).keycode
	# ★ Esc 统一开关：打开时关闭、关闭时打开（不再用 F3）
	if k == KEY_ESCAPE:
		# GM 测试面板可见时把 Esc 让给它，避免关 GM 面板误开测试台
		var harness := get_tree().root.get_node_or_null("TestHarness")
		if harness != null and harness.visible:
			return
		_set_open(not _open)
		get_viewport().set_input_as_handled()
		return


func _exit_tree() -> void:
	# 控制台销毁时务必清理屏蔽标志，避免战场输入被永久锁死
	if Globals.is_battle_test_console_active:
		Globals.is_battle_test_console_active = false


func _set_open(v: bool) -> void:
	_open = v
	if _overlay:
		_overlay.visible = v
	if _panel:
		_panel.visible = v
	Globals.is_battle_test_console_active = v
	if v:
		_rebuild_avatars()
		_rebuild_equip_list()
		_refresh()
		if _hint_label:
			_hint_label.text = "Esc 关闭菜单；关闭后按 Esc 可再次打开"


func build_ui() -> void:
	# ---- 全屏遮罩：拦截战场鼠标点击 ----
	_overlay = ColorRect.new()
	_overlay.name = "TestConsoleOverlay"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.color = Color(0, 0, 0, 0.55)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)

	# ---- 主面板：铺满整个画面，无边框无留白 ----
	_panel = Panel.new()
	_panel.name = "TestConsolePanel"
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 0.0
	_panel.offset_top = 0.0
	_panel.offset_right = 0.0
	_panel.offset_bottom = 0.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.09, 0.12, 1.0)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var root := VBoxContainer.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 0
	root.offset_top = 0
	root.offset_right = 0
	root.offset_bottom = 0
	root.add_theme_constant_override("separation", 4)
	_panel.add_child(root)

	# ---- 顶栏：标题 + 关闭提示 ----
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	root.add_child(top)
	var title := Label.new()
	title.text = "战斗测试台 (Esc 打开 / 关闭)"
	title.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_LARGE)
	top.add_child(title)

	_hint_label = Label.new()
	_hint_label.text = ""
	_hint_label.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_TINY)
	_hint_label.modulate = Color(0.75, 0.85, 1.0)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_hint_label)

	# ---- 主体：左列状态/配置，右列测试操作 ----
	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 8)
	root.add_child(main)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(188, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 3)
	main.add_child(left)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(184, 0)
	right.add_theme_constant_override("separation", 3)
	main.add_child(right)

	_build_left_column(left)
	_build_right_column(right)

	_rebuild_avatars()
	_rebuild_equip_list()
	_refresh()


func _build_left_column(parent: VBoxContainer) -> void:
	# 状态区
	parent.add_child(_section("=== 单位状态 ==="))
	_status_label = RichTextLabel.new()
	_status_label.custom_minimum_size = Vector2(0, 52)
	_status_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status_label.bbcode_enabled = true
	_status_label.scroll_active = true
	_status_label.add_theme_font_size_override("normal_font_size", UIConst.FONT_SIZE_TINY)
	parent.add_child(_status_label)

	# 单位选择（头像按钮）
	parent.add_child(_section("=== 敌我单位（头像可点）==="))
	_avatar_row = HFlowContainer.new()
	_avatar_row.add_theme_constant_override("separation", 2)
	parent.add_child(_avatar_row)

	# 装备选择（穿脱）
	parent.add_child(_section("=== 装备（点穿/脱，验词条debuff）==="))
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 2)
	filter_row.add_child(_btn("灼烧", _set_filter.bind(0)))
	filter_row.add_child(_btn("冰冻", _set_filter.bind(1)))
	filter_row.add_child(_btn("中毒", _set_filter.bind(2)))
	filter_row.add_child(_btn("守护", _set_filter.bind(3)))
	filter_row.add_child(_btn("全部", _set_filter.bind(4)))
	parent.add_child(filter_row)
	_equip_scroll = ScrollContainer.new()
	_equip_scroll.custom_minimum_size = Vector2(0, 44)
	_equip_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_equip_list = VBoxContainer.new()
	_equip_list.add_theme_constant_override("separation", 1)
	_equip_scroll.add_child(_equip_list)
	parent.add_child(_equip_scroll)


func _build_right_column(parent: VBoxContainer) -> void:
	# 1) 位移与击退
	parent.add_child(_section("=== 位移/击退 ==="))
	var mv_row := HBoxContainer.new()
	mv_row.add_theme_constant_override("separation", 2)
	mv_row.add_child(_btn("右移", _move_selected.bind(Vector2i(1, 0))))
	mv_row.add_child(_btn("左移", _move_selected.bind(Vector2i(-1, 0))))
	mv_row.add_child(_btn("上移", _move_selected.bind(Vector2i(0, -1))))
	mv_row.add_child(_btn("下移", _move_selected.bind(Vector2i(0, 1))))
	parent.add_child(mv_row)
	var kb_row := HBoxContainer.new()
	kb_row.add_theme_constant_override("separation", 2)
	kb_row.add_child(_btn("推少", _adjust_push_cells.bind(-1)))
	kb_row.add_child(_btn("推多", _adjust_push_cells.bind(1)))
	kb_row.add_child(_btn("推右", _push_selected.bind(Vector2i(1, 0))))
	kb_row.add_child(_btn("推左", _push_selected.bind(Vector2i(-1, 0))))
	parent.add_child(kb_row)
	var kb_row2 := HBoxContainer.new()
	kb_row2.add_theme_constant_override("separation", 2)
	kb_row2.add_child(_btn("推上", _push_selected.bind(Vector2i(0, -1))))
	kb_row2.add_child(_btn("推下", _push_selected.bind(Vector2i(0, 1))))
	parent.add_child(kb_row2)
	_push_info_label = Label.new()
	_push_info_label.text = "当前击退格数：%d（推少/推多调整 1~5）" % _push_cells
	_push_info_label.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_TINY)
	_push_info_label.modulate = Color(0.8, 0.8, 0.6)
	parent.add_child(_push_info_label)

	# 2) 数值伤害
	parent.add_child(_section("=== 数值伤害 ==="))
	var dmg_row := HBoxContainer.new()
	dmg_row.add_theme_constant_override("separation", 2)
	dmg_row.add_child(_btn("HP-5", _damage_selected.bind(5)))
	dmg_row.add_child(_btn("HP-20", _damage_selected.bind(20)))
	dmg_row.add_child(_btn("回满", _heal_selected))
	dmg_row.add_child(_btn("1血", _set_low_hp))
	parent.add_child(dmg_row)

	# 3) debuff 与 DOT
	parent.add_child(_section("=== debuff/DOT ==="))
	var db_row := HBoxContainer.new()
	db_row.add_theme_constant_override("separation", 2)
	db_row.add_child(_btn("+灼烧3回合", _add_debuff.bind(AbnormalManager.TYPE_BURN, 3)))
	db_row.add_child(_btn("+冻寒3回合", _add_debuff.bind(AbnormalManager.TYPE_FROST, 3)))
	db_row.add_child(_btn("+中毒3回合", _add_debuff.bind(AbnormalManager.TYPE_POISON, 3)))
	parent.add_child(db_row)
	var db_row2 := HBoxContainer.new()
	db_row2.add_theme_constant_override("separation", 2)
	db_row2.add_child(_btn("DOT", _tick_dot))
	db_row2.add_child(_btn("引爆", _detonate_burn))
	db_row2.add_child(_btn("清异常", _clear_debuff))
	parent.add_child(db_row2)

	# 4) 敌方 AI
	parent.add_child(_section("=== 敌方AI ==="))
	var ai_row := HBoxContainer.new()
	ai_row.add_theme_constant_override("separation", 2)
	ai_row.add_child(_btn("跑一次", _run_ai_once))
	ai_row.add_child(_btn("决策预览", _preview_ai))
	parent.add_child(ai_row)

	# 底部：返回按钮
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 4)
	var back := _btn("关闭菜单（Esc）", _close_console)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(back)
	parent.add_child(bottom)


func _close_console() -> void:
	_set_open(false)


func _section(text: String) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	lb.modulate = Color(0.9, 0.8, 0.5)
	return lb


func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 16)
	b.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
	b.pressed.connect(cb)
	return b


func _process(_d: float) -> void:
	if _open:
		_refresh()


# ---------- 单位选择（头像按钮）----------
func _living_units() -> Array:
	var out: Array = []
	for u in UnitManager.unit_list:
		if is_instance_valid(u) and u.hit_points > 0 and u.unit_stats != null:
			out.append(u)
	return out


func _rebuild_avatars() -> void:
	if _avatar_row == null:
		return
	for c in _avatar_row.get_children():
		c.queue_free()
	# 头像按钮：我方在前、敌方在后，复用 UnitDataManager 创建
	var allies: Array = []
	var enemies: Array = []
	for u in _living_units():
		if u.unit_stats.team_id == 0:
			allies.append(u)
		else:
			enemies.append(u)
	for u in allies + enemies:
		var unit_name: String = u.unit_stats.unit_name
		var btn: Button = UnitDataManager.create_unit_avatar_button(unit_name, Vector2(26, 26), Vector2(24, 24))
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		var cap := Label.new()
		cap.text = ("我" if u.unit_stats.team_id == 0 else "敌") + unit_name
		cap.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_TINY)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(btn)
		cell.add_child(cap)
		btn.pressed.connect(_on_avatar_pressed.bind(u))
		_avatar_row.add_child(cell)


func _on_avatar_pressed(u: Unit) -> void:
	if is_instance_valid(u):
		_selected = u
		_after_action("选中 %s" % _name(u))


# ---------- 装备选择（可复用 UI 的装备列表）----------
func _set_filter(f: int) -> void:
	_equip_filter = f
	_rebuild_equip_list()
	_after_action("装备筛选切换")


func _rebuild_equip_list() -> void:
	if _equip_list == null:
		return
	for c in _equip_list.get_children():
		c.queue_free()
	# ★ v8.x：ItemManager.get_armors() 的返回类型 bug 已修（get_items_by_type 内部改为 Array[ItemData]），
	# 这里的 get_all_item_ids + get_item_data 写法继续保留（不依赖解锁表，行为等价）。
	var armors: Array = []
	for iid in ItemManager.get_all_item_ids():
		var d: ItemData = ItemManager.get_item_data(iid)
		if d != null and d.type == "armor":
			armors.append(d)
	for data in armors:
		if data == null:
			continue
		# 按词条 school / tag 筛选（Resource 属性直接访问，不用 .get()）
		if _equip_filter < 4:
			var want: String = ["灼烧", "冰冻", "中毒", "守护"][_equip_filter]
			var tags: Array = data.tags
			if not tags.has(want):
				continue
		var item_id: String = data.id
		var b := _btn("%s [%s]" % [data.name, data.quality], _toggle_equip.bind(item_id))
		_equip_list.add_child(b)


func _toggle_equip(item_id: String) -> void:
	if not _valid():
		return
	var slots: Array = _selected.unit_stats.armor_slots
	# 已穿则脱下
	for i in range(slots.size()):
		var inst: Variant = slots[i]
		if inst is ItemInstance and (inst as ItemInstance).item_id == item_id:
			slots[i] = null
			_after_action("脱下 %s" % item_id)
			return
	# 未穿则用 ItemManager 生成实例（含随机词条）穿上
	var new_inst: ItemInstance = ItemManager.create_instance_with_affixes(item_id)
	if new_inst == null:
		_hint_label.text = "生成装备失败: " + item_id
		return
	var appended: bool = false
	for i in range(slots.size()):
		if slots[i] == null:
			slots[i] = new_inst
			appended = true
			break
	if not appended:
		slots.append(new_inst)
	_refresh_abnormal_from_equip()
	_after_action("穿上 %s" % item_id)


func _refresh_abnormal_from_equip() -> void:
	# AbnormalManager 的 profile 实时从 armor_slots 读取，无需缓存刷新；
	# 这里仅触发一次 UI 刷新占位，保证词条变化即时可见。
	_refresh()


# ---------- 1) 位移与击退 ----------
func _move_selected(dir: Vector2i) -> void:
	if not _valid():
		return
	var target: Vector2i = _selected.grid_cell + dir
	if UnitManager.get_unit_at_cell(target) != null:
		_hint_label.text = "目标格被占用"
		return
	_selected.update_position(target)
	_selected.position = Vector2(target.x * CELL + CELL / 2.0, target.y * CELL + CELL / 2.0)
	_after_action("移动到 %s" % target)


func _adjust_push_cells(delta: int) -> void:
	_push_cells = clampi(_push_cells + delta, 1, 5)
	if _push_info_label:
		_push_info_label.text = "当前击退格数：%d（推少/推多调整 1~5）" % _push_cells
	_hint_label.text = "击退格数 → %d" % _push_cells


func _push_selected(dir: Vector2i) -> void:
	if not _valid():
		return
	var attacker: Unit = null
	for u in _living_units():
		if u != _selected:
			attacker = u
			break
	if attacker == null:
		return
	_hint_label.text = "击退中…"
	# ★ 测试台模拟一次主伤害（取攻击者攻击力），三分支位置后果按其 50% 结算
	# 注意 attack 是 float，三元两支必须同类型，否则 INCOMPATIBLE_TERNARY
	var sim_main_damage: int = int(CombatManager.get_current_attack_base(attacker)) if attacker != null and attacker.unit_stats != null else 0
	# 表现层：先算落点并播位移动画，再把同一落点交给 push 只做逻辑结算
	var kb_info: Dictionary = GridPushManager.resolve(attacker, _selected, _push_cells, dir)
	GridPushManager.play_travel(_selected, dir, kb_info)
	var res: Dictionary = GridPushManager.push(attacker, _selected, _push_cells, dir, sim_main_damage, kb_info)
	for e in res.get("events", []):
		if not (e is Dictionary):
			continue
		var victim: Unit = e.get("unit") as Unit
		var dmg: int = int(e.get("damage", 0))
		var src: Unit = e.get("source") as Unit
		if src == null or not is_instance_valid(src):
			src = attacker
		if victim != null and is_instance_valid(victim) and dmg > 0:
			CombatManager.apply_position_damage(victim, dmg, src)
	_after_action("击退 moved=%d wall=%s chain=%d" % [
		int(res.get("moved", 0)), str(res.get("hit_wall", false)), int(res.get("chained", 0))])


# ---------- 2) 数值伤害 ----------
func _damage_selected(amount: int) -> void:
	if not _valid():
		return
	_selected.apply_damage(amount)
	_after_action("%s -%d HP" % [_name(_selected), amount])


func _heal_selected() -> void:
	if not _valid():
		return
	_selected.hit_points = _selected.unit_stats.max_hp
	_selected.update_hp_label()
	_after_action("回满")


func _set_low_hp() -> void:
	if not _valid():
		return
	_selected.hit_points = 1
	_selected.update_hp_label()
	_after_action("置 1 血")


# ---------- 3) debuff 与 DOT ----------
func _add_debuff(type: String, _unused_stacks: int) -> void:
	if not _valid():
		return
	# 持续回合制：取消层数，施加即满额 3 回合
	AbnormalManager.apply_forced(_selected, type, null, 0, "epic")
	_after_action("+%s（%d 回合）" % [type, AbnormalManager.STATUS_DURATION])


func _tick_dot() -> void:
	if not _valid():
		return
	var before: int = _selected.hit_points
	AbnormalManager.tick_dot(_selected)
	_after_action("DOT %d → %d" % [before, _selected.hit_points])


func _detonate_burn() -> void:
	if not _valid():
		return
	var n: int = AbnormalManager.get_turns(_selected, AbnormalManager.TYPE_BURN)
	if n <= 0:
		_hint_label.text = "无灼烧可引爆"
		return
	var dmg: int = maxi(1, int(CombatManager.get_current_attack_base(_selected) * AbnormalManager.CONSUME_RATIO[AbnormalManager.TYPE_BURN]))
	AbnormalManager.clear_type(_selected, AbnormalManager.TYPE_BURN)
	_selected.apply_damage(dmg)
	_after_action("引爆（剩 %d 回合） → %d 伤害" % [n, dmg])


func _clear_debuff() -> void:
	if not _valid():
		return
	AbnormalManager.clear_type(_selected)
	_after_action("清异常")


# ---------- 4) 敌方 AI ----------
func _run_ai_once() -> void:
	TurnManager.run_enemy_ai()
	_after_action("EnemyAI 队列已触发")


func _preview_ai() -> void:
	var foes: Array = []
	for u in _living_units():
		if u.unit_stats.team_id == 1:
			foes.append(u)
	if foes.is_empty():
		_hint_label.text = "无存活敌方单位"
		return
	var u: Unit = foes[0] as Unit
	var act: Dictionary = TurnManager.enemy_ai.decide_action_for(u)
	_hint_label.text = "AI 预览(%s): %s" % [_name(u), str(act)]
	_refresh()


# ---------- 辅助 ----------
func _valid() -> bool:
	if _selected == null or not is_instance_valid(_selected) or _selected.hit_points <= 0:
		_hint_label.text = "请先选择存活单位（点左栏头像）"
		return false
	return true


func _after_action(msg: String = "") -> void:
	if msg != "":
		_hint_label.text = msg
	_rebuild_avatars()
	_refresh()


func _name(u: Unit) -> String:
	if u == null or not is_instance_valid(u) or u.unit_stats == null:
		return "?"
	return u.unit_stats.unit_name


func _refresh() -> void:
	if _status_label == null:
		return
	var lines: Array[String] = []
	lines.append("选中: %s" % (_name(_selected) if _selected != null and is_instance_valid(_selected) else "无"))
	for u in _living_units():
		var burn: int = AbnormalManager.get_turns(u, AbnormalManager.TYPE_BURN)
		var frost: int = AbnormalManager.get_turns(u, AbnormalManager.TYPE_FROST)
		var poison: int = AbnormalManager.get_turns(u, AbnormalManager.TYPE_POISON)
		var team: String = "我" if u.unit_stats.team_id == 0 else "敌"
		var mark: String = "▶" if u == _selected else " "
		lines.append("%s%s %s %s HP%d/%d 烧%d冻%d毒%d" % [
			mark, team, u.unit_stats.unit_name, str(u.grid_cell), u.hit_points,
			u.unit_stats.max_hp, burn, frost, poison])
	_status_label.text = "\n".join(lines)
