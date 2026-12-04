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

@export var quality: String = "common"
@export var attack_style: String = "standard"
@export var base_attack: int = 0
@export var attack_range: int = 1
@export var min_attack_range: int = 1
@export var modifier: Dictionary = {}

@export var physical_penetration: float = 0.0
@export var magic_penetration: float = 0.0

@export var armor_type: String = "medium"
## ★ v6.76：防具基础防御（整数点，1 点 = 1% 减伤，乘品质倍率）。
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
## ★ v7.31：固定效果体系——防具效果由标签+稀有度唯一决定，不再随机 roll。
##   fixed_effect_id 指向 affixes.json 的一条词条；value 按该防具稀有度取 quality_values。
@export var fixed_effect_id: String = ""
@export var fixed_effect_desc: String = ""
## ★ v7.31：升级层级（与稀有度解耦，只乘防御数值，不改效果身份）。0=普通 1=金 2=钻
@export var upgrade_tier: int = 0

@export var fusion_id: String = ""
@export var fusion_effect: String = ""

@export var no_affix: bool = false
@export var no_fusion: bool = false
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
func get_defense_points(is_magic: bool) -> float:
	return float(magic_defense if is_magic else physical_defense)
