@tool
extends Resource
class_name MapTopologyGenerator

## 规则驱动的拓扑生成器：按 MapTopologyDayRule + RNG 产出 MapLayoutDay。
## 只决定"层数 / 节点数 / 连线 / 候选池 / 解锁标记"，
## 具体类型、强度、波次、奖励由 MapGenerator 按 MapGenRules 装配。

const X_CENTER : float = 200.0
const X_STRIDE : float = 60.0
const Y_START : float = 130.0
const Y_STRIDE : float = 44.0


## 按日规则生成拓扑。rule 为空时返回空布局。
func generate_for_day(day: int, rule: MapTopologyDayRule, rng: RandomNumberGenerator, rules: MapGenRules = null) -> MapLayoutDay:
	var day_layout := MapLayoutDay.new()
	if rule == null:
		push_warning("[MapTopologyGenerator] day=%d 没有拓扑规则" % day)
		return day_layout

	var layers: int = clampi(rule.resolve_layers(rng), 1, 8)
	if layers == 1:
		# 终局日：只放一个 BOSS，layer=0 同时作为 root
		var boss := MapLayoutNode.new()
		boss.node_type = MapNode.NodeType.BOSS
		boss.layer = 0
		boss.position = Vector2(X_CENTER, Y_START)
		boss.unlock_relics = rule.boss_unlock_relics.duplicate()
		day_layout.nodes.append(boss)
		return day_layout

	var counts: Array[int] = []
	counts.append(1)
	for i in range(1, layers - 1):
		counts.append(rule.resolve_middle_count(rng))
	counts.append(1)

	var pool: Array[MapNode.NodeType] = rule.middle_pool.duplicate()
	if pool.is_empty() and rules != null:
		for t_variant in rules.max_per_type.keys():
			var t: int = int(t_variant)
			if t == MapNode.NodeType.START or t == MapNode.NodeType.BOSS:
				continue
			if int(rules.max_per_type[t_variant]) <= 0:
				continue
			pool.append(t as MapNode.NodeType)
	if pool.is_empty():
		pool = [
			MapNode.NodeType.NORMAL,
			MapNode.NodeType.ELITE,
			MapNode.NodeType.TREASURE,
			MapNode.NodeType.QUESTION,
		]

	var nodes: Array[MapLayoutNode] = []
	for layer in range(counts.size()):
		var count: int = counts[layer]
		for i in range(count):
			var ln := MapLayoutNode.new()
			ln.layer = layer
			ln.position = Vector2(
				X_CENTER + (float(i) - float(count - 1) * 0.5) * X_STRIDE,
				Y_START - float(layer) * Y_STRIDE
			)
			if layer == 0:
				ln.node_type = rule.start_node_type
			elif layer == counts.size() - 1:
				ln.node_type = MapNode.NodeType.BOSS
				ln.unlock_relics = rule.boss_unlock_relics.duplicate()
			else:
				ln.node_type = MapNode.NodeType.NORMAL
				ln.random_pool = pool.duplicate()
			nodes.append(ln)

	day_layout.nodes = nodes
	_connect_layers(day_layout, counts, rule, rng)
	return day_layout


func _connect_layers(
	day_layout: MapLayoutDay,
	counts: Array[int],
	rule: MapTopologyDayRule,
	rng: RandomNumberGenerator
) -> void:
	if counts.size() < 2:
		return
	var nodes: Array[MapLayoutNode] = day_layout.nodes
	var offset: int = 0
	for layer in range(counts.size() - 1):
		var cur_count: int = counts[layer]
		var next_count: int = counts[layer + 1]
		var next_start: int = offset + cur_count
		var branch: int = clampi(rule.branch_count, 1, 4)

		var seg_size: int = maxi(1, int(ceil(float(next_count) / float(cur_count))))
		for i in range(cur_count):
			var from_node: MapLayoutNode = nodes[offset + i]
			var center: int = _map_index(i, cur_count, next_count)
			var targets: Array[int] = []
			# ★ 用「相对位置比例」分配父节点的出边，保证同层各节点的出边
			#   按横向顺序排列、不交叉：第 i 个父节点负责下一层的一段连续区间。
			if rule.link_mode == 1 or branch > 1:
				# 单个父节点要覆盖整层时（如起点 1→3），直接均分到所有下层节点，
				# 不留缺口，否则补边会产生跨层斜线。
				if cur_count == 1:
					for t in range(next_count):
						targets.append(t)
				else:
					var seg_start: int = clampi(int(float(i) / float(cur_count) * next_count), 0, next_count - 1)
					# ★ vary_links：区间长度按 seed 在 [1, branch] 间波动，
					#   同一批节点不同 seed 会得到不同分叉组合；补边逻辑保证全覆盖。
					var extend: int = branch
					if rule.vary_links and branch > 1:
						extend = 1 + rng.randi() % branch
					var seg_end: int = mini(seg_start + maxi(seg_size, extend) - 1, next_count - 1)
					for t in range(seg_start, seg_end + 1):
						targets.append(t)
			else:
				targets.append(center)
			for t in targets:
				if not from_node.connects_to.has(next_start + t):
					from_node.connects_to.append(next_start + t)

		# 下层每个节点至少有一个父节点，杜绝死路
		for j in range(next_count):
			var has_parent: bool = false
			for i in range(cur_count):
				if nodes[offset + i].connects_to.has(next_start + j):
					has_parent = true
					break
			if not has_parent:
				var parent_idx: int = clampi(_map_index(j, next_count, cur_count), 0, cur_count - 1)
				var parent: MapLayoutNode = nodes[offset + parent_idx]
				if not parent.connects_to.has(next_start + j):
					parent.connects_to.append(next_start + j)
		offset += cur_count


static func _map_index(index: int, from_count: int, to_count: int) -> int:
	if from_count <= 1:
		return clampi(index, 0, to_count - 1)
	if to_count <= 1:
		return 0
	return clampi(int(round(float(index) / float(from_count - 1) * float(to_count - 1))), 0, to_count - 1)
