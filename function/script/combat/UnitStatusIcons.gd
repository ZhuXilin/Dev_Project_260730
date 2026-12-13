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
## ★ 源图标纹理已扩为 8×8：本体 6×6 居中，四周各留 1px 透明给描边。
##   这样 1 texel = 1 逻辑像素（窗体 2× 放大后 2 物理像素），描边有独立像素空间，
##   不会挤占本体、也不会在非整数倍缩放下贴着本体边缘抖动。
const ICON_SIZE : float = 8.0          # 绘制区边长（8×8 纹理，1:1 显示）
const ICON_GAP : float = 1.0           # 图标间距
const ICON_TOP : float = 4.0           # 图标纵向偏移（原 6，整体上移 2px）
## 图标组中心的局部 x：配合 Unit.tscn 里 AbnormalIcons.position.x = -6，
## 组中心落在全局 x=0，即单位图片的中线（竖向居中）。与单个图标宽度无关。
const ICON_GROUP_CENTER_X : float = 6.0
const NUMBER_OFFSET_X : float = 6.0    # 倒数相对魂火图标左边缘的 x 偏移
## ★ 复用现成的 replace_color.gdshader：本体白像素替换成图标色，描边独立走外描边。
const ICON_SHADER_PATH : String = "res://content/resource/shader/replace_color.gdshader"

# ---- 配置驱动（v7.62）----
## 图标/颜色全部从 content/data/config/status_icons.json 读取，
## 可在 GameDataEditor→数值编辑→状态图标 页手工编辑，保存后运行时刷新。
const STATUS_ICONS_CONFIG_PATH : String = "res://content/data/config/status_icons.json"

static var _config_loaded : bool = false
static var _colors : Dictionary = {}
static var ICON_SPECS : Dictionary = {}
static var ABNORMAL_TEXT_SPECS : Dictionary = {}
## ★ v7.98：异常显示名（取自配置 abnormal_texts），与头顶文字开关无关，供信息面板使用
static var _status_display_names : Dictionary = {}

static var COLOR_SOULFIRE_READY : Color = Color(0.9098, 0.4902, 0.2667)
static var COLOR_SOULFIRE_IDLE : Color = Color(1, 1, 1, 1)
static var COLOR_SHELL : Color = Color(0.35, 0.65, 1.0, 1.0)
static var COLOR_POISON : Color = Color(0.45, 0.80, 0.30, 1.0)
static var COLOR_PALE : Color = Color(0.75, 0.75, 0.75, 1.0)
static var COLOR_NUMBER : Color = Color(1, 1, 1, 1)
static var COLOR_CYAN : Color = Color(0.20, 0.85, 0.90, 1.0)
static var COLOR_PURPLE : Color = Color(0.65, 0.40, 0.90, 1.0)
static var COLOR_RED_BURN : Color = Color(0.95, 0.25, 0.20, 1.0)
static var COLOR_FROST : Color = Color(0.45, 0.75, 0.95, 1.0)


