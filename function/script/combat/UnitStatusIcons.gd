class_name UnitStatusIcons
extends Node2D

## ★ v7.23：单位头顶状态图标统一管理器。
##   把所有头顶图标（魂火闪电 + 状态图标）的显示/隐藏、颜色、排列集中到一处，
##   数据驱动——后续新增图标只需在 ICON_SPECS 加一项 + 在 _eval_condition 加一条。
##
##   挂在 Unit.tscn 的 AbnormalIcons 节点下，由 Unit 调用 refresh(unit, global_visible)。
##   ★ v7.58：灼烧/冻寒的剩余回合文字标记（焰N/霜N，N=剩余回合）也并入本模块统一显示，
##   Unit.refresh_abnormal_icons 退化为纯转发，显示逻辑全在这一处。

# ---- 布局常量 ----
const ICON_SIZE : float = 6.0          # 每图标边长（与 8bit_soulfire_icon 一致 6×6）
const ICON_GAP : float = 1.0           # 图标间距
const ICON_TOP : float = 3.0           # 图标纵向偏移
const ICON_RIGHT_ANCHOR : float = 3.0  # 最右侧图标（魂火）的左边缘 x
const NUMBER_OFFSET_X : float = 6.0    # 倒数相对魂火图标左边缘的 x 偏移

# ---- 颜色口径 ----
const COLOR_SOULFIRE_READY : Color = Color(0.9098, 0.4902, 0.2667)  # #e87d44 就绪橙
const COLOR_SOULFIRE_IDLE : Color = Color(1, 1, 1, 1)               # 未就绪白
const COLOR_SHELL : Color = Color(0.35, 0.65, 1.0, 1.0)             # 护甲蓝
const COLOR_POISON : Color = Color(0.45, 0.80, 0.30, 1.0)           # 中毒毒绿（与 UIConst 六流派一致）
const COLOR_PALE : Color = Color(0.75, 0.75, 0.75, 1.0)             # 眩晕/隐藏/圣伤/蓄力 浅灰
const COLOR_NUMBER : Color = Color(1, 1, 1, 1)                      # 倒数白

## 图标规格表：id -> {texture, color, order}
##   order 越小越靠左；魂火固定最右（order=99），倒数紧贴其右。
const ICON_SPECS : Dictionary = {
	"stockpile": {"texture": "res://content/images/ui/element/8bit_stockpile_icon.png", "color": COLOR_PALE, "order": 0,
		"hint": "蓄力斩"},
	"hide":      {"texture": "res://content/images/ui/element/8bit_hide_icon.png",      "color": COLOR_PALE, "order": 1,
		"hint": "隐藏"},
	"sword":     {"texture": "res://content/images/ui/element/8bit_sword_icon.png",     "color": COLOR_PALE, "order": 2,
		"hint": "圣伤"},
	"dizz":      {"texture": "res://content/images/ui/element/8bit_dizz_icon.png",      "color": COLOR_PALE, "order": 3,
		"hint": "眩晕"},
	"shell":     {"texture": "res://content/images/ui/element/8bit_shell_icon.png",     "color": COLOR_SHELL, "order": 4,
		"hint": "护甲"},
	"poison":    {"texture": "res://content/images/ui/element/8bit_poison_icon.png",    "color": COLOR_POISON, "order": 5,
		"hint": "中毒"},
	"soulfire":  {"texture": "res://content/images/ui/element/8bit_soulfire_icon.png",  "color": COLOR_SOULFIRE_IDLE, "order": 99,
		"hint": "魂火技能"},
}

var _unit : Node2D = null
var _built : bool = false               # 节点是否已创建（避免重复重建）
var _nodes : Dictionary = {}            # id -> TextureRect
var _number_label : Label = null
var _global_visible : bool = true       # Tab 开关（与血条同开关）
var _soulfire_ready : bool = false
var _soulfire_lack : int = 0

