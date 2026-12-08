@tool
extends Resource
class_name MapNodeResolver

## 节点逻辑插槽基类：把 layout 节点解析成实际类型数组。
## 换实现即可改变抽图策略（整天去重 / 纯权重 / 按层配额等）。
func resolve_types(
	day_layout: MapLayoutDay,
	rng: RandomNumberGenerator,
	weight_provider: MapWeightProvider,
	base_ctx: Dictionary = {}
) -> Array:
	var resolved: Array = []
	resolved.resize(day_layout.nodes.size())
	for i in range(day_layout.nodes.size()):
		var ln: MapLayoutNode = day_layout.nodes[i]
		if ln == null:
			resolved[i] = int(MapNode.NodeType.NORMAL)
			continue
		if ln.random_pool.is_empty():
			resolved[i] = int(ln.node_type)
			continue
		var ctx: Dictionary = base_ctx.duplicate()
		ctx["layout_node"] = ln
		ctx["layer"] = ln.layer
		resolved[i] = _pick_weighted(ln.random_pool, ctx, rng, weight_provider)
	return resolved


## 加权抽取：权重全为 0 时回退为等权，避免整池不可抽。
func _pick_weighted(
	pool: Array,
	ctx: Dictionary,
	rng: RandomNumberGenerator,
	weight_provider: MapWeightProvider
) -> int:
	if pool.is_empty():
		return int(MapNode.NodeType.NORMAL)
	var weights: Array[float] = []
	weights.resize(pool.size())
	var total: float = 0.0
	for i in range(pool.size()):
		var w: float = 0.0
		if weight_provider != null:
			w = weight_provider.get_weight(int(pool[i]), ctx)
		w = maxf(0.0, w)
		weights[i] = w
		total += w
	if total <= 0.0:
		return int(pool[rng.randi() % pool.size()])
	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for i in range(pool.size()):
		acc += weights[i]
		if roll < acc:
			return int(pool[i])
	return int(pool[pool.size() - 1])
