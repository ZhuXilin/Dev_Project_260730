extends Resource
class_name UnitLevelMapEntry

@export var faction: String = ""
@export var day1: LevelListResource
@export var day2: LevelListResource
@export var day3: LevelListResource

# ★ 新增：地图布局
@export var layout: MapLayout

# ★ L1：地图线生成配置（权重 / 种子 / 节点逻辑三个可插拔插槽）
@export var gen_config: MapGenConfig