## 从 JSON 加载图标/颜色配置。每次 refresh 检查一次（开销极小），
## 这样编辑器保存后无需重启即可生效。
static func ensure_config_loaded() -> void:
	if _config_loaded:
		return
	_config_loaded = true
	if not FileAccess.file_exists(STATUS_ICONS_CONFIG_PATH):
		push_warning("状态图标配置缺失：%s，使用代码内默认色" % STATUS_ICONS_CONFIG_PATH)
		_fallback_specs()
		return
	var f : FileAccess = FileAccess.open(STATUS_ICONS_CONFIG_PATH, FileAccess.READ)
	if f == null:
		_fallback_specs()
		return
	var parsed : Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		_fallback_specs()
		return
	var cfg : Dictionary = parsed as Dictionary
	var colors : Dictionary = cfg.get("colors", {})
	_colors = colors
	COLOR_SOULFIRE_READY = _color_of(colors, "soulfire_ready", COLOR_SOULFIRE_READY)
	COLOR_SOULFIRE_IDLE = _color_of(colors, "soulfire_idle", COLOR_SOULFIRE_IDLE)
	COLOR_SHELL = _color_of(colors, "shell", COLOR_SHELL)
	COLOR_POISON = _color_of(colors, "poison", COLOR_POISON)
	COLOR_PALE = _color_of(colors, "pale", COLOR_PALE)
	COLOR_NUMBER = _color_of(colors, "number", COLOR_NUMBER)
	COLOR_CYAN = _color_of(colors, "cyan", COLOR_CYAN)
	COLOR_PURPLE = _color_of(colors, "purple", COLOR_PURPLE)
	COLOR_RED_BURN = _color_of(colors, "burn_red", COLOR_RED_BURN)
	COLOR_FROST = _color_of(colors, "frost_blue", COLOR_FROST)
	# 图标规格：color 字段是颜色 key，转成 Color
	var icons_raw : Dictionary = cfg.get("icons", {})
	ICON_SPECS.clear()
	for id in icons_raw.keys():
		var spec : Dictionary = (icons_raw[id] as Dictionary).duplicate()
		var ckey : String = str(spec.get("color", "pale"))
		spec["color"] = _color_of(colors, ckey, COLOR_PALE)
		ICON_SPECS[str(id)] = spec
	if ICON_SPECS.is_empty():
		_fallback_specs()
	# ★ v7.97：异常剩余回合文字标记（焰N/伤N 等）——由配置开关控制。
	#   默认关闭：玩家反馈这类文字（如 boss 头顶"灼1/伤1"）干扰视觉，异常状态已有图标表达。
	#   需要恢复时在 status_icons.json 设 show_abnormal_texts=true 并填 abnormal_texts。
	ABNORMAL_TEXT_SPECS.clear()
	# ★ v7.98：显示名无条件读取（信息面板用），与头顶文字开关无关
	var texts_raw : Dictionary = cfg.get("abnormal_texts", {})
	_status_display_names.clear()
	for t in texts_raw.keys():
		var td : Dictionary = texts_raw[t] as Dictionary
		_status_display_names[str(t)] = str(td.get("text", ""))
	var show_abnormal_texts : bool = bool(cfg.get("show_abnormal_texts", false))
	if show_abnormal_texts:
		for t in texts_raw.keys():
			var td2 : Dictionary = texts_raw[t] as Dictionary
			ABNORMAL_TEXT_SPECS[str(t)] = [str(td2.get("text", "")), _color_of(colors, str(td2.get("color", "pale")), COLOR_PALE)]


static func _color_of(colors: Dictionary, key: String, fallback: Color) -> Color:
	var v : Variant = colors.get(key, null)
	if v != null:
		return Color(str(v))
	# ★ v8.x：colors 里没有该 key 时回落到 Palette（palette.mechanics / palette.schools），
	#   这样机制色只在 status_icons.json → palette 一处维护，图标配置直接写中文机制名即可，
	#   不必在 colors 里再抄一份色值（避免两处漂移）。
	if Palette.has_color(key):
		return Palette.lookup(key)
	return fallback


## ★ v8.x：取属性升降图标的配色（供常驻范围光环格复用，保证颜色同源）。
##   alpha 默认 0.25（v8.x 从 0.5 再减半——常驻范围格太抢眼，压到攻击格的一半）。
static func get_attr_range_color(color_key: String, alpha: float = 0.25) -> Color:
	ensure_config_loaded()
	var c : Color = _color_of(_colors, color_key, COLOR_PALE)
	c.a = alpha
	return c


## 兜底色：palette 里有该 key 就用 palette，否则用常量（配置文件损坏时仍可读）。
static func _pal_or(key: String, fallback: Color) -> Color:
	return Palette.lookup(key) if Palette.has_color(key) else fallback