## ★ v7.58：异常持续回合文字标记（灼烧焰N / 冻寒霜N，N=剩余回合）。
##   type -> [文字, 颜色]。中毒走 ICON_SPECS 的绿色图标，不在这里。
const ABNORMAL_TEXT_SPECS : Dictionary = {
	"灼烧": ["焰", Color(0.95, 0.42, 0.18)],
	"冻寒": ["霜", Color(0.45, 0.75, 0.95)],
}
var _abnormal_labels : Dictionary = {}  # type -> Label


func _ready() -> void:
	_build_nodes()


## 创建所有图标节点（代码生成，场景里不需要写死节点）
func _build_nodes() -> void:
	_built = true
	for child in get_children():
		child.queue_free()
	_nodes.clear()
	for id in ICON_SPECS.keys():
		var spec : Dictionary = ICON_SPECS[id]
		var tex : Texture2D = load(str(spec.get("texture", "")))
		if tex == null:
			push_warning("[UnitStatusIcons] 图标加载失败: %s" % spec.get("texture", ""))
			continue
		var rect := TextureRect.new()
		rect.name = "Icon_%s" % id
		rect.texture = tex
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.z_index = 12
		var col : Color = spec.get("color", Color.WHITE)
		rect.modulate = col
		add_child(rect)
		_nodes[id] = rect
	# 倒数标签（v7.49 起不再显示，保留节点避免外部引用失效）
	_number_label = Label.new()
	_number_label.name = "SoulfireNumber"
	_number_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_number_label.z_index = 12
	_number_label.add_theme_font_size_override("font_size", 6)
	_number_label.add_theme_color_override("font_color", COLOR_NUMBER)
	add_child(_number_label)
	# ★ v7.58：异常剩余回合文字标记节点（挂在本节点下，与图标同坐标系，
	#   这样 _build_nodes 的 get_children 清理能覆盖到，避免重复创建）
	_abnormal_labels.clear()
	for t in ABNORMAL_TEXT_SPECS.keys():
		var lb := Label.new()
		lb.name = "Abnormal_%s" % t
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lb.z_index = 11
		lb.add_theme_font_size_override("font_size", 6)
		lb.add_theme_color_override("font_color", Color.WHITE)
		lb.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		lb.add_theme_constant_override("outline_size", 2)
		add_child(lb)
		_abnormal_labels[t] = lb


## 主刷新入口——Unit 的所有状态变化都调这里。
##   unit: 宿主单位；global_visible: Tab开关(与血条同步)。
func refresh(unit: Node2D, global_visible: bool = true) -> void:
	if unit == null or not is_instance_valid(self):
		return
	if not _built:
		_build_nodes()
	_unit = unit
	_global_visible = global_visible

	var alive : bool = _is_alive(unit)
	var is_player : bool = unit.unit_stats != null and unit.unit_stats.team_id == 0
	# ★ v7.34：状态图标（眩晕/护盾/圣伤/隐藏/蓄力）敌我双方都要显示——
	#   飞马俯冲眩晕敌方、敌方被上盾等，玩家都需要在头顶看到状态；
	#   只有魂火倒数（↯N）是我方专属（敌方不持有魂火）。
	var base_show : bool = alive and global_visible

	# ★ v7.49：魂火图标简化——只有技能就绪（魂火够）才显示黄色闪电；
	#   未就绪（魂火不足）时图标和倒数数字一律不显示，无技能同样隐藏（仅我方）。
	var lack : int = SoulFireManager.get_skill_lack(unit)
	var has_skill : bool = lack >= 0
	_soulfire_ready = has_skill and lack == 0
	_soulfire_lack = maxi(0, lack)
	var soulfire_show : bool = base_show and is_player and _soulfire_ready

	# 逐图标求值 + 排列
	var visible_ids : Array[String] = []
	for id in ICON_SPECS.keys():
		var node : TextureRect = _nodes.get(id, null) as TextureRect
		if node == null:
			continue
		var is_shown : bool = false
		if id == "soulfire":
			is_shown = soulfire_show
			node.modulate = COLOR_SOULFIRE_READY if _soulfire_ready else COLOR_SOULFIRE_IDLE
		else:
			is_shown = base_show and _eval_condition(id, unit)
		node.visible = is_shown
		if is_shown:
			visible_ids.append(id)
	# 按 order 从小到大排（魂火 order=99 恒最右）
	visible_ids.sort_custom(func(a, b): return int(ICON_SPECS[a].get("order", 0)) < int(ICON_SPECS[b].get("order", 0)))
	for i in range(visible_ids.size()):
		var node : TextureRect = _nodes[visible_ids[i]] as TextureRect
		# 从右往左：最右为 ICON_RIGHT_ANCHOR，往左每个 - (ICON_SIZE + GAP)
		var x : float = ICON_RIGHT_ANCHOR - float(visible_ids.size() - 1 - i) * (ICON_SIZE + ICON_GAP)
		node.position = Vector2(x, ICON_TOP)

	# ★ v7.49：不再显示魂火倒数数字（未就绪时连闪电一起隐藏）
	if is_instance_valid(_number_label):
		_number_label.visible = false

	# ★ v7.58：异常持续回合文字标记（焰N/霜N，N=剩余回合）——显示逻辑统一在此
	_refresh_abnormal_texts(unit, base_show)


