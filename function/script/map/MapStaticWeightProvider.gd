@tool
extends MapWeightProvider
class_name MapStaticWeightProvider

## 全局兜底权重：未在任何池里显式配置的类型用它。
@export_range(0.0, 100.0, 0.5) var default_weight: float = 1.0
## 全局权重表（跨节点生效）。
@export var entries: Array[MapWeightEntry] = []

## 优先级：节点自身的 weight_overrides > 全局 entries > default_weight。
func get_weight(node_type: int, ctx: Dictionary) -> float:
	var layout_node: MapLayoutNode = ctx.get("layout_node", null) as MapLayoutNode
	if layout_node != null:
		for e in layout_node.weight_overrides:
			if e != null and int(e.node_type) == node_type:
				return maxf(0.0, e.weight)
	for e in entries:
		if e != null and int(e.node_type) == node_type:
			return maxf(0.0, e.weight)
	return maxf(0.0, default_weight)
