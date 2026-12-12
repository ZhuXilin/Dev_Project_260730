extends Node

# ============================================================
#  WaveManager — 波次与增援（智能推导版）
# ============================================================

var _type_total_waves : int = 1
var _current_wave : int = 1
var _pending_groups : Array = []          # Array[Array[Unit]]
var _next_wave_delay : int = 0
var _warning_shown : bool = false
var _build_retry : int = 0            # 分组构建时单位尚未注册的重试次数
var _groups_built : bool = false      # 防止 deferred 重试/重复 setup 导致二次分组

var _map_data : MapData = null
var _battlefield : Node2D = null

signal wave_advanced(current_wave: int, total_waves: int)


func setup_for_node(map_data : MapData, battlefield : Node2D = null) -> void:
	reset()
	_map_data = map_data
	_battlefield = battlefield
	if map_data == null:
		return

	# 注意：这里不再直接读取 map_data.max_waves 作为总数
	# 留给 _build_groups 进行动态推导
	_build_retry = 0
	call_deferred("_build_groups")


func reset() -> void:
	_type_total_waves = 1
	_current_wave = 1
	_pending_groups.clear()
	_next_wave_delay = 0
	_warning_shown = false
	_build_retry = 0
	_groups_built = false
	_map_data = null
	_battlefield = null


func get_current_wave() -> int:
	return _current_wave

func get_total_waves() -> int:
	return _type_total_waves

func has_pending_waves() -> bool:
	return not _pending_groups.is_empty()

func is_active() -> bool:
	return _type_total_waves > 1


# ============================================================
#  分组核心算法
# ============================================================
func _build_groups():
	if _groups_built: return
	var enemies : Array = []
	for u in UnitManager.unit_list:
		if not is_instance_valid(u): continue
		if u.unit_stats.team_id != 1: continue
		if u.hit_points <= 0: continue
		enemies.append(u)

	if enemies.is_empty():
		# 导出包里单位注册可能晚于本次 deferred 调用；此时直接放弃会导致
		# _pending_groups 永远为空（后续波次不刷、首波全灭后直接判胜）。
		# 有限帧数内重试，等单位注册完成后再分组。
		if _build_retry < 10:
			_build_retry += 1
			call_deferred("_build_groups")
		return
	_build_retry = 0
	_groups_built = true

	var explicit_map : Dictionary = {}
	for u in enemies:
		var w : int = int(u.get_meta("wave", 1))
		if not explicit_map.has(w):
			explicit_map[w] = []
		explicit_map[w].append(u)

	# ★ 预埋波次（场景里摆的敌人组）只是可用上限；节点实际启用多少波由
	#   MapGenerator 按难度决定并写入 map_data.max_waves。
	#   不再用 max(场景波次, 配置波次) 去硬凑波次，也不再补空组刷随机增援。
	var target_total : int = 1
	if _map_data != null:
		target_total = maxi(1, _map_data.max_waves)

	_build_groups_by_target(explicit_map, target_total)