## ★ v7.58：灼烧/冻寒的持续回合文字标记显示（焰N/霜N，N=剩余回合）。
##   与 ICON_SPECS 图标同受 Tab 开关与存活判定控制。
func _refresh_abnormal_texts(unit: Node2D, base_show: bool) -> void:
	var stacks_v : Variant = unit.get("abnormal_stacks")
	var map : Dictionary = stacks_v if stacks_v is Dictionary else {}
	var slot : int = 0
	for t in ABNORMAL_TEXT_SPECS.keys():
		var lb : Label = _abnormal_labels.get(t, null) as Label
		if lb == null or not is_instance_valid(lb):
			continue
		var turns : int = 0
		var e : Variant = map.get(t, null)
		if e is Dictionary:
			turns = int((e as Dictionary).get("turns", 0))
		if turns <= 0 or not base_show:
			lb.visible = false
			continue
		var pair : Array = ABNORMAL_TEXT_SPECS[t]
		lb.text = str(pair[0]) + str(turns)
		lb.add_theme_color_override("font_color", pair[1])
		lb.position = Vector2(slot * 11.0, 0)
		lb.visible = true
		slot += 1


## 单个图标的显示条件——新增图标时在这里加分支即可。
func _eval_condition(id: String, unit: Node2D) -> bool:
	match id:
		"shell":
			return bool(unit.get("shell_guard"))
		"dizz":
			return int(unit.get("stun_rounds")) > 0
		"hide":
			return bool(unit.get("hide_ready"))
		"sword":
			return int(unit.get("holy_wound_rounds")) > 0
		"stockpile":
			return bool(unit.get("stockpile_ready"))
		"poison":
			# 中毒剩余回合 > 0 即显示；敌我单位共用同一套异常字典
			var stacks_v : Variant = unit.get("abnormal_stacks")
			if stacks_v is Dictionary:
				var poison_v : Variant = (stacks_v as Dictionary).get(AbnormalManager.TYPE_POISON, null)
				if poison_v is Dictionary:
					return int((poison_v as Dictionary).get("turns", 0)) > 0
			return false
	return false


func _is_alive(unit: Node2D) -> bool:
	var hp = unit.get("hit_points")
	return hp != null and int(hp) > 0


## Tab 开关：只改开关状态，重刷一次（避免两处逻辑分叉）
func set_global_visible(v: bool) -> void:
	_global_visible = v
	if _unit != null and is_instance_valid(_unit):
		refresh(_unit, v)