static func _fallback_specs() -> void:
	if not ICON_SPECS.is_empty():
		return
	ICON_SPECS = {
		"stockpile": {"texture": "res://content/images/ui/statusicon/status_stockpile_icon.png", "color": _pal_or("蓄力", COLOR_PALE), "order": 0, "hint": "蓄力斩"},
		"hide": {"texture": "res://content/images/ui/statusicon/status_hide_icon.png", "color": _pal_or("隐藏", COLOR_PALE), "order": 1, "hint": "隐藏"},
		"dizz": {"texture": "res://content/images/ui/statusicon/status_dizz_icon.png", "color": _pal_or("眩晕", COLOR_PALE), "order": 2, "hint": "眩晕"},
		"shell": {"texture": "res://content/images/ui/statusicon/status_shell_icon.png", "color": _pal_or("护甲", COLOR_SHELL), "order": 3, "hint": "护甲"},
		"slow": {"texture": "res://content/images/ui/statusicon/status_slow_icon.png", "color": _pal_or("减速", COLOR_PALE), "order": 4, "hint": "减速"},
		"frost": {"texture": "res://content/images/ui/statusicon/status_frost_icon.png", "color": COLOR_FROST, "order": 5, "hint": "冻寒"},
		"poison": {"texture": "res://content/images/ui/statusicon/status_poison_icon.png", "color": COLOR_POISON, "order": 6, "hint": "中毒"},
		"no_heal": {"texture": "res://content/images/ui/statusicon/status_unheal_icon.png", "color": _pal_or("禁疗", COLOR_PURPLE), "order": 7, "hint": "禁疗"},
		"vulnerable": {"texture": "res://content/images/ui/statusicon/status_unshell_icon.png", "color": _pal_or("易伤", COLOR_PALE), "order": 8, "hint": "易伤（受伤×1.3+减伤减半）"},
		"burn": {"texture": "res://content/images/ui/statusicon/status_burn_icon.png", "color": COLOR_RED_BURN, "order": 9, "hint": "灼烧"},
		"bleed": {"texture": "res://content/images/ui/statusicon/status_blooding_icon.png", "color": _pal_or("流血", COLOR_PALE), "order": 10, "hint": "出血（累积满瞬掉 15% 最大生命）"},
		"death_blight": {"texture": "res://content/images/ui/statusicon/status_dying_icon.png", "color": _pal_or("死亡枯萎", COLOR_PALE), "order": 11, "hint": "死亡枯萎（累积满即死）"},
		"soulfire": {"texture": "res://content/images/ui/statusicon/status_soulfire_icon.png", "color": COLOR_SOULFIRE_IDLE, "order": 99, "hint": "魂火技能"},
	}

var _unit : Node2D = null
var _built : bool = false               # 节点是否已创建（避免重复重建）
var _nodes : Dictionary = {}            # id -> TextureRect
var _number_label : Label = null
var _global_visible : bool = true       # Tab 开关（与血条同开关）
var _soulfire_ready : bool = false
var _soulfire_lack : int = 0

## ★ v7.62：异常持续回合文字标记（焰N/霜N/伤N，N=剩余回合）已从 status_icons.json 读取。
##   中毒走 ICON_SPECS 的绿色图标；易伤/减速是独立状态，读取路径不同，见 _refresh_abnormal_texts。
var _abnormal_labels : Dictionary = {}  # type -> Label


func _ready() -> void:
	ensure_config_loaded()
	_build_nodes()


## 创建所有图标节点（代码生成，场景里不需要写死节点）
func _build_nodes() -> void:
	_built = true
	for child in get_children():
		child.queue_free()
	_nodes.clear()
	var icon_shader : Shader = load(ICON_SHADER_PATH) as Shader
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
		rect.size = Vector2(ICON_SIZE, ICON_SIZE)
		var col : Color = spec.get("color", Color.WHITE)
		if icon_shader != null:
			# 复用 replace_color.gdshader：白色本体 → 图标色，外加 1px 白色外描边。
			# 染色与描边都在 shader 内完成，modulate 必须保持纯白，避免二次染色盖掉描边。
			rect.modulate = Color.WHITE
			var mat := ShaderMaterial.new()
			mat.shader = icon_shader
			mat.set_shader_parameter("target_color_1", Color.WHITE)   # 源图纯白
			mat.set_shader_parameter("assign_color_1", col)          # 替换成图标色
			mat.set_shader_parameter("tolerance", 0.15)
			mat.set_shader_parameter("outline_enabled", true)
			mat.set_shader_parameter("outline_color", Color.WHITE)   # 描边纯白
			mat.set_shader_parameter("outline_width", 1.0)
			mat.set_shader_parameter("outline_direction", 0)         # 只外描边，不盖本体
			mat.set_shader_parameter("outline_pixel_snap", true)     # ★ 像素对齐描边：吸附整数像素中心、4 邻域，杜绝描边参差
			rect.material = mat
		else:
			# shader 缺失时退回旧行为（无描边）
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
	# ★ v7.34：状态图标（眩晕/护盾/易伤/隐藏/蓄力/减速/冻寒/中毒/灼烧）敌我双方都要显示——
	#   敌方被上盾/眩晕等，玩家都需要在头顶看到状态；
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
			var sf_col : Color = COLOR_SOULFIRE_READY if _soulfire_ready else COLOR_SOULFIRE_IDLE
			var sf_mat : Material = node.material
			if sf_mat is ShaderMaterial:
				# 染色走 replace_color 的 assign_color_1，modulate 保持白色
				(sf_mat as ShaderMaterial).set_shader_parameter("assign_color_1", sf_col)
			else:
				node.modulate = sf_col
		else:
			is_shown = base_show and _eval_condition(id, unit)
		node.visible = is_shown
		if is_shown:
			visible_ids.append(id)
	# 按 order 从小到大排（魂火 order=99 恒最右）
	visible_ids.sort_custom(func(a, b): return int(ICON_SPECS[a].get("order", 0)) < int(ICON_SPECS[b].get("order", 0)))
	# ★ 整体按当前可见图标数量居中：整组中心固定在 ICON_GROUP_CENTER_X（对齐单位中线），
	#   左右各按半个组宽展开，不再让状态图标一律堆在魂火闪电左侧。
	var cnt : int = visible_ids.size()
	var group_w : float = float(cnt) * ICON_SIZE + float(maxi(0, cnt - 1)) * ICON_GAP
	var start_x : float = ICON_GROUP_CENTER_X - group_w * 0.5
	for i in range(cnt):
		var node : TextureRect = _nodes[visible_ids[i]] as TextureRect
		var x : float = start_x + float(i) * (ICON_SIZE + ICON_GAP)
		# ★ 像素游戏：图标位置吸附整数像素。偶数个图标时 start_x 会落在 .5，
		#   导致纹理采样落在像素边界、描边参差——这里统一 round 到整数。
		node.position = Vector2(float(roundi(x)), float(roundi(ICON_TOP)))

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
		if str(t) == "易伤":
			# ★ v7.60：易伤是独立状态，剩余回合走统一查询（含动态绑定源取最长）
			turns = StatusManager.value(unit, StatusManager.VULNERABLE)
		else:
			var e : Variant = map.get(t, null)
			if e is Dictionary:
				turns = int((e as Dictionary).get("turns", 0))
		if turns <= 0 or not base_show:
			lb.visible = false
			continue
		var pair : Array = ABNORMAL_TEXT_SPECS[t]
		lb.text = str(pair[0]) + str(turns)
		lb.add_theme_color_override("font_color", pair[1])
		lb.position = Vector2(slot * 11.0, 1) # 与 ICON_TOP(4) 保持原来的相对关系（图标上移 2px 同步）
		lb.visible = true
		slot += 1