func _build_groups_by_target(wave_map: Dictionary, target_total: int):
	var sorted_waves : Array = wave_map.keys()
	sorted_waves.sort()

	var groups : Array = []
	for w in sorted_waves:
		groups.append(wave_map[w])

	_current_wave = 1
	_pending_groups.clear()
	_next_wave_delay = 0
	_warning_shown = false

	var preplaced_waves : int = groups.size()

	# ★ Boss 战：场景里的 Boss + 护卫是一场决战的整体，必须开局一起出场。
	#   ba34a76 起把 wave1 的敌人均摊到各波，Boss 锁第 1 波、护卫全甩到第 2 波以后，
	#   导致开场只剩 Boss 一个（用户反馈"其他单位都消失了"）。
	#   这里恢复原口径：预置敌人全部第 1 波出场，后续启用波用空组走增援。
	if _map_data != null and _map_data.node_type == MapNode.NodeType.BOSS:
		_type_total_waves = maxi(1, target_total)
		for gi in range(1, _type_total_waves):
			_pending_groups.append([])
		var boss_wave1_count : int = 0 if groups.is_empty() else (groups[0] as Array).size()
		print("[Wave] Boss 节点：%d 个预置敌人全部第 1 波出场，后续 %d 波走增援" % [
			boss_wave1_count, _type_total_waves - 1])
		wave_advanced.emit(1, _type_total_waves)
		return

	_type_total_waves = maxi(1, mini(preplaced_waves, target_total))

	# ★ 场景敌人全挤在 wave1（没配 wave_idx）但节点启用了多波时，
	#   把已有敌人轮流均摊到启用波次；不再造空组、也不随机增援。
	if preplaced_waves == 1 and target_total > 1:
		var all_units : Array = (groups[0] as Array).duplicate()
		if all_units.size() >= target_total:
			var split : Array = []
			for wi in range(target_total):
				split.append([])
			# ★ Boss 固定锁定第 1 波：均摊前先挑出来，避免 Boss 被甩到后续波次
			#   导致开场只剩杂兵（"Boss 对话后消失"）。
			var rest : Array = []
			for u in all_units:
				if _is_boss_unit(u):
					(split[0] as Array).append(u)
					u.set_meta("wave", 1)
				else:
					rest.append(u)
			# 第 1 波已被 Boss 占用，其余敌人从第 2 波开始均摊，避免末尾空组刷随机增援
			var rest_waves : int = maxi(1, target_total - 1)
			for i in range(rest.size()):
				var gi : int = 1 + (i % rest_waves)
				(split[gi] as Array).append(rest[i])
			groups = split
			var counts : Array = []
			for g in split: counts.append((g as Array).size())
			print("[Wave] 场景敌人未分波，按启用波次均摊到 %d 波：各波 %s 个" % [
				target_total, str(counts)])

	_type_total_waves = mini(groups.size(), target_total)

	# ★ 兜底：场景本身预埋了多波、Boss 却摆在第 2 波以后时，把它抽回第 1 组。
	#   与上面的均摊锁定幂等——均摊阶段已锁第 1 波时这里不做任何事。
	_lock_boss_to_first_group(groups)

	# 隐藏第 2 波及以后的所有待激活单位（只收录启用波次内的组）
	for gi in range(1, _type_total_waves):
		var g : Array = groups[gi]
		for u in g:
			if not is_instance_valid(u): continue
			_hide_unit(u)
		_pending_groups.append(g)

	# ★ 预埋波次多于启用波次：多余组永久禁用，不进入待命队列、不计入胜负统计。
	for gi in range(_type_total_waves, groups.size()):
		_disable_group(groups[gi])

	print("[Wave] 预埋 %d 波，节点启用 %d 波，待命 %d 组，禁用 %d 组" % [
		preplaced_waves, _type_total_waves, _pending_groups.size(),
		maxi(0, groups.size() - _type_total_waves)])
	wave_advanced.emit(1, _type_total_waves)


func _hide_unit(u: Unit):
	u.visible = false
	u.process_mode = Node.PROCESS_MODE_DISABLED
	u.can_act_this_turn = false
	u.remaining_move = 0
	u.hit_points = u.unit_stats.max_hp
	if u is CollisionObject2D:
		(u as CollisionObject2D).set_collision_layer_value(1, false)


## 预埋但本节点未启用的波次：隐藏并打标，胜负统计与格子占用都不再考虑它们。
func _disable_group(g: Array) -> void:
	for u in g:
		if not is_instance_valid(u): continue
		u.set_meta("wave_disabled", true)
		_hide_unit(u)


func _is_boss_unit(u) -> bool:
	if not is_instance_valid(u) or u.unit_stats == null:
		return false
	return bool(u.unit_stats.is_boss)


