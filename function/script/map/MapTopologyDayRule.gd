@tool
extends Resource
class_name MapTopologyDayRule

## 单日拓扑规则：只描述"骨架形态"，具体类型由 MapGenRules 的配额/权重决定。

@export var rule_name: String = "第1天"

## 总层数范围。1 = 只有 BOSS（终局日）；至少 2 = 起点 + BOSS。
@export_range(1, 8, 1) var min_layers: int = 3
@export_range(1, 8, 1) var max_layers: int = 3

## 中间层每层节点数范围（不含起点层与 BOSS 层）。
@export_range(1, 6, 1) var middle_nodes_min: int = 2
@export_range(1, 6, 1) var middle_nodes_max: int = 2

## 每个节点向下一层连几条边。
@export_range(1, 4, 1) var branch_count: int = 2
## 连线模式：0=相邻映射，1=宽覆盖
@export_range(0, 1, 1) var link_mode: int = 0

## ★ 连线变化：开启后连线数按 seed 在 [1, branch_count] 间波动，
##   同一批节点不同 seed 会得到不同的分叉组合（骨架 / 可达性仍不变）。
@export var vary_links: bool = false

## 中间层候选类型池。留空表示用 rules 的类型池。
@export var middle_pool: Array[MapNode.NodeType] = []

## 起点节点类型（起点层固定 1 个，不参与随机）。
@export var start_node_type: MapNode.NodeType = MapNode.NodeType.NORMAL

## BOSS 节点解锁的遗物（Day1/Day2 战后遗物三选一由流程处理，这里只做标记）。
@export var boss_unlock_relics: Array[String] = []

## BOSS 层的强度偏移叠加到 rules 曲线上（终局日可拉高）。
@export_range(-3, 3, 1) var boss_intensity_bonus: int = 0


func resolve_layers(rng: RandomNumberGenerator) -> int:
	if max_layers < min_layers:
		return maxi(1, min_layers)
	if min_layers == max_layers:
		return min_layers
	return min_layers + rng.randi() % (max_layers - min_layers + 1)


func resolve_middle_count(rng: RandomNumberGenerator) -> int:
	if middle_nodes_max < middle_nodes_min:
		return maxi(1, middle_nodes_min)
	if middle_nodes_min == middle_nodes_max:
		return middle_nodes_min
	return middle_nodes_min + rng.randi() % (middle_nodes_max - middle_nodes_min + 1)
