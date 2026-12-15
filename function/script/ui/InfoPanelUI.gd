extends CanvasLayer
class_name InfoPanelUI

## ============================================================
##  InfoPanelUI — 通用模态信息面板（v8.x）
## ============================================================
##  一句话：需要「暂停游戏 + 摆一张表给玩家看 + 点左/右键继续」的任何场合，都用它。
##
##  首个使用方是单位升级弹窗（layout_id = "level_up"）。
##  之后转职属性变化、献祭增减、结算明细、Boss 战前情报等，只要往
##  content/data/config/ui_panel_layouts.json 里加一条 layout 就能复用同一套场景。
##
##  零硬编码原则：
##    标题 / 副标题格式 / 行序 / 行标签 / 配色 / 遮罩 / 最小宽度 / 行距 /
##    空表文案 / 底部提示 / 哪些键能关闭 / arm 延迟 —— 全部来自布局配置。
##    脚本里只有「读不到配置时的兜底默认值」，没有任何一行是产品文案。
##
##  暂停归属：**本类不碰 get_tree().paused**。
##    由调用方（Battlefield 的升级队列）负责暂停与恢复。
##    原因：连续弹多条时若每条自己恢复暂停，两条之间会漏出一帧让战场偷跑。
##
##  用法：
##    var p := (load(Config.PATHS.INFO_PANEL_UI) as PackedScene).instantiate() as InfoPanelUI
##    p.setup("level_up", {"max_hp": 6.0, "strength": 0.5}, {"subtitle_args": ["剑士", 2, 3]})
##    p.closed.connect(_on_closed)
##    add_child(p)
##
##    setup() 必须在 add_child() 之前（先给数据再入树）；
##    入树后再 setup() 会就地重建内容，同样可用。
## ============================================================

signal closed

## 布局配置文件名（GameConfigManager.FILES 里已登记）
const LAYOUT_FILE : String = "ui_panel_layouts.json"

# ------------------------------------------------------------
#  读不到配置时的兜底值 —— 与配置里的 level_up 保持一致，改配置不会影响这里
# ------------------------------------------------------------
const DEFAULT_LAYER : int = 128
const DEFAULT_DIM_COLOR : Color = Color(0, 0, 0, 0.45)
const DEFAULT_SEPARATOR_COLOR : Color = Color(1, 1, 1, 0.18)
const DEFAULT_MIN_WIDTH : float = 168.0
const DEFAULT_BODY_SEPARATION : int = 3
const DEFAULT_ROW_H_SEPARATION : int = 10
const DEFAULT_ROW_V_SEPARATION : int = 1
## 每行摆几项；1 = 竖排（每项独占一行）
const DEFAULT_ROWS_PER_LINE : int = 1
const DEFAULT_ARM_DELAY : float = 0.12
const DEFAULT_COLORS : Dictionary = {
	"title": Color(1.00, 0.88, 0.35),
	"text":  Color(0.90, 0.92, 0.96),
	"gain":  Color(0.55, 0.95, 0.62),
	"loss":  Color(1.00, 0.55, 0.55),
	"hint":  Color(0.62, 0.64, 0.70),
}
## 未配置 close_on 时允许的关闭动作
const DEFAULT_CLOSE_ON : Array = ["mouse_left", "mouse_right", "esc", "enter", "kp_enter", "space"]
## 小于这个绝对值就当作「没有变化」，不占一行
const EPSILON : float = 0.0001

# ------------------------------------------------------------
#  调用方数据
# ------------------------------------------------------------
var layout_id : String = ""
var values : Dictionary = {}
var overrides : Dictionary = {}

# ------------------------------------------------------------
#  内部状态
# ------------------------------------------------------------
var _layout : Dictionary = {}
var _closed : bool = false
var _armed : bool = false
var _built : bool = false

var _color_text : Color = DEFAULT_COLORS["text"]
var _color_gain : Color = DEFAULT_COLORS["gain"]
var _color_loss : Color = DEFAULT_COLORS["loss"]

