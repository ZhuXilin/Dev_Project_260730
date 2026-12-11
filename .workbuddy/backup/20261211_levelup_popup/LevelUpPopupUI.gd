extends CanvasLayer
class_name LevelUpPopupUI

## ============================================================
##  LevelUpPopupUI — 单位升级弹窗（v8.x）
## ============================================================
##  目的：升级时把「这一级到底涨了什么」明确摆给玩家看，而不是只丢一个 LV 跳字
##        让玩家自己回去翻面板。取消 modifier 系数后，攻击力变化不再直观，
##        所以增量必须显式列出（含「攻击」这一行派生值）。
##
##  行为：玩家左键或右键（含 ESC/回车/空格）关闭，关闭后 emit closed 并自释放。
##        process_mode = ALWAYS，保证整棵树被暂停期间自身仍能收到输入与计时。
##
##  暂停由谁管：**由 Battlefield 的升级队列统一管**，本类不碰 get_tree().paused。
##        原因：连续升级时若每条弹窗自己恢复暂停，两条之间会出现一帧「假恢复」，
##        战场 _process 会趁机往前跑（回合推进、AI 出手），导致状态错乱。
##        队列在还有下一条时保持暂停、清零时才恢复，天然没有这个空窗。
##
##  样式：复用 8bit 风格面板皮肤（与 DialogueUI / ConfirmUI 同一套），
##        居中显示 + 半透明遮罩，视觉上明确是「必须先处理」的模态框。
##
##  创建方式：由 Battlefield 按队列 new() 出来，不要放进 .tscn 常驻。
## ============================================================

signal closed

const COLOR_TITLE : Color = Color(1.00, 0.88, 0.35)
const COLOR_TEXT : Color = Color(0.90, 0.92, 0.96)
const COLOR_GAIN : Color = Color(0.55, 0.95, 0.62)
const COLOR_LOSS : Color = Color(1.00, 0.55, 0.55)
const COLOR_HINT : Color = Color(0.62, 0.64, 0.70)

## 增量行的显示顺序与中文标签。顺序即「玩家关心程度」：先看血量和攻击，再看四维。
const ROW_SPECS : Array = [
	{"key": "max_hp",             "label": "生命"},
	{"key": "attack",             "label": "攻击"},
	{"key": "strength",           "label": "力量"},
	{"key": "dexterity",          "label": "敏捷"},
	{"key": "intelligence",       "label": "智力"},
	{"key": "faith",              "label": "信仰"},
	{"key": "move_range",         "label": "移动"},
	{"key": "attack_range_bonus", "label": "射程"},
]

## 弹窗出现到可关闭之间留一点空档：防止触发击杀的那次点击顺带把弹窗关掉。
const ARM_DELAY : float = 0.12

var unit_name : String = ""
var new_level : int = 1
var deltas : Dictionary = {}

var _closed : bool = false
var _armed : bool = false


func setup(p_unit_name: String, p_new_level: int, p_deltas: Dictionary) -> void:
	unit_name = p_unit_name
	new_level = p_new_level
	deltas = p_deltas.duplicate()


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	# process_always = true → 暂停期间计时器照样走，否则永远解除不了 arm 状态
	get_tree().create_timer(ARM_DELAY, true, false, true).timeout.connect(
		func() -> void: _armed = true)


# ============================================================
#  构建 UI
# ============================================================
func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	# 半透明遮罩：让玩家一眼看出战场被冻结、必须先处理这个框
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)

	# CenterContainer 负责居中；PanelContainer 会把子节点最小尺寸 + 皮肤 content_margin
	# 合成自身尺寸——普通 Panel 不会自动长高，写 Panel 会让 VBox 被压成 0 高度。
	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "Panel"
	var sb = load(Config.PATHS.STYLEBOX_8BIT)
	if sb:
		panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(168, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.add_theme_constant_override("separation", 3)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)

	# —— 标题 ——
	var title := Label.new()
	title.text = "等级提升"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_NORMAL)
	title.add_theme_color_override("font_color", COLOR_TITLE)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(title)

	# —— 单位名 + 等级变化 ——
	var sub := Label.new()
	sub.text = "%s   Lv.%d → Lv.%d" % [unit_name, maxi(1, new_level - 1), new_level]
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	sub.add_theme_color_override("font_color", COLOR_TEXT)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sub)

	# —— 分隔线 ——
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.18)
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(line)

	# —— 增量列表：两列网格（左标签 / 右数值），每行一条，一目了然 ——
	var grid := GridContainer.new()
	grid.name = "Deltas"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 1)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(grid)

	var rows : int = 0
	for spec in ROW_SPECS:
		var key : String = str(spec["key"])
		if not deltas.has(key):
			continue
		var v : float = float(deltas[key])
		if absf(v) < 0.0001:
			continue
		rows += 1

		var name_lb := Label.new()
		name_lb.text = str(spec["label"])
		name_lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
		name_lb.add_theme_color_override("font_color", COLOR_TEXT)
		name_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(name_lb)

		var val_lb := Label.new()
		val_lb.text = _fmt_delta(v)
		val_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val_lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
		val_lb.add_theme_color_override("font_color", COLOR_GAIN if v > 0.0 else COLOR_LOSS)
		val_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(val_lb)

	# 极端情况：这一级没有任何数值变化，也别开天窗
	if rows == 0:
		var none_lb := Label.new()
		none_lb.text = "（本级无数值变化）"
		none_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none_lb.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
		none_lb.add_theme_color_override("font_color", COLOR_HINT)
		none_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(none_lb)

	# —— 底部提示 ——
	var hint := Label.new()
	hint.text = "左键 / 右键  继续"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_SMALL)
	hint.add_theme_color_override("font_color", COLOR_HINT)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(hint)


## 增量文本：整数去掉小数点，小数保留一位（如 +0.5 力量）
static func _fmt_delta(v: float) -> String:
	var sign_txt : String = "+" if v > 0.0 else ""
	if absf(v - roundf(v)) < 0.0001:
		return "%s%d" % [sign_txt, int(roundf(v))]
	return "%s%.1f" % [sign_txt, v]


# ============================================================
#  输入
# ============================================================
func _input(event: InputEvent) -> void:
	if _closed or not _armed:
		return

	# 左键 / 右键都算「继续」——用户明确要求两种键都能关掉，不区分确认/取消
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			get_viewport().set_input_as_handled()
			_close()
		return

	# 键鼠双保险：ESC / 回车 / 空格 也能继续（玩家手不用离开键盘）
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_ESCAPE or ke.keycode == KEY_ENTER \
				or ke.keycode == KEY_KP_ENTER or ke.keycode == KEY_SPACE:
			get_viewport().set_input_as_handled()
			_close()


func _close() -> void:
	if _closed:
		return
	_closed = true
	closed.emit()
	queue_free()
