extends Node
class_name HighlightManager

var highlight_container : Node2D
var _cells : Dictionary = {}

## ★ v8.x：常驻范围光环格（壁垒/龙威等），独立于 _cells，
##   不被 clear_highlight / show_enemy_preview 清掉；位置变化时整组重画。
var _aura_cells : Dictionary = {}  # cell -> {rect, current_a, target_a, delay, speed}
var _aura_root : Node2D = null
var _aura_last_centers : Array[Vector2i] = []  # 本组各光环中心，用于收缩/展开的延迟扩散

## ★ v7.36：菜单范围格锁定。攻击方式菜单激活期间为 true，
##   此时所有外部 clear_highlight / clear_highlight_split 一律忽略，
##   防止鼠标移动/信息面板刷新等信号把菜单范围格清掉（"跳出一下就消失"）。
##   show_enemy_preview 不受影响——菜单切项靠它内部淡出旧格、画新格。
var range_locked : bool = false

const DELAY_TIME : float = 0.08  
const ANIM_TIME : float = 0.04   

var _last_move_center : Vector2i = Vector2i(-1, -1)
var _last_attack_center : Vector2i = Vector2i(-1, -1)

var _highlight_shader : Shader = null
var _cross_texture : ImageTexture = null

func initialize(container : Node2D):
	highlight_container = container
	_highlight_shader = load("res://content/resource/shader/range_indicator.gdshader")
	# ★ v8.x：范围光环格挂在独立子节点，避免被普通高亮清除波及
	if _aura_root == null or not is_instance_valid(_aura_root):
		_aura_root = Node2D.new()
		_aura_root.name = "AuraRanges"
		# ★ 地图 tilemap 的 z_index=-1，且它在 _ready 后期加载并被 move_child 到最前，
		#   同层(-1)会被后绘制的地砖盖住——必须用 0 才能真正显示在地图之上。
		#   移动格(-1)在最底、范围格(0)、攻击格(0，动态后建压在范围格之上)。
		_aura_root.z_index = 0
		container.add_child(_aura_root)

func _get_cross_texture() -> ImageTexture:
	if _cross_texture: return _cross_texture
	var img = Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(0,0,0,0))
	for i in range(4):
		img.set_pixel(i, i, Color(1, 1, 1, 1))
		img.set_pixel(3-i, i, Color(1, 1, 1, 1))
	_cross_texture = ImageTexture.create_from_image(img)
	return _cross_texture

## ★ v8.x：常驻范围光环格。specs 每项 = {origin: Vector2i, dirs: Array[Vector2i], color: Color, id: String}
##   增量更新 + 与普通高亮一致的收缩/展开动画：
##   - 新格从 alpha=0 淡入，按到中心的距离做延迟（从中心向外展开）
##   - 不再需要的格 target_a=0 淡出，由 _process 收缩后移除
##   - 已存在且仍在范围内的格只更新颜色/中心，不重建（避免闪烁）
func show_aura_ranges(specs: Array):
	if not highlight_container: return
	if _aura_root == null or not is_instance_valid(_aura_root):
		initialize(highlight_container)

	# 1) 汇总本组目标格：cell -> {color, center}
	var wanted : Dictionary = {}
	var centers : Array[Vector2i] = []
	for spec in specs:
		var origin : Vector2i = spec.get("origin", Vector2i(-1,-1))
		if origin.x < 0 or origin.y < 0: continue
		var color : Color = spec.get("color", Color.WHITE)
		var dirs : Array = spec.get("dirs", [])
		centers.append(origin)
		for d in dirs:
			var cell : Vector2i = origin + d
			if not wanted.has(cell):
				wanted[cell] = {"color": color, "center": origin}
	_aura_last_centers = centers

	# 2) 收敛最大距离（用于延迟扩散归一化）
	var max_dist : int = 1
	for cell in wanted:
		var c : Vector2i = wanted[cell]["center"]
		max_dist = maxi(max_dist, absi(cell.x - c.x) + absi(cell.y - c.y))

	# 3) 不在目标内的格 → 淡出收缩；在目标内的格 → 更新/新建并展开
	for cell in _aura_cells.keys():
		if not wanted.has(cell):
			var d_old = _aura_dist_to_centers(cell)
			_aura_cells[cell]["target_a"] = 0.0
			_aura_cells[cell]["delay"] = (1.0 - float(d_old) / float(maxi(1, max_dist))) * DELAY_TIME

	for cell in wanted:
		var info = wanted[cell]
		var center : Vector2i = info["center"]
		var delay_factor : float = float(absi(cell.x - center.x) + absi(cell.y - center.y)) / float(maxi(1, max_dist))
		if _aura_cells.has(cell):
			var data = _aura_cells[cell]
			var mat_old : ShaderMaterial = data["rect"].material as ShaderMaterial
			if mat_old: mat_old.set_shader_parameter("base_color", info["color"])
			# 若之前在收缩，重新展开
			if data["target_a"] == 0.0:
				data["target_a"] = 1.0
				data["delay"] = delay_factor * DELAY_TIME
		else:
			var rect := ColorRect.new()
			rect.size = Vector2(MapConst.CELL_SIZE, MapConst.CELL_SIZE)
			rect.position = Vector2(cell.x * MapConst.CELL_SIZE, cell.y * MapConst.CELL_SIZE)
			rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var mat := ShaderMaterial.new()
			mat.shader = _highlight_shader
			mat.set_shader_parameter("base_color", info["color"])
			rect.material = mat
			_aura_root.add_child(rect)
			rect.modulate.a = 0.0
			_aura_cells[cell] = {
				"rect": rect, "current_a": 0.0, "target_a": 1.0,
				"delay": delay_factor * DELAY_TIME, "speed": 1.0 / ANIM_TIME
			}


