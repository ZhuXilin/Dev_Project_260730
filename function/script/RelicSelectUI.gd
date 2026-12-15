extends CanvasLayer

signal relic_selected(relic_id: String)

@onready var relic_container: HBoxContainer = $Panel/VBoxContainer/RelicContainer
@onready var hint_label: Label = $Panel/VBoxContainer/HintLabel
@onready var existing_container: HBoxContainer = $Panel/VBoxContainer/ExistingContainer
@onready var cancel_btn: Button = $Panel/VBoxContainer/CancelButton
@onready var separator2: HSeparator = $Panel/VBoxContainer/Separator2

var _relic_options: Array = []
var _selected_candidate: String = ""
var _slots_full: bool = false
var _candidate_buttons: Dictionary = {}
var _no_options: bool = false   # ★ 候选池为空：显示「跳过」，避免永久 await

func _ready():
	cancel_btn.pressed.connect(_on_cancel_pressed)


func setup_options(exclude_ids: Array = []):
	_slots_full = GameState.is_passive_full()
	print("RelicSelectUI: 被动槽已满=", _slots_full)

	var owned_ids : Array = []
	for relic in GameState.get_relics_from_passives():
		owned_ids.append(relic.item_id)

	# ★ v6：光环并入遗物池——原光环的解锁走 GameState.unlocked_auras，
	#   与 RelicManager 的遗物解锁是两套。这里把已解锁且有遗物条目的光环
	#   一并作为候选源，否则解锁的光环永远进不了遗物三选一。
	var unlocked : Array = RelicManager.get_unlocked_relics()
	for aid_v in GameState.unlocked_auras:
		var aid: String = str(aid_v)
		if aid == "":
			continue
		if unlocked.has(aid):
			continue
		if RelicManager.get_relic_data(aid).is_empty():
			continue
		unlocked.append(aid)

	var pool = []
	for relic_id in unlocked:
		if relic_id in exclude_ids:
			continue
		if relic_id in owned_ids:
			continue
		# ★ v8.x：老虎机遗物只在魂栈获取，不进战斗遗物三选一池
		if bool(RelicManager.get_relic_data(relic_id).get("slot_machine", false)):
			continue
		pool.append(relic_id)

	if pool.size() < 3:
		print("警告：可选的遗物不足 3 个，仅 ", pool.size(), " 个")

	# ★ v6.62r：按稀有度权重不放回抽取（稀有遗物掉率低），替代等概率 shuffle
	_relic_options = RelicManager.weighted_pick(pool, 3)

	_build_candidates()
	# ★ 死锁修复：真正的按钮数可能为 0（候选虽非空但遗物数据为空），
	#   按实际生成的按钮判断，而不是按 _relic_options.size()。
	_no_options = _candidate_buttons.is_empty()
	_update_ui_state()


func _build_candidates():
	for child in relic_container.get_children():
		child.queue_free()
	_candidate_buttons.clear()

	for relic_id in _relic_options:
		var data = RelicManager.get_relic_data(relic_id)
		if data.is_empty():
			continue

		var vbox = VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 4)
		vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL

		# 统一加载图标
		var icon = data.get("icon")
		if icon is Texture2D:
			var icon_rect = TextureRect.new()
			icon_rect.texture = icon
			icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			icon_rect.custom_minimum_size = Vector2(32, 32)
			icon_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			vbox.add_child(icon_rect)

		var name_label = Label.new()
		name_label.text = data.get("name", "?")
		name_label.add_theme_font_size_override("font_size", 10)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(name_label)

		var desc_label = Label.new()
		desc_label.text = data.get("description", "")
		desc_label.add_theme_font_size_override("font_size", 6)
		desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# ★ 预留固定高度承载描述（1~5 行不等）：三张候选卡片等高，
		#   下方「选择」按钮横向对齐在同一条线，不会因某条描述变长而被往下挤。
		desc_label.custom_minimum_size = Vector2(100, 44)
		vbox.add_child(desc_label)

		var btn = Button.new()
		btn.text = "选择"
		btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
		btn.custom_minimum_size = Vector2(80, 20)
		btn.pressed.connect(_on_candidate_clicked.bind(relic_id))
		vbox.add_child(btn)

		relic_container.add_child(vbox)
		_candidate_buttons[relic_id] = btn


