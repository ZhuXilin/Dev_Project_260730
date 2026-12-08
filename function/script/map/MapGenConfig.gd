@tool
extends Resource
class_name MapGenConfig

## 一条地图线的生成配置：四个插槽可独立替换。
@export var config_name: String = "默认"
@export var weight_provider: MapWeightProvider
@export var seed_provider: MapSeedProvider
@export var node_resolver: MapNodeResolver
## L2：规则表插槽（配额/保底/强度/波次/奖励倾向）
@export var rules: MapGenRules
## L3：拓扑策略插槽（按天自动生成节点树，替代手工变体）
@export var topology_policy: MapTopologyPolicy
