extends Resource
class_name MapData

enum ObjectiveType {
	ANNIHILATE,   # 全灭（默认）
	CAPTURE,      # 占领
	FLAG,         # 夺旗
	ASSAULT,      # 突进
}

@export var map_name : String = "默认地图"
@export var scene : PackedScene
@export var map_size : Vector2i = Vector2i(20, 15)
@export var node_type: MapNode.NodeType = MapNode.NodeType.NORMAL
@export var spawn_points: Array[Vector2i] = []
@export var required_unit: String = ""

@export var unlock_relics: Array[String] = []
@export var unlock_units: Array[String] = []

## ★ v6.58：胜利条件字段已移除。
## 胜利目标现在唯一存于战场地图 .tscn 的 VictoryObjectiveTrigger 节点，
## 由 ObjectiveManager 从 trigger 读取；ObjectiveType 枚举保留作为公共类型定义。

@export var max_waves: int = 1
@export var reinforcement_count: int = 0
@export var reinforcement_pool: Array[String] = []

## v4.5：高收益节点奖励倍率（金币 / 魂火 / 魂 都乘）
@export var reward_multiplier: float = 1.0

## 敌人最大 HP 倍率：已废弃，保留字段仅为存档兼容，不再影响战斗（敌方强度改由 intensity 折算等级）
@export var enemy_hp_multiplier: float = 1.0

## 战斗强度档（0 = 无，1 = I，2 = II，3 = III）
## 折算为敌方等级成长（天数 + 强度档 + 节点类型），驱动属性/HP/等级机制一起成长
@export var intensity: int = 0