## 把所有 Boss 从第 2 波及以后抽回第 1 组，保证开场就能看到 Boss。
## 从后往前删，避免 remove_at 造成索引错位。
func _lock_boss_to_first_group(groups: Array) -> void:
	if groups.is_empty():
		return
	var first : Array = groups[0]
	for gi in range(1, groups.size()):
		var g : Array = groups[gi]
		for i in range(g.size() - 1, -1, -1):
			var u = g[i]
			if not _is_boss_unit(u):
				continue
			(g as Array).remove_at(i)
			first.append(u)
			u.set_meta("wave", 1)
			# 原本在第 2 波以后的 Boss 已被生成器隐藏，抽回第 1 波要恢复出场
			_show_unit(u)


func _show_unit(u: Unit):
	if not is_instance_valid(u):
		return

	# 先强制重置所有状态，保证出场后绝对可见
	u.visible = true
	u.process_mode = Node.PROCESS_MODE_INHERIT
	u.hit_points = u.unit_stats.max_hp
	
	# 冲突推挤逻辑
	var conflicting : Unit = null
	for other in UnitManager.unit_list:
		if not is_instance_valid(other): continue
		if other == u: continue
		if other.grid_cell == u.grid_cell and other.hit_points > 0:
			conflicting = other
			break

	if conflicting != null:
		var new_cell : Vector2i = UnitManager.find_nearest_empty_cell(u.grid_cell)
		if new_cell != Vector2i(-1, -1):
			u.grid_cell = new_cell
			if _battlefield != null and _battlefield.has_method("grid_to_world"):
				u.position = _battlefield.grid_to_world(new_cell)
		# 如果找不到空位，也不再强制 hit_points=0，避免直接“消失”

	u.can_act_this_turn = true
	u.has_moved = false
	u.has_attacked = false
	u.has_acted = false
	u.remaining_move = u.get_total_move_range()
	u.set_gray(false)
	
	if u is CollisionObject2D:
		(u as CollisionObject2D).set_collision_layer_value(1, true)


# ============================================================
#  回合结束钩子（触发下一波）
# ============================================================
# 替换此函数
func on_player_turn_end() -> void:
	# ★ 已废弃：由 TurnManager.check_victory() 实时触发，不再在这里做波次判断
	pass


# ★ 新增：立即激活下一波
func activate_next_wave_immediately():
	if _pending_groups.is_empty():
		return
	
	while not _pending_groups.is_empty():
		var next_group : Array = _pending_groups.pop_front()
		_current_wave += 1

		var activated : Array = []
		for u in next_group:
			if not is_instance_valid(u): continue
			_show_unit(u)
			activated.append(u)

		if activated.is_empty():
			print("[Wave] 第 %d 波触发动态增援（空组）" % _current_wave)
			var spawn_count : int = 3
			_spawn_reinforcements(spawn_count)
			
			var spawned_check = false
			for u in UnitManager.unit_list:
				if is_instance_valid(u) and u.unit_stats.team_id == 1 and u.visible and u.hit_points > 0:
					spawned_check = true
					break
					
			if spawned_check:
				_warning_shown = false
				_next_wave_delay = 0
				wave_advanced.emit(_current_wave, _type_total_waves)
				return
			else:
				continue # 增援失败，尝试继续激活下一组
				
		_warning_shown = false
		_next_wave_delay = 0
		wave_advanced.emit(_current_wave, _type_total_waves)

		if _map_data != null and _map_data.reinforcement_count > 0:
			_spawn_reinforcements(_map_data.reinforcement_count)
		return


