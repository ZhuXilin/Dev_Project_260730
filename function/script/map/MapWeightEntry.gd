@tool
extends Resource
class_name MapWeightEntry

## 节点类型 → 抽取权重。0 表示该类型不参与抽取。
@export var node_type: MapNode.NodeType = MapNode.NodeType.NORMAL
@export_range(0.0, 100.0, 0.5) var weight: float = 1.0
