class_name MapSnapshot
extends RefCounted

static func serialize(map_data: MapLevelData) -> Dictionary:
	if not map_data:
		return {}

	var snapshot = {
		"day": map_data.day,
		"map_name": map_data.map_name,
		"root_node_id": map_data.root_node.node_id if map_data.root_node else "",
		"nodes": []
	}

	for node in map_data.nodes:
		var node_dict = {
			"node_id": node.node_id,
			"node_type": node.node_type,
			"hidden_node_type": node.hidden_node_type,
			"position_x": node.position.x,
			"position_y": node.position.y,
			"display_offset_x": node.display_offset_x,
			"display_jitter_x": node.display_jitter.x,
			"display_jitter_y": node.display_jitter.y,
			"layer": node.layer,
			"custom_label": node.custom_label,
			"reward": node.reward,
			"unlock_relics": node.unlock_relics.duplicate(),
			"unlock_units": node.unlock_units.duplicate(),
			"map_data": _serialize_map_data(node.map_data),
			"connected_node_ids": []
		}

		for conn in node.connected_nodes:
			node_dict["connected_node_ids"].append(conn.node_id)

		snapshot["nodes"].append(node_dict)

	return snapshot


static func _serialize_map_data(map_data: MapData) -> Dictionary:
	if not map_data:
		return {}

	var spawn_points_serialized : Array = []
	for sp in map_data.spawn_points:
		spawn_points_serialized.append([int(sp.x), int(sp.y)])

	# ★ v6.58：胜利条件不再随 map_data 存档——加载时从地图场景的 VictoryObjectiveTrigger 读取。
	return {
		"map_name": map_data.map_name,
		"scene_path": map_data.scene.resource_path if map_data.scene else "",
		"map_size_x": int(map_data.map_size.x),
		"map_size_y": int(map_data.map_size.y),
		"node_type": map_data.node_type,
		"spawn_points": spawn_points_serialized,
		"required_unit": map_data.required_unit,
		"unlock_relics": map_data.unlock_relics.duplicate(),
		"unlock_units": map_data.unlock_units.duplicate(),
		"max_waves": int(map_data.max_waves),
		"reinforcement_count": int(map_data.reinforcement_count),
		"reinforcement_pool": map_data.reinforcement_pool.duplicate(),
		"reward_multiplier": float(map_data.reward_multiplier),
		"enemy_hp_multiplier": float(map_data.enemy_hp_multiplier),
		"intensity": int(map_data.intensity),
	}


static func _deserialize_map_data(data: Dictionary) -> MapData:
	if data.is_empty():
		return null

	var map = MapData.new()
	map.map_name = data.get("map_name", "")
	map.map_size = Vector2i(
		int(data.get("map_size_x", MapConst.DEFAULT_MAP_SIZE.x)),
		int(data.get("map_size_y", MapConst.DEFAULT_MAP_SIZE.y))
	)
	map.node_type = data.get("node_type", MapNode.NodeType.NORMAL) as MapNode.NodeType
	map.required_unit = data.get("required_unit", "")

	var spawn_points: Array[Vector2i] = []
	var raw_sp: Array = data.get("spawn_points", [])
	for sp in raw_sp:
		if sp is Array and sp.size() == 2:
			spawn_points.append(Vector2i(int(sp[0]), int(sp[1])))
		elif sp is Vector2i:
			spawn_points.append(sp)
		elif sp is Vector2:
			spawn_points.append(Vector2i(int(sp.x), int(sp.y)))
	map.spawn_points = spawn_points

	var relic_arr : Array[String] = []
	var raw_relics: Array = data.get("unlock_relics", [])
	for rid in raw_relics:
		if rid is String:
			relic_arr.append(rid)
	map.unlock_relics = relic_arr

	var unit_arr : Array[String] = []
	var raw_units: Array = data.get("unlock_units", [])
	for uid in raw_units:
		if uid is String:
			unit_arr.append(uid)
	map.unlock_units = unit_arr

	# ★ v6.58：objective_* 旧存档字段已忽略；胜利条件从下面恢复的 scene 的 trigger 读取
	map.max_waves = maxi(1, int(data.get("max_waves", 1)))
	map.reinforcement_count = maxi(0, int(data.get("reinforcement_count", 0)))
	var raw_pool : Array = data.get("reinforcement_pool", [])
	var pool_arr : Array[String] = []
	for pid in raw_pool:
		if pid is String and (pid as String) != "":
			pool_arr.append(pid)
	map.reinforcement_pool = pool_arr

	map.reward_multiplier = maxf(1.0, float(data.get("reward_multiplier", 1.0)))
	map.enemy_hp_multiplier = maxf(1.0, float(data.get("enemy_hp_multiplier", 1.0)))
	map.intensity = clampi(int(data.get("intensity", 0)), 0, 3)

	var scene_path = data.get("scene_path", "")
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene = load(scene_path) as PackedScene
		if scene:
			map.scene = scene

	return map


