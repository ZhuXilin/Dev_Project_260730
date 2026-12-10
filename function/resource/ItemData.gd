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
## ★ v7.68：主属性/副属性（如 {"intelligence":1} / {"max_hp":2}）
@export var main_attr: Dictionary = {}
@export var sub_attr: Dictionary = {}

@export var quality: String = "common"
@export var attack_style: String = "standard"
@export var base_attack: int = 0
@export var attack_range: int = 1
@export var min_attack_range: int = 1
@export var modifier: Dictionary = {}

@export var physical_penetration: float = 0.0
@export var magic_penetration: float = 0.0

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
## ★ v7.31：升级层级（与稀有度解耦，只乘防御数值）。0=普通 1=金 2=钻
@export var upgrade_tier: int = 0

@export var no_sell: bool = false

@export var melt_armor_effect: Dictionary = {}

# ============================================================
#  ★ 新增：方向字段（仅 armor 类型有意义）
# ============================================================
## 是否可能在掉落时带箭头
##   true  → 30% 概率带箭头（见 Direction.roll_drop_direction）
##   false → 永远无箭头（熔铸防具、特殊装备用）
@export var enable_direction: bool = true


## ★ v7.86：升级层级倍率（与 combat_config.json 的 upgrade_tier_mult 同口径）。
##   内联在 Resource 里，避免 Resource 依赖 autoload 的加载顺序问题。
const UPGRADE_TIER_MULT : Dictionary = {"0": 1.0, "1": 1.5, "2": 2.0}

## 返回该防具的防御点数（1 点 = 1% 减伤）。
func get_defense_points(is_magic: bool) -> float:
	var base : int = magic_defense if is_magic else physical_defense
	var key : String = "magic_defense" if is_magic else "physical_defense"
	# ★ v7.68：部位防具的主/副属性可再补防御点数（如胸甲副属性 物防+2）
	base += int(main_attr.get(key, 0)) + int(sub_attr.get(key, 0))
	# ★ v7.86：升级层级倍率生效——0普通×1.0 / 1金×1.5 / 2钻×2.0。
	#   此前该倍率只有定义与配置加载、零消费者，升金/钻对战斗无影响。
	#   只乘防御点数，不改属性加成。
	var tier_mult : float = float(UPGRADE_TIER_MULT.get(str(upgrade_tier), 1.0))
	return float(base) * tier_mult
