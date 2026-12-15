extends Resource
class_name ItemInstance

@export var item_id: String
@export var count: int = 1
@export var upgrade_level: int = 0
@export var affixes: Array = []
## ★ v8.x：实例品质（common/rare/epic/legendary）——roll 时由品质曲线决定，与模板 data.quality 解耦。
##   空串表示旧存档/旧路径未写入，回退到 ItemData.quality。品质决定词条档与机制 Lv 上限。
@export var quality: String = ""

# ============================================================
#  ★ 新增：本实例的具体方向（Direction.Value 枚举值）
#  0 = 无箭头 / 1,2,4,8 = 单箭头 / 5,10 = 双直线 / 16,32 = 斜线
#  重 roll 时改这个字段，不动 ItemData
# ============================================================
@export var direction: int = 0


## 取本实例的实际品质：实例自带优先，缺省回退模板品质。
func get_quality() -> String:
	if quality != "":
		return quality
	var d : ItemData = ItemManager.get_item_data(item_id)
	return d.quality if d != null and d.quality != "" else "common"


func has_affix(affix_type: String) -> bool:
	for a in affixes:
		var aid : String = a.get("id", "")
		var d : Dictionary = AffixManager.get_affix(aid)
		if d.get("type", "") == affix_type:
			return true
	return false


func get_affix_value(affix_type: String) -> int:
	# ★ v7.69：同名词条（同 id）只取最高，不同词条才按类型聚合。
	#   这样"多带同名"不会重复增强，而不同词条的组合仍然累加。
	var best_by_id : Dictionary = {}
	for a in affixes:
		if not (a is Dictionary):
			continue
		var aid : String = str(a.get("id", ""))
		var d : Dictionary = AffixManager.get_affix(aid)
		if str(d.get("type", "")) != affix_type:
			continue
		var value : int = int(a.get("value", 0))
		if not best_by_id.has(aid) or value > int(best_by_id[aid]):
			best_by_id[aid] = value
	var total : int = 0
	for value in best_by_id.values():
		total += int(value)
	return total


func get_affix_value_float(affix_type: String) -> float:
	return float(get_affix_value(affix_type)) / 100.0


func get_sell_price() -> int:
	var data : ItemData = ItemManager.get_item_data(item_id)
	if not data:
		return 0
	if data.no_sell:
		return 0
	var base : int = int(data.price)
	if base <= 0:
		return 0
	var sell : int = int(base * 0.5)
	sell += affixes.size() * 50
	sell += upgrade_level * 30
	return maxi(sell, 10)


func duplicate_instance() -> ItemInstance:
	var inst := ItemInstance.new()
	inst.item_id = item_id
	inst.count = count
	inst.upgrade_level = upgrade_level
	inst.affixes = affixes.duplicate(true)
	inst.direction = direction
	inst.quality = quality
	return inst


## 便捷：本实例的箭头类型（"none"/"single"/"double"/"diagonal"）
func get_arrow_type() -> String:
	return Direction.get_arrow_type_name(direction)


func has_arrow() -> bool:
	return direction != Direction.Value.NONE


func is_double_arrow() -> bool:
	return Direction.is_double_arrow(direction)
