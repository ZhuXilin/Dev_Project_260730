extends Button
class_name MapNodeButton

@export var map_node: MapNode
var map_scene_ref: CanvasLayer

var _icon_rect: TextureRect = null
# ★ 点击后锁定 hover：走位/战斗期间鼠标停在节点上，不应再触发放大
var _click_locked: bool = false

func setup(node_data: MapNode, map_scene: CanvasLayer, override_pos: Vector2 = Vector2.INF):
	# ★ 刷新（_update_buttons）时不要清掉点击锁：单位开始走位后该节点不应再响应 hover 放大。
	#   只有首次绑定场景时才初始化锁状态。
	var first_setup : bool = (map_scene_ref == null)
	map_node = node_data
	map_scene_ref = map_scene
	if first_setup:
		_click_locked = false
	
	text = ""
	# ★ 起点相当于已经经过：不接收任何鼠标事件，鼠标悬停无效。
	disabled = node_data.node_type == MapNode.NodeType.START
	
	size = MapConst.MAP_NODE_SIZE
	var pos : Vector2 = override_pos if override_pos != Vector2.INF else node_data.position
	position = pos - size / 2
	
	var empty_sb := StyleBoxEmpty.new()
	add_theme_stylebox_override("normal", empty_sb)
	add_theme_stylebox_override("pressed", empty_sb)
	add_theme_stylebox_override("hover", empty_sb)
	add_theme_stylebox_override("disabled", empty_sb)
	add_theme_stylebox_override("focus", empty_sb)

	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP

	if pressed.is_connected(_on_clicked): pressed.disconnect(_on_clicked)
	pressed.connect(_on_clicked)
	if mouse_entered.is_connected(_on_hover_enter): mouse_entered.disconnect(_on_hover_enter)
	if mouse_exited.is_connected(_on_hover_exit): mouse_exited.disconnect(_on_hover_exit)
	mouse_entered.connect(_on_hover_enter)
	mouse_exited.connect(_on_hover_exit)

	_ensure_icon()
	_update_icon_visual(node_data)
	_add_objective_badge(node_data)

func _ensure_icon():
	if _icon_rect == null or not is_instance_valid(_icon_rect):
		_icon_rect = TextureRect.new()
		_icon_rect.name = "IconRect"
		# ★ 核心：尺寸稍微放大2像素，给外描边留空间
		_icon_rect.size = MapConst.MAP_NODE_SIZE + Vector2(2, 2)
		_icon_rect.position = Vector2(-1, -1) # 居中
		_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_rect.pivot_offset = _icon_rect.size / 2.0
		
		var mat := ShaderMaterial.new()
		mat.shader = load("res://content/resource/shader/pixel_outline.gdshader")
		_icon_rect.material = mat
		
		add_child(_icon_rect)

func _update_icon_visual(node: MapNode):
	# ★ v5.18：问号节点在地图上始终显示问号图标，不用 hidden_node_type 剧透真实类型。
	# hidden_node_type 在生成期就被 roll 出（服务于保底/地图数据分配/点击结算），
	# 若把它传给 get_node_texture，问号会直接显示成真实类型，玩家永远看不到问号。
	var hidden_for_icon : int = node.hidden_node_type
	if node.node_type == MapNode.NodeType.QUESTION:
		hidden_for_icon = -1
	var tex = MapConst.get_node_texture(node.node_type, hidden_for_icon)
	if tex:
		_icon_rect.texture = tex
	else:
		var img := Image.create(int(MapConst.MAP_NODE_SIZE.x), int(MapConst.MAP_NODE_SIZE.y), false, Image.FORMAT_RGBA8)
		img.fill(Color.MAGENTA)
		_icon_rect.texture = ImageTexture.create_from_image(img)
	
	_icon_rect.visible = true
	_icon_rect.scale = Vector2.ONE
	_icon_rect.modulate = Color.WHITE # 绝不变灰！

	var mat : ShaderMaterial = _icon_rect.material
	# ★ 核心：不改变图标颜色，只改变描边颜色
	# ★ 起点相当于已经走过：固定灰色描边，和已访问节点一致（不随状态刷新变化）
	if node.node_type == MapNode.NodeType.START:
		mat.set_shader_parameter("outline_color", Color(0.5, 0.5, 0.5, 1.0))
	elif node.is_visited or node.is_passed:
		mat.set_shader_parameter("outline_color", Color(0.5, 0.5, 0.5, 1.0)) # 已访问，深灰半透明
	elif not node.is_available:
		mat.set_shader_parameter("outline_color", Color(1.0, 1.0, 1.0, 1.0)) # 不可用，暗灰
	else:
		# ★ 与"通往可进入节点的连线"共用同一橙色（MapConst.MAP_AVAILABLE_COLOR），避免两处硬编码
		mat.set_shader_parameter("outline_color", MapConst.MAP_AVAILABLE_COLOR) # 可用，橙色