func _on_candidate_clicked(relic_id: String):
	print("候选点击: ", relic_id)

	if not _slots_full:
		_confirm_selection(relic_id)
		return

	_selected_candidate = relic_id
	_update_ui_state()


func _update_ui_state():
	# ★ 死锁修复：无可选项时必须给出「跳过」出口，让玩家能离开界面
	if _no_options:
		hint_label.text = "暂无可选取的遗物"
		hint_label.visible = true
		separator2.visible = false
		existing_container.visible = false
		cancel_btn.visible = true
		cancel_btn.text = "跳过"
		return

	if not _slots_full:
		hint_label.visible = false
		separator2.visible = false
		existing_container.visible = false
		cancel_btn.visible = false
		return

	if _selected_candidate == "":
		hint_label.text = "被动槽已满，请先点击上方候选遗物"
		hint_label.visible = true
		separator2.visible = true
		existing_container.visible = false
		cancel_btn.visible = false
	else:
		var data = RelicManager.get_relic_data(_selected_candidate)
		hint_label.text = "已选：" + data.get("name", "") + "，请点击下方遗物槽进行替换"
		hint_label.visible = true
		separator2.visible = true
		existing_container.visible = true
		cancel_btn.visible = true
		_build_existing_relics()


func _build_existing_relics():
	for child in existing_container.get_children():
		child.queue_free()

	var passives = GameState.get_passives()
	for i in range(passives.size()):
		var p = passives[i]
		var btn = Button.new()
		btn.add_theme_font_size_override("font_size", UIConst.BUTTON_FONT_SIZE)
		btn.custom_minimum_size = Vector2(80, 20)

		if p == null:
			btn.text = "空"
			btn.pressed.connect(_on_existing_relic_clicked.bind(i))
		elif p is ItemInstance:
			var data = RelicManager.get_relic_data(p.item_id)
			# ★ v4.5：已精炼加 ★ 前缀
			var prefix : String = "★ " if GameState.is_relic_refined(p.item_id) else ""
			btn.text = prefix + data.get("name", "?")
			btn.pressed.connect(_on_existing_relic_clicked.bind(i))
		elif p is Dictionary and p.has("refine_id"):
			btn.text = "（精炼）"
			btn.disabled = true
		elif p is Dictionary and p.get("type", "") == "aura":
			var aid : String = p.get("aura_id", "")
			btn.text = "✦ " + AuraManager.get_display_name(aid)
			btn.tooltip_text = "光环占用此槽（去 FORGE 的「光环」tab 卸下）"
			btn.disabled = true
		else:
			btn.text = "空"
			btn.pressed.connect(_on_existing_relic_clicked.bind(i))

		existing_container.add_child(btn)


func _on_existing_relic_clicked(slot_idx: int):
	print("替换被动槽 ", slot_idx, " -> ", _selected_candidate)

	var target = GameState.get_passives()[slot_idx]
	if target is Dictionary and (target.has("refine_id") or target.get("type", "") == "aura"):
		return

	var inst = ItemInstance.new()
	inst.item_id = _selected_candidate
	inst.count = 1

	GameState.set_passive_at_slot(slot_idx, inst)
	RelicManager.unlock_relic(_selected_candidate)

	relic_selected.emit(_selected_candidate)
	queue_free()


func _confirm_selection(relic_id: String):
	var inst = ItemInstance.new()
	inst.item_id = relic_id
	inst.count = 1
	var success = GameState.add_relic_to_passive_slot(inst)
	if success:
		RelicManager.unlock_relic(relic_id)
		print("获得遗物: ", relic_id)
	else:
		print("被动槽异常，未获得: ", relic_id)
	relic_selected.emit(relic_id)
	queue_free()


func _on_cancel_pressed():
	print("放弃遗物选择")
	relic_selected.emit("")
	queue_free()