@onready var _dim : ColorRect = $Root/Dim
@onready var _center : VBoxContainer = $Root/Center
@onready var _panel : PanelContainer = $Root/Center/Panel
@onready var _body : VBoxContainer = $Root/Center/Panel/Body
@onready var _title : Label = $Root/Center/Panel/Body/Title
@onready var _subtitle : Label = $Root/Center/Panel/Body/Subtitle
@onready var _separator : ColorRect = $Root/Center/Panel/Body/Separator
@onready var _rows : GridContainer = $Root/Center/Panel/Body/Rows
@onready var _empty : Label = $Root/Center/Panel/Body/EmptyText
@onready var _hint : Label = $Root/Center/Panel/Body/Hint


# ============================================================
#  对外入口
# ============================================================
## p_values  : {行 key: 数值}。数值为 float/int 时按增量显示（带正负号与涨跌色）；
##             为字符串时按原样显示。
## p_overrides 支持：
##   "subtitle_args": Array  → 填进布局的 subtitle_format
##   "subtitle": String      → 直接指定副标题，忽略 subtitle_format
##   "title" / "hint": String→ 覆盖布局里的标题 / 底部提示
##   "layer": int            → 覆盖层级
##   "arm_delay": float      → 覆盖可关闭前的静默时长（<=0 表示立即可关）
func setup(p_layout_id: String, p_values: Dictionary, p_overrides: Dictionary = {}) -> void:
	layout_id = p_layout_id
	values = p_values.duplicate(true) if p_values != null else {}
	overrides = p_overrides.duplicate(true) if p_overrides != null else {}
	if _built and is_inside_tree():
		_layout = _load_layout(layout_id)
		_build()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layout = _load_layout(layout_id)
	layer = int(overrides.get("layer", _layout.get("layer", DEFAULT_LAYER)))
	_build()
	_built = true

	var delay : float = float(overrides.get("arm_delay", _layout.get("arm_delay", DEFAULT_ARM_DELAY)))
	if delay <= 0.0:
		_armed = true
	else:
		# process_always = true → 树被暂停期间计时器照样走，否则永远解除不了 arm 状态
		get_tree().create_timer(delay, true, false, true).timeout.connect(
			func() -> void: _armed = true)


# ============================================================
#  构建
# ============================================================
func _build() -> void:
	_apply_style()
	_apply_dimensions()

	_title.text = str(overrides.get("title", _layout.get("title", "")))
	_title.visible = _title.text != ""

	_subtitle.text = _resolve_subtitle()
	_subtitle.visible = _subtitle.text != ""

	# 标题和副标题都没了就别留一条孤零零的分隔线
	_separator.visible = _title.visible or _subtitle.visible

	_populate_rows()

	_hint.text = str(overrides.get("hint", _layout.get("hint", "")))
	_hint.visible = _hint.text != ""


## 配色 / 字号：全部从布局配置取，缺项走 DEFAULT_*
func _apply_style() -> void:
	var pal : Dictionary = _dict_or_empty(_layout.get("colors", {}))
	_color_text = _parse_color(pal.get("text"), DEFAULT_COLORS["text"])
	_color_gain = _parse_color(pal.get("gain"), DEFAULT_COLORS["gain"])
	_color_loss = _parse_color(pal.get("loss"), DEFAULT_COLORS["loss"])
	var hint_c : Color = _parse_color(pal.get("hint"), DEFAULT_COLORS["hint"])
	var title_c : Color = _parse_color(pal.get("title"), DEFAULT_COLORS["title"])

	var fs : Dictionary = _dict_or_empty(_layout.get("font_size", {}))
	var fs_title : int = int(fs.get("title", UIConst.FONT_SIZE_NORMAL))
	var fs_body : int = int(fs.get("body", UIConst.FONT_SIZE_SMALL))

	_title.add_theme_font_size_override("font_size", fs_title)
	_title.add_theme_color_override("font_color", title_c)

	for lb : Label in [_subtitle, _empty, _hint]:
		lb.add_theme_font_size_override("font_size", fs_body)
	_subtitle.add_theme_color_override("font_color", _color_text)
	_empty.add_theme_color_override("font_color", hint_c)
	_hint.add_theme_color_override("font_color", hint_c)

	_separator.color = _parse_color(_layout.get("separator_color"), DEFAULT_SEPARATOR_COLOR)
	_dim.color = _parse_color(_layout.get("dim_color"), DEFAULT_DIM_COLOR)