func _aura_dist_to_centers(cell: Vector2i) -> int:
	var best : int = 1
	for c in _aura_last_centers:
		best = maxi(best, absi(cell.x - c.x) + absi(cell.y - c.y))
	return best


## ★ v8.x：移动开始时调用——所有范围光环格收缩消失（从外向内淡出），
##   到达目的地后 show_aura_ranges 再展开，表现与其他格子一致。
func collapse_aura_ranges():
	var max_dist : int = 1
	for cell in _aura_cells:
		max_dist = maxi(max_dist, _aura_dist_to_centers(cell))
	for cell in _aura_cells:
		var data = _aura_cells[cell]
		if data["target_a"] == 0.0: continue
		data["target_a"] = 0.0
		data["delay"] = (1.0 - float(_aura_dist_to_centers(cell)) / float(maxi(1, max_dist))) * DELAY_TIME


## 清空常驻范围光环格（战斗结束/换场时调用，立即移除不做动画）
func clear_aura_ranges():
	for cell in _aura_cells.keys():
		var rect = _aura_cells[cell]["rect"]
		if is_instance_valid(rect): rect.queue_free()
	_aura_cells.clear()
	_aura_last_centers.clear()


func clear_highlight(origin_cell: Vector2i = Vector2i(-1, -1)):
	if range_locked: return
	if not highlight_container: return
	var m_center = origin_cell if origin_cell.x >= 0 else _last_move_center
	var a_center = origin_cell if origin_cell.x >= 0 else _last_attack_center
	if m_center.x < 0: m_center = Vector2i.ZERO
	if a_center.x < 0: a_center = Vector2i.ZERO
		
	var max_dist_move = 0
	var max_dist_attack = 0
	for cell in _cells:
		var data = _cells[cell]
		var is_attack = data.get("is_attack", false)
		var center = a_center if is_attack else m_center
		var d = abs(cell.x - center.x) + abs(cell.y - center.y)
		if is_attack: max_dist_attack = maxi(max_dist_attack, d)
		else: max_dist_move = maxi(max_dist_move, d)
		
	for cell in _cells.keys():
		var data = _cells[cell]
		if data["target_a"] == 0.0: continue
		var is_attack = data.get("is_attack", false)
		var center = a_center if is_attack else m_center
		var max_d = max_dist_attack if is_attack else max_dist_move
		var d = abs(cell.x - center.x) + abs(cell.y - center.y)
		data["target_a"] = 0.0
		data["delay"] = (float(max_d - d) / float(maxi(1, max_d))) * DELAY_TIME
		data["speed"] = 1.0 / ANIM_TIME

func clear_highlight_split(move_center: Vector2i, attack_center: Vector2i):
	if range_locked: return
	if not highlight_container: return
	if move_center.x < 0 or move_center.y < 0: move_center = Vector2i.ZERO
	if attack_center.x < 0 or attack_center.y < 0: attack_center = Vector2i.ZERO
	
	var max_dist_move = 0
	var max_dist_attack = 0
	for cell in _cells.keys():
		var data = _cells[cell]
		var is_attack = data.get("is_attack", false)
		var center = attack_center if is_attack else move_center
		var d = abs(cell.x - center.x) + abs(cell.y - center.y)
		if is_attack: max_dist_attack = maxi(max_dist_attack, d)
		else: max_dist_move = maxi(max_dist_move, d)
		
	for cell in _cells.keys():
		var data = _cells[cell]
		if data["target_a"] == 0.0: continue
		var is_attack = data.get("is_attack", false)
		var center = attack_center if is_attack else move_center
		var max_d = max_dist_attack if is_attack else max_dist_move
		var d = abs(cell.x - center.x) + abs(cell.y - center.y)
		data["target_a"] = 0.0
		data["delay"] = (float(max_d - d) / float(maxi(1, max_d))) * DELAY_TIME
		data["speed"] = 1.0 / ANIM_TIME

