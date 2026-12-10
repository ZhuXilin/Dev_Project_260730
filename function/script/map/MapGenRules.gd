@tool
extends Resource
class_name MapGenRules

## L2：地图生成规则表。只管"固定骨架上填什么"，不改层数/节点数/连线。

enum ScenePoolStrategy { ALL, PREFER_RARE_OBJECTIVE }

@export var rules_name: String = "默认"

# ---- 类型预算 ----
@export var max_per_type: Dictionary = {
	MapNode.NodeType.NORMAL: 2,
	MapNode.NodeType.ELITE: 1,
	MapNode.NodeType.TREASURE: 1,
	MapNode.NodeType.FORGE: 1,
	MapNode.NodeType.CHAPEL: 1,
	MapNode.NodeType.QUESTION: 2,
}
@export var min_per_type: Dictionary = {
	MapNode.NodeType.NORMAL: 1,
}
@export var elite_min_layer: int = 1
@export var elite_no_adjacent: bool = true

# ---- 保底 ----
@export var question_guarantee: bool = true
@export var noncombat_per_layer: bool = true
@export var min_noncombat_per_day: int = 1

# ---- 强度 / 波次 ----
@export var intensity_by_layer: Array[int] = [0, 1, 1, 2, 3]
@export var intensity_jitter: int = 0
## 预埋波次上限（按层）：节点最多可用的波次数，难度只能在不超过它的范围内启用波次
@export var wave_by_layer: Array[int] = [1, 2, 2, 3, 3]
## 难度→启用波次：下标为强度档 0~3，难度越高启用的波次越多；最终还会被 wave_by_layer 封顶
@export var wave_by_intensity: Array[int] = [1, 2, 3, 4]
@export var reinforce_by_layer: Array[int] = [0, 0, 1, 1, 2]

# ---- 奖励 ----
@export var reward_mult_requires_intensity: bool = true
@export var reward_mult_pool: Array[float] = [1.0, 2.0]

# ---- 变体 / 场景 / 问号 ----
@export var exclude_last_variant: bool = true
@export var scene_pool_strategy: ScenePoolStrategy = ScenePoolStrategy.ALL
@export var tag_bias_enabled: bool = true


func max_count_for(node_type: int) -> int:
	return int(max_per_type.get(node_type, 99))


func min_count_for(node_type: int) -> int:
	return int(min_per_type.get(node_type, 0))


static func _layer_value(values: Array[int], layer: int, fallback: int) -> int:
	if values.is_empty():
		return fallback
	return values[clampi(layer, 0, values.size() - 1)]


func roll_intensity(layer: int, rng: RandomNumberGenerator) -> int:
	var base: int = _layer_value(intensity_by_layer, layer, 0)
	var jitter: int = 0
	if intensity_jitter > 0:
		jitter = rng.randi() % (intensity_jitter * 2 + 1) - intensity_jitter
	return clampi(base + jitter, 0, 3)


## 预埋上限：地图节点最多允许存在多少波（难度提升不能越过这条线）
func roll_wave(layer: int) -> int:
	return maxi(1, _layer_value(wave_by_layer, layer, 1))


## 按强度档推导实际启用的波次数；难度越高波次越多，但调用方需要用 roll_wave 再封顶
func waves_for_intensity(intensity: int) -> int:
	var i : int = clampi(intensity, 0, 3)
	if i >= wave_by_intensity.size() and wave_by_intensity.size() > 0:
		i = wave_by_intensity.size() - 1
	if i < wave_by_intensity.size():
		return maxi(1, wave_by_intensity[i])
	return maxi(1, intensity + 1)


func roll_reinforce(layer: int) -> int:
	return maxi(0, _layer_value(reinforce_by_layer, layer, 0))


func roll_reward_mult(rng: RandomNumberGenerator) -> float:
	if reward_mult_pool.is_empty():
		return 1.0
	return maxf(1.0, float(reward_mult_pool[rng.randi() % reward_mult_pool.size()]))
