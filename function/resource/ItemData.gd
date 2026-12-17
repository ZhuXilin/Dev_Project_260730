extends Resource
class_name ItemData

@export var id: String
@export var name: String
@export var type: String
@export var use_type: String
@export var icon: Texture2D
@export var description: String
@export var flavor: String = ""
@export var category: String = ""
@export var equipment_slot: String = ""
## ★ v7.68：部位化防具（头/胸/手/靴/饰品）
@export var equipment_part: String = ""
## ★ v7.90：防具属性统一为一个字典，可放任意数量属性（如 {"intelligence":1,"max_hp":2,"faith":1}）。
##   旧版 main_attr/sub_attr/modifier 已合并到此；不再区分主/副。
@export var attrs: Dictionary = {}

@export var quality: String = "common"
@export var attack_style: String = "standard"
@export var base_attack: int = 0
@export var attack_range: int = 1
@export var min_attack_range: int = 1
@export var modifier: Dictionary = {}

@export var armor_type: String = "medium"
## ★ v7.69：防具基础防御（整数点，1 点 = 1% 减伤，不乘品质倍率；品质只决定词条档）。
@export var physical_defense: int = 0
@export var magic_defense: int = 0
@export var slot_count: int = 1
@export var craft_cost: int = 0

@export var heavy_attack: Dictionary = {}
@export var magic_attack: Dictionary = {}
@export var heal_effect: Dictionary = {}

@export var legendary_effect: String = ""

@export var stats: Dictionary = {}
@export var use_effect: Dictionary = {}
@export var price: int = 0

@export var tags: Array[String] = []
## ★ v7.66：固定效果/融合/指定套装已全部移除，防具回归干净基础数据（数值+标签）。
##   后续词条与 build 构建将重建，届时再定义新的效果字段。
## ★ v8.x（第21条）：旧「升级层级 upgrade_tier（0普通/1金/2钻）」全系统移除——
##   防具等级统一由「品质档」表达（common/rare/epic/legendary → 图标角标 1~4）。

@export var no_sell: bool = false

@export var melt_armor_effect: Dictionary = {}

# ============================================================
#  ★ 新增：方向字段（仅 armor 类型有意义）
# ============================================================
## 是否可能在掉落时带箭头
##   true  → 30% 概率带箭头（见 Direction.roll_drop_direction）
##   false → 永远无箭头（熔铸防具、特殊装备用）
@export var enable_direction: bool = true


## 返回该防具的防御点数（1 点 = 1% 减伤）。
## ★ v8.x（第21条）：升级层级倍率已移除，防御点数只由基础防御 + attrs 防御键决定。
func get_defense_points(is_magic: bool) -> float:
	var base : int = magic_defense if is_magic else physical_defense
	var key : String = "magic_defense" if is_magic else "physical_defense"
	# ★ v7.90：防具属性字典里的防御键（如物防+2）可再补防御点数
	base += int(attrs.get(key, 0))
	return float(base)
