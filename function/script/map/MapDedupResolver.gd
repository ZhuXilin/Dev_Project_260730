@tool
extends MapNodeResolver
class_name MapDedupResolver

## 现行规则：整天去重（每种类型一天最多一次），保留固定节点与问号保底入口。
## 权重只改变"挑谁"，不改变拓扑与去重约束。
func resolve_types(
	day_layout: MapLayoutDay,
	rng: RandomNumberGenerator,
	weight_provider: MapWeightProvider,
	base_ctx: Dictionary = {}
) -> Array:
	var resolved: Array = []
	resolved.resize(day_layout.nodes.size())
	var used_types: Dictionary = {}

	# 1) 固定节点先占位
	for i in range(day_layout.nodes.size()):
		var ln_fixed: MapLayoutNode = day_layout.nodes[i]
		if ln_fixed == null:
			resolved[i] = int(MapNode.NodeType.NORMAL)
			continue
		if ln_fixed.random_pool.is_empty():
			resolved[i] = int(ln_fixed.node_type)
			used_types[int(ln_fixed.node_type)] = true

	# 2) 随机节点按候选池大小排序（池小的先定，降低冲突概率）
	var random_indices: Array = []
	for i in range(day_layout.nodes.size()):
		var ln: MapLayoutNode = day_layout.nodes[i]
		if ln != null and not ln.random_pool.is_empty():
			random_indices.append(i)
	random_indices.sort_custom(func(a, b):
		var sa: int = day_layout.nodes[a].random_pool.size()
		var sb: int = day_layout.nodes[b].random_pool.size()
		if sa == sb:
			return a < b
		return sa < sb
	)

	# 3) 逐个挑未用类型；类型耗尽则整池回退
	for idx in random_indices:
		var ln: MapLayoutNode = day_layout.nodes[idx]
		var available: Array = []
		for t in ln.random_pool:
			if not used_types.has(int(t)):
				available.append(int(t))
		if available.is_empty():
			available = ln.random_pool.duplicate()
		var ctx: Dictionary = base_ctx.duplicate()
		ctx["layout_node"] = ln
		ctx["layer"] = ln.layer
		ctx["used_types"] = used_types
		var pick: int = _pick_weighted(available, ctx, rng, weight_provider)
		resolved[idx] = pick
		used_types[pick] = true

	return resolved