## 读单位身上某类异常的累积值（不依赖 Unit 静态类型，避免 Node2D→Unit 强转）。
static func _buildup_of(unit: Node2D, type: String) -> int:
	var bv : Variant = unit.get("status_buildup")
	if bv is Dictionary:
		return int((bv as Dictionary).get(type, 0))
	return 0


## 单个图标的显示条件——新增图标时在这里加分支即可。
func _eval_condition(id: String, unit: Node2D) -> bool:
	match id:
		"shell":
			return bool(unit.get("shell_guard"))
		"dizz":
			return int(unit.get("stun_rounds")) > 0
		"hide":
			return bool(unit.get("hide_ready"))
		"stockpile":
			return bool(unit.get("stockpile_ready"))
		"slow":
			return StatusManager.has(unit, StatusManager.SLOW)
		"frost":
			var fmap : Variant = unit.get("abnormal_stacks")
			if fmap is Dictionary:
				var fv : Variant = (fmap as Dictionary).get(AbnormalManager.TYPE_FROST, null)
				if fv is Dictionary:
					return int((fv as Dictionary).get("turns", 0)) > 0
			return false
		"poison":
			# 中毒剩余回合 > 0 即显示；敌我单位共用同一套异常字典
			var stacks_v : Variant = unit.get("abnormal_stacks")
			if stacks_v is Dictionary:
				var poison_v : Variant = (stacks_v as Dictionary).get(AbnormalManager.TYPE_POISON, null)
				if poison_v is Dictionary:
					return int((poison_v as Dictionary).get("turns", 0)) > 0
			return false
		"no_heal":
			return StatusManager.has(unit, StatusManager.NO_HEAL)
		"vulnerable":
			return StatusManager.has(unit, StatusManager.VULNERABLE)
		# ★ v8.x：出血/死亡枯萎是「累积满即触发」的瞬时效果（出血瞬掉 15% 最大生命、
		#   死亡枯萎即死），没有持久状态字段可读，因此图标跟随累积值：
		#   只要还在累积中（>0）就显示，作为「即将触发」的预警。
		"bleed":
			return _buildup_of(unit, StatusBuildupManager.TYPE_BLEED) > 0
		"death_blight":
			return _buildup_of(unit, StatusBuildupManager.TYPE_DEATH_BLIGHT) > 0
		"burn":
			var bmap : Variant = unit.get("abnormal_stacks")
			if bmap is Dictionary:
				var bv : Variant = (bmap as Dictionary).get(AbnormalManager.TYPE_BURN, null)
				if bv is Dictionary:
					return int((bv as Dictionary).get("turns", 0)) > 0
			return false
		# ★ v7.99：属性升降箭头——读 StatusManager 的标记状态（技能/词条显式激活）
		"atk_up":   return StatusManager.has(unit, StatusManager.STAT_ATK_UP)
		"atk_down": return StatusManager.has(unit, StatusManager.STAT_ATK_DOWN)
		"mag_up":   return StatusManager.has(unit, StatusManager.STAT_MAG_UP)
		"mag_down": return StatusManager.has(unit, StatusManager.STAT_MAG_DOWN)
		"pdef_up":  return StatusManager.has(unit, StatusManager.STAT_PDEF_UP)
		"pdef_down":return StatusManager.has(unit, StatusManager.STAT_PDEF_DOWN)
		"mdef_up":  return StatusManager.has(unit, StatusManager.STAT_MDEF_UP)
		"mdef_down":return StatusManager.has(unit, StatusManager.STAT_MDEF_DOWN)
		"faith_up": return StatusManager.has(unit, StatusManager.STAT_FAITH_UP)
		"faith_down":return StatusManager.has(unit, StatusManager.STAT_FAITH_DOWN)
		"agi_up":   return StatusManager.has(unit, StatusManager.STAT_AGI_UP)
		"agi_down": return StatusManager.has(unit, StatusManager.STAT_AGI_DOWN)
		"hp_up":    return StatusManager.has(unit, StatusManager.STAT_HP_UP)
		"hp_down":  return StatusManager.has(unit, StatusManager.STAT_HP_DOWN)
	return false


