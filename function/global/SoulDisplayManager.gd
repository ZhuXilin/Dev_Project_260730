extends CanvasLayer
## SoulDisplayManager — 全局「魂 / 金币」显示（autoload）
##
## 画面右上角唯一标签，跟随 GameState.soul / GameState.temp_gold 自动刷新。
##
## ★★ v6.72bh：显示判断从「扫描整棵树按固定优先级」改为「资源上下文栈」——
##   只由最后进入树、仍存活的那个「带资源组标记的界面」决定显示。
##   原因：GM 界面速览用 add_child 把面板叠加到当前场景上，底层地图/营地/主菜单
##   仍在树里；旧逻辑把所有组的节点一起判断，结果取决于底层状态，而不是 GM
##   刚调出的面板。改为栈后：面板入栈成栈顶 → 只看面板自己的组；关闭出栈 →
##   自动回到底层界面。无论从 main menu / 存档 / 局内 / 局外启动都一致。
##
## 组约定（写在界面根节点 .tscn 声明行内，或在代码里按模式 add_to_group）：
##   soul_display       显示魂（可见性标记；没有它的界面视为「隐藏整条」）
##   gold_display       在魂前面额外显示「金币：N G」（局内）
##   hide_soul_display  兼容旧标记：视为不带 soul_display（强制隐藏）
##   hide_gold_display  兼容旧标记：视为不带 gold_display（只显魂）
##
## 判定（只看栈顶 ctx）：
##   has_view = ctx 带 soul_display 且不带 hide_soul_display
##   has_gold = has_view 且 ctx 带 gold_display 且不带 hide_gold_display

const GROUP_NAME : StringName = &"soul_display"
const HIDE_GROUP_NAME : StringName = &"hide_soul_display"
const GOLD_GROUP_NAME : StringName = &"gold_display"
const HIDE_GOLD_GROUP_NAME : StringName = &"hide_gold_display"

var _label : Label = null
var _last_soul : int = -1
var _last_gold : int = -1
var _last_has_gold : bool = false
var _last_visible : bool = false
# 金币提供者覆盖（竞技场用独立 arena_gold，不是 GameState.temp_gold）
var _gold_provider : Object = null
var _gold_provider_method : StringName = &""

# 资源上下文栈：带资源组标记的界面，按进入树的顺序；栈顶为当前最顶层界面
var _contexts : Array[Node] = []
# 延迟检查队列：node_added 时还没打组标记的界面（如 ArmorRollUI 在 _ready 里 add_to_group）。
# ★ 用 WeakRef 队列而不是 call_deferred("_check", node)——后者传 Object 会触发
#   "Cannot convert argument 1 from Object to Object"（与 UIButtonManager 同款坑）。
var _pending_check : Array[WeakRef] = []
var _flush_scheduled : bool = false


## 覆盖金币来源。竞技场等使用独立货币的界面在打开时调用：
##   SoulDisplayManager.set_gold_provider(self, "get_arena_gold")
## 关闭时调用 clear_gold_provider() 还原为 GameState.temp_gold。
func set_gold_provider(obj : Object, method : StringName) -> void:
	_gold_provider = obj
	_gold_provider_method = method
	_last_gold = -1


func clear_gold_provider() -> void:
	_gold_provider = null
	_gold_provider_method = &""
	_last_gold = -1


func _ready():
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS

	_label = Label.new()
	_label.name = "SoulLabel"
	_label.text = "魂: 0"
	# Label 新建默认 visible=true，必须显式隐藏；否则首次判定不可见时
	# 因 _last_visible 也是 false 不触发赋值，标签会一直挂在画面上。
	_label.visible = false
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", UIConst.FONT_SIZE_NORMAL)
	_label.add_theme_color_override("font_color", Color(0.94, 0.87, 0.68))
	# 锚定画面右上角：与右边缘留 8px、顶部留 6px
	_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_label.offset_left = -180.0
	_label.offset_top = 6.0
	_label.offset_right = -8.0
	_label.offset_bottom = 20.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_label)

	# 监听界面进树，维护上下文栈
	get_tree().node_added.connect(_on_node_added)
	_scan_existing_contexts()

	_freshness_check()


func _process(_delta: float) -> void:
	_freshness_check()


# ---------- 资源上下文栈 ----------

func _on_node_added(node : Node) -> void:
	if _has_resource_group(node):
		_push_context(node)
	else:
		# 有些界面（如 ArmorRollUI）在 _ready 里才 add_to_group，
		# node_added 触发时标记未就位——塞进 WeakRef 队列，本帧空闲统一复查。
		# 不直接 call_deferred 传 node（Object 转换崩溃）。
		_pending_check.append(weakref(node))
		if not _flush_scheduled:
			_flush_scheduled = true
			call_deferred("_flush_pending")


func _flush_pending() -> void:
	for wr in _pending_check:
		var node : Node = wr.get_ref() as Node
		if node != null and is_instance_valid(node) and _has_resource_group(node):
			_push_context(node)
	_pending_check.clear()
	_flush_scheduled = false


func _scan_existing_contexts() -> void:
	_walk_contexts(get_tree().root)


func _walk_contexts(node : Node) -> void:
	if _has_resource_group(node):
		_push_context(node)
	for child in node.get_children():
		_walk_contexts(child)


func _has_resource_group(node : Node) -> bool:
	return (node.is_in_group(GROUP_NAME)
		or node.is_in_group(HIDE_GROUP_NAME)
		or node.is_in_group(GOLD_GROUP_NAME)
		or node.is_in_group(HIDE_GOLD_GROUP_NAME))


func _push_context(node : Node) -> void:
	if node in _contexts:
		return
	_contexts.append(node)
	node.tree_exiting.connect(_on_context_exiting.bind(node))


func _on_context_exiting(node : Node) -> void:
	var idx : int = _contexts.find(node)
	if idx >= 0:
		_contexts.remove_at(idx)


# ---------- 显示判定 ----------

func _freshness_check() -> void:
	if _label == null:
		return

	# 清理已释放的上下文（保险，避免 tree_exiting 漏触发）
	for i in range(_contexts.size() - 1, -1, -1):
		if not is_instance_valid(_contexts[i]):
			_contexts.remove_at(i)

	# 只认栈顶——最后进入树、仍存活的那个界面
	var ctx : Node = _contexts.back() if not _contexts.is_empty() else null
	var has_view : bool = (ctx != null
		and ctx.is_in_group(GROUP_NAME)
		and not ctx.is_in_group(HIDE_GROUP_NAME))
	var has_gold : bool = (has_view
		and ctx.is_in_group(GOLD_GROUP_NAME)
		and not ctx.is_in_group(HIDE_GOLD_GROUP_NAME))

	if has_view != _last_visible:
		_last_visible = has_view
		_label.visible = has_view

	if not has_view:
		return

	var soul : int = GameState.soul
	var gold : int = GameState.temp_gold
	if _gold_provider != null and is_instance_valid(_gold_provider) and _gold_provider.has_method(_gold_provider_method):
		gold = int(_gold_provider.call(_gold_provider_method))
	if soul != _last_soul or gold != _last_gold or has_gold != _last_has_gold:
		_last_soul = soul
		_last_gold = gold
		_last_has_gold = has_gold
		if has_gold:
			_label.text = "金币：%d G  魂: %d" % [gold, soul]
		else:
			_label.text = "魂: %d" % soul