## 尺寸 / 间距 / 皮肤
func _apply_dimensions() -> void:
	_panel.custom_minimum_size = Vector2(
		float(_layout.get("panel_min_width", DEFAULT_MIN_WIDTH)), 0.0)
	_body.add_theme_constant_override("separation",
		int(_layout.get("body_separation", DEFAULT_BODY_SEPARATION)))
	_rows.add_theme_constant_override("h_separation",
		int(_layout.get("row_h_separation", DEFAULT_ROW_H_SEPARATION)))
	_rows.add_theme_constant_override("v_separation",
		int(_layout.get("row_v_separation", DEFAULT_ROW_V_SEPARATION)))

	# ★ 排列方向：rows_per_line = 每行摆几项（默认 1 = 原来的竖排）。
	#   每项占 2 列（标签 + 数值），所以 GridContainer 的 columns = rows_per_line * 2。
	#   level_up 配成 4 → 8 项最多排两行，面板从「又高又窄」变成「又扁又宽」，不挡战场。
	var per_line : int = maxi(1, int(_layout.get("rows_per_line", DEFAULT_ROWS_PER_LINE)))
	_rows.columns = per_line * 2

	# 垂直位置：center（默认，屏幕正中）/ top（贴顶，留 panel_margin_top 的空隙）
	# 用 VBoxContainer.alignment 控制——不用 CenterContainer，因为 CenterContainer
	# 只能居中，做不到「贴顶但水平居中」。
	var valign : String = str(_layout.get("panel_valign", "center"))
	if valign == "top":
		_center.alignment = BoxContainer.ALIGNMENT_BEGIN
		_center.offset_top = float(_layout.get("panel_margin_top", 0.0))
	else:
		_center.alignment = BoxContainer.ALIGNMENT_CENTER
		_center.offset_top = 0.0

	# 8bit 皮肤走 Config.PATHS 单一真源，不在场景里另存一份
	var sb : StyleBox = load(Config.PATHS.STYLEBOX_8BIT) as StyleBox
	if sb != null:
		_panel.add_theme_stylebox_override("panel", sb)


## 副标题：优先用调用方直给的字符串，否则拿 subtitle_format 套 subtitle_args
func _resolve_subtitle() -> String:
	if overrides.has("subtitle"):
		return str(overrides["subtitle"])
	var fmt : String = str(_layout.get("subtitle_format", ""))
	if fmt == "":
		return ""
	var args_v : Variant = overrides.get("subtitle_args", [])
	if not (args_v is Array) or (args_v as Array).is_empty():
		return ""
	return fmt % (args_v as Array)


## 按布局 rows 的顺序逐行渲染；没在 values 里出现、或数值为 0 的行自动跳过
func _populate_rows() -> void:
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()

	var shown : int = 0
	var specs_v : Variant = _layout.get("rows", [])
	if specs_v is Array:
		for entry in (specs_v as Array):
			var spec : Dictionary = _normalize_row(entry)
			if spec.is_empty():
				continue
			var key : String = str(spec.get("key", ""))
			if key == "" or not values.has(key):
				continue
			var fmt : String = str(spec.get("format", "delta"))
			var txt : String = _fmt_value(values[key], fmt)
			if txt == "":
				continue
			_add_row(str(spec.get("label", key)), txt, _row_color(values[key], fmt))
			shown += 1

	var empty_text : String = str(_layout.get("empty_text", ""))
	_empty.text = empty_text
	_empty.visible = shown == 0 and empty_text != ""


func _add_row(label_text: String, value_text: String, value_color: Color) -> void:
	var name_lb := Label.new()
	name_lb.text = label_text
	name_lb.add_theme_font_size_override("font_size",
		int(_dict_or_empty(_layout.get("font_size", {})).get("body", UIConst.FONT_SIZE_SMALL)))
	name_lb.add_theme_color_override("font_color", _color_text)
	name_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_child(name_lb)

	var val_lb := Label.new()
	val_lb.text = value_text
	val_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lb.add_theme_font_size_override("font_size",
		int(_dict_or_empty(_layout.get("font_size", {})).get("body", UIConst.FONT_SIZE_SMALL)))
	val_lb.add_theme_color_override("font_color", value_color)
	val_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_child(val_lb)