func show_move_highlight(reachable_dict: Dictionary, color: Color = Color(0, 1, 0, 0.4), z_index: int = -1, clear: bool = true, origin_cell: Vector2i = Vector2i(-1, -1), danger_cells: Dictionary = {}, danger_color: Color = Color.RED):
	if not highlight_container: return
	if origin_cell.x >= 0 and origin_cell.y >= 0:
		_last_move_center = origin_cell
	var safe_origin = _last_move_center
	if safe_origin.x < 0: safe_origin = Vector2i.ZERO
	if clear:
		_fade_out_missing(reachable_dict, safe_origin, false)
	_process_incoming(reachable_dict, color, z_index, safe_origin, false, false, danger_cells, danger_color)

func show_enemy_preview(move_cells: Dictionary, attack_cells: Dictionary, attack_color: Color = Color(0.7, 0.1, 0.2, 0.7), origin_cell: Vector2i = Vector2i(-1, -1), instant: bool = false, danger_cells: Dictionary = {}, danger_color: Color = Color.RED):
	if not highlight_container: return
	if origin_cell.x >= 0 and origin_cell.y >= 0:
		_last_attack_center = origin_cell
	var safe_move = _last_move_center
	if safe_move.x < 0: safe_move = Vector2i.ZERO
	var safe_attack = _last_attack_center
	if safe_attack.x < 0: safe_attack = Vector2i.ZERO
	
	_fade_out_missing(move_cells, safe_move, false)
	_fade_out_missing(attack_cells, safe_attack, true)
	
	# ★ 核心修改：将攻击范围拆分为“纯攻击”和“重叠部分”
	var pure_attack := {}
	var overlap := {}
	for c in attack_cells:
		if move_cells.has(c):
			overlap[c] = true
		else:
			pure_attack[c] = true

	# 1. 画底层的移动范围
	_process_incoming(move_cells, Color(1, 1, 1, 0.3), -1, safe_move, false, instant, danger_cells, danger_color)
	
	# 2. 画纯攻击范围（无法移动到的危险区，使用原有的 attack_color 红色）
	_process_incoming(pure_attack, attack_color, 0, safe_attack, true, instant, danger_cells, danger_color)
	
	# 3. 画重叠范围（既可以走到，又在攻击范围内的格子，使用浅红色警示）
	if not overlap.is_empty():
		var overlap_color = Color(0.9, 0.4, 0.4, 0.7) # 浅红色
		_process_incoming(overlap, overlap_color, 0, safe_attack, true, instant, danger_cells, danger_color)

func _fade_out_missing(target_cells: Dictionary, origin_cell: Vector2i, is_attack_type: bool):
	var max_dist = 0
	for cell in _cells.keys():
		var data = _cells[cell]
		if data.get("is_attack", false) != is_attack_type: continue
		var d = abs(cell.x - origin_cell.x) + abs(cell.y - origin_cell.y)
		max_dist = maxi(max_dist, d)
		
	for cell in _cells.keys():
		var data = _cells[cell]
		if data.get("is_attack", false) != is_attack_type: continue
		if not target_cells.has(cell):
			if data["target_a"] == 0.0: continue
			var d = abs(cell.x - origin_cell.x) + abs(cell.y - origin_cell.y)
			data["target_a"] = 0.0
			data["delay"] = (float(max_dist - d) / float(maxi(1, max_dist))) * DELAY_TIME
			data["speed"] = 1.0 / ANIM_TIME