func _on_clicked():
	if map_node.node_type == MapNode.NodeType.START:
		return
	if map_node.is_visited or map_node.is_passed or not map_node.is_available:
		return
	# ★ 点击后立即锁定 hover 放大：走位/战斗期间鼠标仍停在节点上，不该继续放大。
	_click_locked = true
	if _icon_rect:
		_icon_rect.scale = Vector2.ONE # ★ 放大/还原改为瞬间，不要 tween 过渡
	if map_scene_ref and map_scene_ref.has_method("on_node_selected"):
		map_scene_ref.on_node_selected(map_node)

func _on_hover_enter():
	# ★ 起点 / 已点击过的节点 / 走位或战斗期间：都不响应 hover 放大（鼠标停留时保持常态）
	#   走位期间由 MapScene 的全局锁统一封锁所有节点，避免鼠标还能激活其它节点放大。
	var global_locked : bool = false
	if map_scene_ref != null and map_scene_ref.has_method("is_node_hover_locked"):
		global_locked = map_scene_ref.is_node_hover_locked()
	var is_start : bool = map_node.node_type == MapNode.NodeType.START
	var is_done : bool = map_node.is_visited or map_node.is_passed
	if _click_locked or global_locked or is_start or is_done:
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		# 立刻收回可能残留的放大状态（例如点击瞬间正在放大的节点）
		if _icon_rect and _icon_rect.scale != Vector2.ONE:
			_icon_rect.scale = Vector2.ONE
			_update_icon_visual(map_node)
		return
	if map_node.is_available:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		# ★ 不抬 z_index：角色精灵靠绘制顺序（move_child 到末尾）压在节点之上。
		#   抬 z 会让放大的节点图标盖住地图上的主单位。节点间距足够，放大 1.15 倍不会叠到邻居。
		# ★ 放大瞬间完成，不要 tween 过渡（原 0.1s 显得拖沓）
		_icon_rect.scale = Vector2(1.15, 1.15)
	else:
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		
	if map_scene_ref and map_scene_ref.has_method("show_node_info"):
		map_scene_ref.show_node_info(map_node)

func _on_hover_exit():
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	z_index = 0
	# ★ 还原也为瞬间，与 hover 放大一致
	if _icon_rect:
		_icon_rect.scale = Vector2.ONE
	_update_icon_visual(map_node)
	
	if map_scene_ref and map_scene_ref.has_method("hide_node_info"):
		map_scene_ref.hide_node_info()

# （保留原本的 _add_objective_badge 等，但偏移位置稍微调一下）
func _add_objective_badge(node: MapNode):
	var existing = get_node_or_null("ObjectiveBadge")
	if existing: existing.queue_free()
	if node == null or node.node_type == MapNode.NodeType.QUESTION: return
	if node.map_data == null: return
	var parts : Array = []
	var int_text : String = _intensity_badge_text(node.map_data.intensity)
	if int_text != "": parts.append(int_text)
	var obj_text : String = _objective_badge_text(node.objective_type)
	if obj_text != "": parts.append(obj_text)
	if node.map_data.max_waves > 1:
		if node.map_data.reinforcement_count > 0: parts.append("波%d+援%d" % [node.map_data.max_waves, node.map_data.reinforcement_count])
		else: parts.append("波%d" % node.map_data.max_waves)
	if node.map_data.reward_multiplier > 1.0: parts.append("×%.1f" % node.map_data.reward_multiplier)
	if parts.is_empty(): return
	var badge := Label.new()
	badge.name = "ObjectiveBadge"
	badge.text = "·".join(parts)
	badge.add_theme_font_size_override("font_size", 6)
	badge.add_theme_color_override("font_color", Color.WHITE)
	badge.add_theme_color_override("font_outline_color", Color.BLACK)
	badge.add_theme_constant_override("outline_size", 2)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.anchor_left = 0.0
	badge.anchor_right = 1.0
	badge.anchor_top = 1.0
	badge.anchor_bottom = 1.0
	badge.offset_top = 2
	badge.offset_bottom = 12
	badge.offset_left = -10
	badge.offset_right = 10
	add_child(badge)

func _objective_badge_text(t: int) -> String:
	match t:
		MapData.ObjectiveType.CAPTURE: return "占"
		MapData.ObjectiveType.FLAG: return "旗"
		MapData.ObjectiveType.ASSAULT: return "突"
		_: return ""

func _intensity_badge_text(intensity: int) -> String:
	match intensity:
		1: return "I"
		2: return "II"
		3: return "III"
		_: return ""