## ★ v7.98：收集单位当前所有【负面异常】及剩余回合，供单位信息面板显示。
##   头顶文字标记已关闭（show_abnormal_texts=false），信息集中到面板。
##   返回 [{name:String, turns:int}, ...]，按固定顺序、只含 turns>0。
static func collect_active_statuses(unit: Node2D) -> Array:
	var result : Array = []
	if unit == null or not is_instance_valid(unit):
		return result
	# 显示名优先取配置的 abnormal_texts（如 灼烧→"焰"、易伤→"伤"），取不到用中文全称
	ensure_config_loaded()
	var names : Dictionary = _status_display_names.duplicate()
	var default_names : Dictionary = {
		"灼烧": "灼烧", "冻寒": "冻寒", "中毒": "中毒",
		"眩晕": "眩晕", "减速": "减速", "禁疗": "禁疗", "易伤": "易伤",
	}
	for k in default_names.keys():
		if not names.has(k) or str(names[k]) == "":
			names[k] = str(default_names[k])

	# 异常堆叠类（灼烧/冻寒/中毒）：turns 存 abnormal_stacks[type].turns
	var stacks_v : Variant = unit.get("abnormal_stacks")
	var stacks : Dictionary = stacks_v if stacks_v is Dictionary else {}
	var stack_types : Array = [AbnormalManager.TYPE_BURN, AbnormalManager.TYPE_FROST, AbnormalManager.TYPE_POISON]
	for t in stack_types:
		var e : Variant = stacks.get(t, null)
		if e is Dictionary:
			var turns : int = int((e as Dictionary).get("turns", 0))
			if turns > 0:
				result.append({"name": str(names.get(t, t)), "turns": turns})

	# StatusManager 类：眩晕/减速/禁疗/易伤（动态绑定源取最长）
	var sm_pairs : Array = [
		[StatusManager.STUN, "眩晕"],
		[StatusManager.SLOW, "减速"],
		[StatusManager.NO_HEAL, "禁疗"],
		[StatusManager.VULNERABLE, "易伤"],
	]
	for pair in sm_pairs:
		var sid : String = str(pair[0])
		var cn : String = str(pair[1])
		var turns : int = StatusManager.value(unit, sid)
		if turns > 0:
			result.append({"name": str(names.get(cn, cn)), "turns": turns})
	return result


func _is_alive(unit: Node2D) -> bool:
	var hp = unit.get("hit_points")
	return hp != null and int(hp) > 0


## Tab 开关：只改开关状态，重刷一次（避免两处逻辑分叉）
func set_global_visible(v: bool) -> void:
	_global_visible = v
	if _unit != null and is_instance_valid(_unit):
		refresh(_unit, v)