# ============================================================
#  行规格 / 数值格式化
# ============================================================
## 行规格归一：纯字符串 → {key, label=UIConst.ATTR_LABELS[key], format="delta"}
##             对象     → 补全缺省的 label / format
static func _normalize_row(entry: Variant) -> Dictionary:
	if entry is String:
		var k : String = str(entry)
		if k == "":
			return {}
		return {"key": k, "label": _default_label(k), "format": "delta"}
	if entry is Dictionary:
		var d : Dictionary = entry
		var key : String = str(d.get("key", ""))
		if key == "":
			return {}
		var out : Dictionary = d.duplicate(true)
		if not out.has("label"):
			out["label"] = _default_label(key)
		if not out.has("format"):
			out["format"] = "delta"
		return out
	return {}


## 行标签的全局真源：UIConst.ATTR_LABELS
static func _default_label(key: String) -> String:
	return str(UIConst.ATTR_LABELS.get(key, key))


## "delta" → +6 / +0.5，0 视为无变化返回空串；
## "text"/"raw" → 原样转字符串（给非数值行用）
func _fmt_value(v: Variant, fmt: String) -> String:
	if fmt == "text" or fmt == "raw":
		return str(v)
	if not (v is float or v is int):
		return str(v)
	var f : float = float(v)
	if absf(f) < EPSILON:
		return ""
	return fmt_delta(f)


## 增量文本：整数去掉小数点，小数保留一位（如 +0.5 力量）
static func fmt_delta(v: float) -> String:
	var sign_txt : String = "+" if v > 0.0 else ""
	if absf(v - roundf(v)) < EPSILON:
		return "%s%d" % [sign_txt, int(roundf(v))]
	return "%s%.1f" % [sign_txt, v]


## 涨绿跌红（数值行）；文本行统一用正文色
func _row_color(v: Variant, fmt: String) -> Color:
	if fmt == "text" or fmt == "raw" or not (v is float or v is int):
		return _color_text
	return _color_gain if float(v) > 0.0 else _color_loss


# ============================================================
#  配置读取
# ============================================================
static func _load_layout(p_id: String) -> Dictionary:
	# 空 id = 调用方还没 setup()，会走「先入树后给数据」的路径，不算错误
	if p_id == "":
		return {}
	var raw : Variant = GameConfigManager.get_value(LAYOUT_FILE, p_id, {})
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		return raw
	push_warning("[InfoPanelUI] 布局 '%s' 未在 %s 中定义，面板将使用兜底默认值" % [p_id, LAYOUT_FILE])
	return {}


static func _dict_or_empty(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}


static func _parse_color(v: Variant, fallback: Color) -> Color:
	if v is Color:
		return v
	if v is String:
		var s : String = str(v).strip_edges()
		if s != "":
			return Color.from_string(s, fallback)
	return fallback


# ============================================================
#  输入
# ============================================================
func _input(event: InputEvent) -> void:
	if _closed or not _armed:
		return

	var actions : Array = _close_actions()

	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		var act : String = ""
		if mb.button_index == MOUSE_BUTTON_LEFT:
			act = "mouse_left"
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			act = "mouse_right"
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			act = "mouse_middle"
		if act != "" and actions.has(act):
			get_viewport().set_input_as_handled()
			_close()
		return

	# 键鼠双保险：玩家手不用离开键盘
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		var hit : bool = (ke.keycode == KEY_ESCAPE and actions.has("esc")) \
			or (ke.keycode == KEY_ENTER and actions.has("enter")) \
			or (ke.keycode == KEY_KP_ENTER and actions.has("kp_enter")) \
			or (ke.keycode == KEY_SPACE and actions.has("space"))
		if hit:
			get_viewport().set_input_as_handled()
			_close()


func _close_actions() -> Array:
	var raw : Variant = _layout.get("close_on", [])
	if raw is Array and not (raw as Array).is_empty():
		return raw
	return DEFAULT_CLOSE_ON


func _close() -> void:
	if _closed:
		return
	_closed = true
	closed.emit()
	queue_free()
