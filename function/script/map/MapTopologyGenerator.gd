extends Resource
class_name MapTopologyGenerator

## 拓扑自动生成：按层节点数 + 连线策略产出 MapLayoutDay。
## 只决定"位置/层/连线/random_pool"，节点类型仍由 MapGenerator 在运行时解析。

enum LinkMode { ADJACENT, WIDE }

@export var layer_node_counts: Array[int] = [1, 2, 1]
## 每个节点向下一层连几条边（1=单线，2=分叉）。
@export_range(1, 4, 1) var branch_count: int = 2
@export var link_mode: LinkMode = LinkMode.ADJACENT
@export var x_stride: float = 60.0
@export var y_stride: float = 44.0
@export var start_y: float = 130.0
## 中间层候选池（默认普通/精英/宝箱/魂栈/未知）。
@export var middle_random_pool: Array[MapNode.NodeType] = [
	MapNode.NodeType.NORMAL,
	MapNode.NodeType.ELITE,
	MapNode.NodeType.TREASURE,
	MapNode.NodeType.FORGE,
	MapNode.NodeType.QUESTION,
]


## 生成一天。layer_node_counts[0] 强制 1 个起点，最后一层强制 1 个 BOSS。
func generate(_day: int = 1) -> MapLayoutDay:
	var day_layout := MapLayoutDay.new()
	if layer_node_counts.size() < 2:
		push_warning("[MapTopologyGenerator] 至少需要 2 层（起点 + BOSS）")
		return day_layout

	var counts: Array[int] = []
	counts.append(1)
	for i in range(1, layer_node_counts.size() - 1):
		counts.append(maxi(1, layer_node_counts[i]))
	counts.append(1)
	var max_layer: int = counts.size() - 1

	var nodes: Array[MapLayoutNode] = []
	for layer in range(counts.size()):
		var count: int = counts[layer]
		for i in range(count):
			var ln := MapLayoutNode.new()
			ln.layer = layer
			ln.position = Vector2(
				200.0 + (float(i) - float(count - 1) * 0.5) * x_stride,
				start_y - float(layer) * y_stride
			)
			if layer == 0:
				# 起点：显式普通，不参与随机
				ln.node_type = MapNode.NodeType.NORMAL
			elif layer == max_layer:
				ln.node_type = MapNode.NodeType.BOSS
			else:
				ln.node_type = MapNode.NodeType.NORMAL
				ln.random_pool = middle_random_pool.duplicate()
			nodes.append(ln)

	day_layout.nodes = nodes
	_connect_layers(day_layout, counts)
	return day_layout


func _connect_layers(day_layout: MapLayoutDay, counts: Array[int]) -> void:
	if counts.size() < 2:
		return
	var nodes: Array[MapLayoutNode] = day_layout.nodes
	var offset: int = 0
	for layer in range(counts.size() - 1):
		var cur_count: int = counts[layer]
		var next_count: int = counts[layer + 1]
		var next_start: int = offset + cur_count
		for i in range(cur_count):
			var from_node: MapLayoutNode = nodes[offset + i]
			var center: int = _map_index(i, cur_count, next_count)
			var targets: Array[int] = []
			if link_mode == LinkMode.WIDE or branch_count > 1:
				for k in range(branch_count):
					var span: int = k - floori(float(branch_count) / 2.0)
					var idx: int = clampi(center + span, 0, next_count - 1)
					if not targets.has(idx):
						targets.append(idx)
			else:
				targets.append(center)
			for t in targets:
				if not from_node.connects_to.has(next_start + t):
					from_node.connects_to.append(next_start + t)

		# 保证下一层每个节点至少有一个父节点，避免死节点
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
