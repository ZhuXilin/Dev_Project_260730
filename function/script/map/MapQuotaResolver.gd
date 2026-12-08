@tool
extends MapNodeResolver
class_name MapQuotaResolver

## L2：按 MapGenRules 的配额/保底解析节点类型。
## rules 优先从 base_ctx 取（由 MapGenerator 注入），未注入时用本资源上挂的 rules。
@export var rules: MapGenRules

func resolve_types(
	day_layout: MapLayoutDay,
	rng: RandomNumberGenerator,
	weight_provider: MapWeightProvider,
	base_ctx: Dictionary = {}
) -> Array:
	var active_rules: MapGenRules = base_ctx.get("rules", null) as MapGenRules
	if active_rules == null:
		active_rules = rules
	if active_rules == null:
		# 没配规则时退回整天去重，避免无法抽图
		var fallback := MapDedupResolver.new()
		return fallback.resolve_types(day_layout, rng, weight_provider, base_ctx)

	var resolved: Array = []
	resolved.resize(day_layout.nodes.size())
	var used_count: Dictionary = {}

	# 1) 固定节点先占位
	for i in range(day_layout.nodes.size()):
		var ln_fixed: MapLayoutNode = day_layout.nodes[i]
		if ln_fixed == null:
			resolved[i] = int(MapNode.NodeType.NORMAL)
			continue
		if ln_fixed.random_pool.is_empty():
			var t: int = int(ln_fixed.node_type)
			resolved[i] = t
			used_count[t] = int(used_count.get(t, 0)) + 1

	# 2) min_per_type 保底：按层从低到高挑候选节点占位
	var assignable: Array = []
	for i in range(day_layout.nodes.size()):
		var ln: MapLayoutNode = day_layout.nodes[i]
		if ln != null and not ln.random_pool.is_empty():
			assignable.append(i)
	assignable.sort_custom(func(a, b):
		var la: int = day_layout.nodes[a].layer
		var lb: int = day_layout.nodes[b].layer
		if la == lb:
			return a < b
		return la < lb
	)
	for t_variant in active_rules.min_per_type.keys():
		var need_type: int = int(t_variant)
		var target: int = active_rules.min_count_for(need_type)
		for idx in assignable:
			if int(used_count.get(need_type, 0)) >= target:
				break
			if resolved[idx] != null:
				continue
			var ln: MapLayoutNode = day_layout.nodes[idx]
			if not ln.random_pool.has(need_type):
				continue
			if need_type == MapNode.NodeType.ELITE and ln.layer < active_rules.elite_min_layer:
				continue
			resolved[idx] = need_type
			used_count[need_type] = int(used_count.get(need_type, 0)) + 1

	# 3) 剩余随机节点按池大小排序后逐个解析
	var random_indices: Array = []
	for idx in assignable:
		if resolved[idx] == null:
			random_indices.append(idx)
	random_indices.sort_custom(func(a, b):
		var sa: int = day_layout.nodes[a].random_pool.size()
		var sb: int = day_layout.nodes[b].random_pool.size()
		if sa == sb:
			return a < b
		return sa < sb
	)

	var last_elite_idx: int = -1
	for idx in random_indices:
		var ln: MapLayoutNode = day_layout.nodes[idx]
		var available: Array = []
		for t_variant in ln.random_pool:
			var t: int = int(t_variant)
			if int(used_count.get(t, 0)) >= active_rules.max_count_for(t):
				continue
			if t == MapNode.NodeType.ELITE and ln.layer < active_rules.elite_min_layer:
				continue
			if t == MapNode.NodeType.ELITE and active_rules.elite_no_adjacent and last_elite_idx >= 0 and idx - last_elite_idx <= 1:
				continue
			available.append(t)
		if available.is_empty():
			available = ln.random_pool.duplicate()
		var ctx: Dictionary = base_ctx.duplicate()
		ctx["layout_node"] = ln
		ctx["layer"] = ln.layer
		ctx["used_types"] = used_count
		var pick: int = _pick_weighted(available, ctx, rng, weight_provider)
		resolved[idx] = pick
		used_count[pick] = int(used_count.get(pick, 0)) + 1
		if pick == MapNode.NodeType.ELITE:
			last_elite_idx = idx

	# 4) 空槽兜底（理论上不会发生）
	for i in range(resolved.size()):
		if resolved[i] == null:
			resolved[i] = int(MapNode.NodeType.NORMAL)
	return resolved