static func deserialize(snapshot: Dictionary) -> MapLevelData:
	if snapshot.is_empty():
		return null

	var map_data = MapLevelData.new()
	map_data.day = snapshot.get("day", 1)
	map_data.map_name = snapshot.get("map_name", "")

	var nodes: Array[MapNode] = []
	var node_by_id = {}

	for node_dict_v in snapshot.get("nodes", []):
		var node_dict: Dictionary = node_dict_v
		var node = MapNode.new()
		node.node_id = node_dict.get("node_id", "")
		node.node_type = node_dict.get("node_type", 0) as MapNode.NodeType
		node.hidden_node_type = int(node_dict.get("hidden_node_type", -1))
		node.position = Vector2(
			node_dict.get("position_x", 0),
			node_dict.get("position_y", 0)
		)
		node.layer = node_dict.get("layer", 0)
		node.display_offset_x = float(node_dict.get("display_offset_x", 0.0))
		node.display_jitter = Vector2(
			float(node_dict.get("display_jitter_x", 0.0)),
			float(node_dict.get("display_jitter_y", 0.0))
		)
		node.custom_label = node_dict.get("custom_label", "")
		node.reward = node_dict.get("reward", {})

		var relic_arr: Array[String] = []
		var raw_relics: Array = node_dict.get("unlock_relics", [])
		for rid in raw_relics:
			if rid is String:
				relic_arr.append(rid)
		node.unlock_relics = relic_arr

		var unit_arr: Array[String] = []
		var raw_units: Array = node_dict.get("unlock_units", [])
		for uid in raw_units:
			if uid is String:
				unit_arr.append(uid)
		node.unlock_units = unit_arr

		node.is_visited = false
		node.is_available = false
		node.map_data = _deserialize_map_data(node_dict.get("map_data", {}))

		nodes.append(node)
		node_by_id[node.node_id] = node

	for node_dict_v in snapshot.get("nodes", []):
		var node_dict: Dictionary = node_dict_v
		var node = node_by_id.get(node_dict.get("node_id", ""))
		if not node:
			continue
		var conn_ids: Array = node_dict.get("connected_node_ids", [])
		for conn_id in conn_ids:
			var conn_node = node_by_id.get(conn_id)
			if conn_node and not node.connected_nodes.has(conn_node):
				node.connected_nodes.append(conn_node)

	# ★ 起点兼容：旧存档（加走位功能前）没有 START 节点，恢复时补一个，
	#   连到所有首层节点，保证 MapScene 的主单位有站位起点。
	var has_start : bool = false
	for n in nodes:
		if n.node_type == MapNode.NodeType.START:
			has_start = true
			break
	if not has_start:
		var start_node := MapNode.new()
		start_node.node_type = MapNode.NodeType.START
		start_node.layer = -1
		start_node.custom_label = "起点"
		start_node.is_visited = true
		for n in nodes:
			if n.layer == 0 and not start_node.connected_nodes.has(n):
				start_node.connected_nodes.append(n)
		nodes.append(start_node)

	map_data.nodes = nodes
	map_data.root_node = node_by_id.get(snapshot.get("root_node_id", ""))

	return map_data
