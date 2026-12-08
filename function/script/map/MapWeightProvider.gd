@tool
extends Resource
class_name MapWeightProvider

## 权重插槽基类。不同地图线可以在编辑器里换不同实现。
## ctx 由 MapGenerator 组装，至少含：day / layer / layout_node / used_types。
func get_weight(_node_type: int, _ctx: Dictionary) -> float:
	return 1.0
