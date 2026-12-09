extends Resource
class_name MapLayoutNode

@export var node_type: MapNode.NodeType = MapNode.NodeType.NORMAL
@export var random_pool: Array[MapNode.NodeType] = []
## L1：逐节点权重覆盖，元素为 MapWeightEntry；留空 = 沿用权重插槽的全局表（等权）。
@export var weight_overrides: Array[MapWeightEntry] = []
@export var position: Vector2 = Vector2.ZERO
@export var layer: int = 0
@export var connects_to: Array[int] = []
## 显示用的横向微调（像素）：仅当该节点连出/连入长斜线时由生成器计算，
## 场景与预览在 compute_layer_node_x 基础上叠加它，把长线两端的节点往中间聚拢。
@export var display_offset_x: float = 0.0
## 显示用的个体随机抖动（像素）：每个节点独立、按 seed 派生，打破机械对称。
## 幅度远小于层内间距，不会造成连线交叉或节点重叠；起点/BOSS 不抖。
@export var display_jitter: Vector2 = Vector2.ZERO

@export var unlock_relics: Array[String] = []
@export var unlock_units: Array[String] = []

## ★ v6.58：胜利条件字段已移除——胜利目标唯一存于战场地图的 VictoryObjectiveTrigger。
## 地图节点只负责节点类型/波次/奖励；胜利条件跟着"地图"走，避免随机节点错配。

@export var max_waves: int = 1
@export var reinforcement_count: int = 0

@export var reward_multiplier: float = 1.0
## 已废弃：保留字段仅为存档兼容，敌方强度改由 intensity 折算等级
@export var enemy_hp_multiplier: float = 1.0

## 战斗强度档（0 = 无，1 = I，2 = II，3 = III），折算为敌方等级成长
@export var intensity: int = 0

func resolve_type() -> MapNode.NodeType:
	if random_pool.is_empty():
		return node_type
	return random_pool[randi() % random_pool.size()]
