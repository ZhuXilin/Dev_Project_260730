extends Resource
class_name UnitLevelMapEntry

@export var faction: String = ""
@export var day1: LevelListResource
@export var day2: LevelListResource
@export var day3: LevelListResource

# ★ L3：拓扑改为策略驱动自动生成，手工 MapLayout 变体字段已移除。
# ★ 地图线生成配置（权重 / 种子 / 节点逻辑 / 规则 / 拓扑策略）
@export var gen_config: MapGenConfig