func _process_incoming(target_cells: Dictionary, color: Color, z_index: int, origin_cell: Vector2i, is_attack_type: bool, instant: bool = false, danger_cells: Dictionary = {}, danger_color: Color = Color.RED):
	var max_dist = 0
	for cell in target_cells:
		var d = abs(cell.x - origin_cell.x) + abs(cell.y - origin_cell.y)
		max_dist = maxi(max_dist, d)

	for cell in target_cells:
		if _cells.has(cell):
			var data = _cells[cell]
			var rect = data["rect"]
			var was_attack = data.get("is_attack", false)
			
			var mat : ShaderMaterial = rect.material
			if mat:
				mat.set_shader_parameter("base_color", color)
				
			rect.z_index = z_index
			data["is_attack"] = is_attack_type
			
			# ★ 动态刷新已存在格子的点（v5.9：改用 visible 切换，不再 queue_free 后重建，
			#   否则同一帧多次重绘会拿到"待删除"节点，红点会闪烁/漏画）
			var existing_cross = rect.get_node_or_null("DangerCross")
			var should_have_cross = danger_cells.has(cell)
			
			if should_have_cross:
				if existing_cross == null:
					var dot = ColorRect.new()
					dot.name = "DangerCross"
					dot.custom_minimum_size = Vector2(2, 2)
					dot.size = Vector2(2, 2)
					dot.position = Vector2(7, 7) # 在 16x16 中居中
					dot.color = danger_color
					dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
					dot.z_index = 10 # 保证在最上层
					rect.add_child(dot)
				else:
					existing_cross.visible = true
					existing_cross.color = danger_color
					existing_cross.z_index = 10
			elif existing_cross != null:
				existing_cross.visible = false
			
			if instant:
				data["current_a"] = 1.0
				data["target_a"] = 1.0
				data["delay"] = 0.0
				rect.modulate.a = 1.0
				continue
			
			if data["target_a"] == 1.0 and was_attack == is_attack_type:
				continue
				
			if was_attack != is_attack_type:
				data["current_a"] = 0.0
				rect.modulate.a = 0.0
				
			var d = abs(cell.x - origin_cell.x) + abs(cell.y - origin_cell.y)
			var delay_factor = float(d) / float(maxi(1, max_dist))
			data["target_a"] = 1.0
			data["delay"] = delay_factor * DELAY_TIME
			data["speed"] = 1.0 / ANIM_TIME
		else:
			var rect = ColorRect.new()
			rect.size = Vector2(MapConst.CELL_SIZE, MapConst.CELL_SIZE)
			rect.position = Vector2(cell.x * MapConst.CELL_SIZE, cell.y * MapConst.CELL_SIZE)
			rect.z_index = z_index
			rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			
			var mat = ShaderMaterial.new()
			mat.shader = _highlight_shader
			mat.set_shader_parameter("base_color", color)
			rect.material = mat
			
			if danger_cells.has(cell):
				var dot = ColorRect.new()
				dot.name = "DangerCross"
				dot.custom_minimum_size = Vector2(2, 2)
				dot.size = Vector2(2, 2)
				dot.position = Vector2(7, 7) # 在 16x16 中居中
				dot.color = danger_color
				dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
				dot.z_index = 10
				rect.add_child(dot)
			
			highlight_container.add_child(rect)
			
			if instant:
				rect.modulate.a = 1.0
				_cells[cell] = {
					"rect": rect, "current_a": 1.0, "target_a": 1.0, "delay": 0.0, "speed": 1.0 / ANIM_TIME, "is_attack": is_attack_type
				}
			else:
				rect.modulate.a = 0.0
				var d = abs(cell.x - origin_cell.x) + abs(cell.y - origin_cell.y)
				var delay_factor = float(d) / float(maxi(1, max_dist))
				_cells[cell] = {
					"rect": rect, "current_a": 0.0, "target_a": 1.0, "delay": delay_factor * DELAY_TIME, "speed": 1.0 / ANIM_TIME, "is_attack": is_attack_type
				}

func _process(delta: float):
	_animate_cells(_cells, delta)
	_animate_cells(_aura_cells, delta)   # ★ v8.x：范围光环格走同一套收缩/展开动画


## 通用格子动画：延迟 → 渐变 alpha → 淡出到 0 时移除节点
func _animate_cells(cells: Dictionary, delta: float):
	var to_remove = []
	for cell in cells:
		var data = cells[cell]
		var rect = data["rect"]
		if not is_instance_valid(rect):
			to_remove.append(cell)
			continue
		var current_a = data["current_a"]
		var target_a = data["target_a"]
		var delay = data["delay"]
		var speed = data["speed"]

		if delay > 0.0:
			data["delay"] = maxf(0.0, delay - delta)
			rect.modulate.a = current_a
			continue

		if current_a != target_a:
			if current_a < target_a:
				current_a = minf(1.0, current_a + delta * speed)
			else:
				current_a = maxf(0.0, current_a - delta * speed)
			data["current_a"] = current_a
			rect.modulate.a = current_a

		if target_a == 0.0 and current_a <= 0.01:
			to_remove.append(cell)

	for c in to_remove:
		if is_instance_valid(cells[c]["rect"]):
			cells[c]["rect"].queue_free()
		cells.erase(c)
