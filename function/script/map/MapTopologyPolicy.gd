@tool
extends Resource
class_name MapTopologyPolicy

## 拓扑策略：按天配置骨架规则，生成器据此自动产出节点树。
## 玩法规律：
##   Day1 短分支（起点→2 路→BOSS），Day2 多层分叉汇合，
##   Day3 单 BOSS 终局。每天首层唯一、末层唯一 BOSS，保证可达性。

@export var policy_name: String = "默认拓扑"
@export var day1_rule: MapTopologyDayRule
@export var day2_rule: MapTopologyDayRule
@export var day3_rule: MapTopologyDayRule


func get_rule(day: int) -> MapTopologyDayRule:
	match day:
		1: return day1_rule
		2: return day2_rule
		3: return day3_rule
	return null


func has_rule(day: int) -> bool:
	var rule := get_rule(day)
	return rule != null and rule.max_layers >= 1