func _activate_next_wave():
	while not _pending_groups.is_empty():
		var next_group : Array = _pending_groups.pop_front()
		_current_wave += 1

		var activated : Array = []
		for u in next_group:
			if not is_instance_valid(u): continue
			if u.hit_points <= 0: continue
			_show_unit(u)
			activated.append(u)

		if activated.is_empty():
			# ★ 核心：空组意味着这是由地图配置触发的“动态增援波”
			print("[Wave] 第 %d 波触发动态增援（空组）" % _current_wave)
			var spawn_count : int = 3 # 这里可以根据难度或天数配置
			_spawn_reinforcements(spawn_count)
			
			# 检查是否真的生成了
			var spawned_check = false
			for u in UnitManager.unit_list:
				if is_instance_valid(u) and u.unit_stats.team_id == 1 and u.visible and u.hit_points > 0:
					spawned_check = true
					break
					
			if spawned_check:
				_warning_shown = false
				_next_wave_delay = 0
				wave_advanced.emit(_current_wave, _type_total_waves)
				return
			else:
				continue # 增援失败（可能是没位置），继续下一组

		_warning_shown = false
		_next_wave_delay = 0
		wave_advanced.emit(_current_wave, _type_total_waves)

		if _map_data != null and _map_data.reinforcement_count > 0:
			_spawn_reinforcements(_map_data.reinforcement_count)
		return

	_warning_shown = false
	_next_wave_delay = 0


# ============================================================
#  增援生成（供空组和额外增援调用）
# ============================================================
func _spawn_reinforcements(count : int):
	if count <= 0: return
	if _battlefield == null or not is_instance_valid(_battlefield): return
	if not ("grid_to_world" in _battlefield): return

	var pool : Array = _map_data.reinforcement_pool.duplicate() if _map_data else []
	if pool.is_empty():
		for u in UnitManager.unit_list:
			if not is_instance_valid(u): continue
			if u.unit_stats.team_id != 1: continue
			var tn : String = u.unit_stats.unit_name
			if tn != "" and not (tn in pool):
				pool.append(tn)
	if pool.is_empty():
		pool.append("axeman")

	var spawn_cells : Array = _find_edge_spawn_cells(count)
	if spawn_cells.is_empty():
		return

	var unit_path : String = Config.PATHS.UNIT_SCENE
	if not ResourceLoader.exists(unit_path): return
	var unit_scene = load(unit_path)
	if unit_scene == null: return

	var node_type : int = _map_data.node_type if _map_data else MapNode.NodeType.NORMAL
	var intensity : int = int(_map_data.intensity) if _map_data else 0
	var level : int = UnitSpawner.get_enemy_level(node_type, false, GameState.current_day, intensity)

	for i in range(mini(count, spawn_cells.size())):
		var cell : Vector2i = spawn_cells[i]
		var tname : String = pool.pick_random()
		var stats : UnitData = UnitDataManager.create_unit_data(tname)
		stats.team_id = 1
		UnitSpawner.apply_enemy_level_growth(stats, level)

		var unit = unit_scene.instantiate()
		unit.setup_unit(stats, cell)
		unit.set_meta("wave", _current_wave)
		_battlefield.add_child(unit)
		unit.position = _battlefield.grid_to_world(cell)
		UnitManager.register_unit(unit)


func _find_edge_spawn_cells(count : int) -> Array:
	var result : Array = []
	if not TerrainManager:
		return result
	var sz : Vector2i = TerrainManager.grid_size
	if sz.x <= 0 or sz.y <= 0:
		return result

	var candidates : Array = []
	for x in range(sz.x):
		for y in range(sz.y):
			var is_edge : bool = (x == 0 or x == sz.x - 1 or y == 0 or y == sz.y - 1)
			if not is_edge: continue
			var cell : Vector2i = Vector2i(x, y)
			if UnitManager.is_cell_occupied_including_hidden(cell): continue
			var terrain : int = TerrainManager.get_terrain(cell)
			if not TerrainManager.TERRAIN_DATA[terrain]["passable"]: continue
			if terrain == TerrainManager.TerrainType.IMPASSABLE_ALL: continue
			candidates.append(cell)

	if candidates.is_empty():
		return result
	candidates.shuffle()
	for i in range(mini(count, candidates.size())):
		result.append(candidates[i])
	return result
