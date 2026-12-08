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

## ★ 路线骨架模式：0=按 seed 自动抽（推荐）1=三岔汇合 2=瓶颈二选一 3=风险双线。
##   模式只决定"节点怎么摆、怎么连"，节点类型仍由下面的配方/位置倾向决定。
##   风险双线(3)额外把类型按列分化：左列稳（普通/补给）、右列险（精英/问号）。
@export_range(0, 3, 1) var route_pattern: int = 0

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
## 全天战斗节点的强度偏移（Day2 等高压日拉高整体难度）。
@export_range(-3, 3, 1) var intensity_bonus: int = 0
## 配方数量不足时的填充类型。默认普通；整备日可设为魂栈/英灵殿避免混入战斗。
@export var fill_type: MapNode.NodeType = MapNode.NodeType.NORMAL

## ★ 节点配方：直接指定中间层各类型节点的数量范围 (最少, 最多)。
##   seed 决定范围内的实际数量，位置按 seed 洗牌——你只管"要几个"，
##   不用再碰 middle_pool + rules 配额 + 权重那套间接链路。
##   全部留 (0,0) = 不启用配方，回退旧的 middle_pool 流程。
##   若配方总数少于中间层槽位，剩余自动用 NORMAL 补齐。
@export var quota_normal: Vector2i = Vector2i.ZERO
@export var quota_elite: Vector2i = Vector2i.ZERO
@export var quota_treasure: Vector2i = Vector2i.ZERO
@export var quota_forge: Vector2i = Vector2i.ZERO
@export var quota_chapel: Vector2i = Vector2i.ZERO
@export var quota_question: Vector2i = Vector2i.ZERO

## 位置倾向：控制每种类型倾向出现在路径的哪一段。
##   0=靠前（开局战斗，装备未成型）1=中段（补给）2=靠后（精英，装备已成型）3=任意。
## 分配时按层段排序：靠前的占前段槽位、中段占中段、靠后占后段，段内按 seed 洗牌。
@export_range(0, 3, 1) var pos_normal: int = 0
@export_range(0, 3, 1) var pos_elite: int = 2
@export_range(0, 3, 1) var pos_treasure: int = 1
@export_range(0, 3, 1) var pos_forge: int = 1
@export_range(0, 3, 1) var pos_chapel: int = 1
@export_range(0, 3, 1) var pos_question: int = 3


## 是否启用了节点配方。
func has_recipe() -> bool:
	for q in [quota_normal, quota_elite, quota_treasure, quota_forge, quota_chapel, quota_question]:
		if q.y > 0:
			return true
	return false


## 按 seed 抽取各类型的实际数量，按位置倾向分四段返回（只含中间层）。
## 返回 Array[Array]：索引 0=靠前 1=中段 2=靠后 3=任意；每段内已洗牌。
## 由调用方按"层段"分配槽位，段的优先级由调用方保证，不会被普通挤掉。
func roll_recipe(rng: RandomNumberGenerator) -> Array[Array]:
	var specs: Array = [
		[MapNode.NodeType.NORMAL, quota_normal, pos_normal],
		[MapNode.NodeType.ELITE, quota_elite, pos_elite],
		[MapNode.NodeType.TREASURE, quota_treasure, pos_treasure],
		[MapNode.NodeType.FORGE, quota_forge, pos_forge],
		[MapNode.NodeType.CHAPEL, quota_chapel, pos_chapel],
		[MapNode.NodeType.QUESTION, quota_question, pos_question],
	]
	var buckets: Array[Array] = []  # 四段，索引=位置倾向
	for seg in range(4):
		var seg_arr: Array[int] = []
		buckets.append(seg_arr)
	for spec in specs:
		var t: int = int(spec[0])
		var q: Vector2i = spec[1]
		var pos: int = clampi(int(spec[2]), 0, 3)
		var lo: int = clampi(q.x, 0, 12)
		var hi: int = clampi(maxi(q.y, lo), lo, 12)
		var n: int = lo
		if hi > lo:
			n = lo + rng.randi() % (hi - lo + 1)
		for k in range(n):
			buckets[pos].append(t)

	# 各段内 Fisher-Yates 洗牌
	for bucket in buckets:
		var arr: Array[int] = bucket
		for i in range(arr.size() - 1, 0, -1):
			var j: int = rng.randi() % (i + 1)
			var tmp: int = arr[i]
			arr[i] = arr[j]
			arr[j] = tmp
	return buckets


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
