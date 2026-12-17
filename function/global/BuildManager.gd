extends Node
## ============================================================
##  BuildManager — v6 装备减负核心计算层（唯一出口）
## ============================================================
##  职责：
##   1. 流派机制定义与配色（承接 UIConst.BUILD_TAG_ORDER）
##   2. 单位流派槽名单（1 / 2 / 3）
##   3. 防具 → 流派映射、品质 → 机制 Lv 上限
##   4. 觉醒 / 并入 / 覆盖 的统一结算
##   5. 开局主动技能 roll 池（v6.66 全技能通用：主动技能不绑定单位；
##      单位特化由 SoulFireIdentity 的燃烧/爆发身份表提供，费用3技能仍按阈值过滤）
##   6. 战后防具 roll（价格曲线复用 economy_config.json）
##
##  设计口径（与 EquipmentBuildRefactorSummary.md 一致）：
##   - 第一件同流派防具 = 觉醒完整机制，占 1 个流派槽
##   - 第 2/3/4 件同流派 = 并入升 Lv，不占新槽
##   - 品质决定机制 Lv 上限：common 1 / rare 2 / epic 3 / legendary 4
##   - 不同流派才占新槽，受单位 1/2/3 槽限制
##   - 底层 armor_slots 继续承载防具属性 / 词条，玩家层只看机制视图
## ============================================================

signal build_changed(unit_name: String)

## ★ v7.28：六特性流派：词条特性倍率，按单位属性放大（词条值 × 属性 ÷ 10）。
##   旧六流派（烈焰/轮回/灰烬/守护/献祭/余烬）的独立觉醒机制已全部移除；
##   现在的「守护」是全新流派（自身防御 + 自回血，挂靠力量），与旧守护机制无关。
const SCHOOLS: Dictionary = {
	"暴击": {"mechanic": "暴击率/暴伤随力量放大", "hook": "damage", "attr": "strength"},
	"吸血": {"mechanic": "吸血/治疗随信仰放大", "hook": "damage", "attr": "faith"},
	"冰冻": {"mechanic": "冻寒施加/伤害随智力放大", "hook": "damage", "attr": "intelligence"},
	"灼烧": {"mechanic": "灼烧施加/伤害随智力放大", "hook": "damage", "attr": "intelligence"},
	"中毒": {"mechanic": "中毒施加/伤害随信仰放大", "hook": "damage", "attr": "faith"},
	"守护": {"mechanic": "自身防御/回血随力量放大", "hook": "defense", "attr": "strength"},
}
const SCHOOL_ORDER: Array = ["暴击", "吸血", "冰冻", "灼烧", "中毒", "守护"]

## ★ v8.x（第19/20条）：流派激活——同单位同流派词条数 n ≥ 2 激活。
##   激活只是「开关」：开启三件套（n ≥ 3）与机制反应，不再按件数乘固定倍率。
##   数值深度来自「每条词条各自 roll 出的独立倍率」（四档：×1.0 普通 / ×1.25 精良 / ×1.5 卓越 / ×2.0 完美），
##   同流派多叠一条 = 多一份各自带倍率的词条数值；三件套比例参数按该流派词条「平均倍率」缩放。
const ACTIVATION_MIN_PIECES : int = 2
const THREE_PIECE_THRESHOLD : int = 3
## 词条倍率四档（下标 0..3 与 economy_config.json → shop.affix_mult_weights 的权重数组下标一一对应）
const AFFIX_MULT_TIERS : Array = [
	{"key": "normal", "name": "普通", "mult": 1.0},
	{"key": "fine", "name": "精良", "mult": 1.25},
	{"key": "superior", "name": "卓越", "mult": 1.5},
	{"key": "perfect", "name": "完美", "mult": 2.0},
]
const AFFIX_MULT_MIN : float = 1.0
const AFFIX_MULT_MAX : float = 2.0
## 词条倍率权重兜底（与 economy_config.json → shop.affix_mult_weights 一致）
const FALLBACK_AFFIX_MULT_WEIGHTS : Dictionary = {
	"common": [[80, 16, 4, 0], [70, 20, 8, 2], [58, 24, 13, 5], [45, 27, 19, 9], [32, 28, 25, 15], [20, 28, 30, 22]],
	"rare": [[60, 25, 12, 3], [52, 27, 15, 6], [42, 28, 19, 11], [32, 28, 24, 16], [22, 26, 29, 23], [12, 22, 34, 32]],
	"epic": [[40, 30, 22, 8], [34, 30, 24, 12], [27, 28, 28, 17], [20, 25, 32, 23], [13, 21, 35, 31], [6, 16, 37, 41]],
	"legendary": [[20, 30, 32, 18], [16, 28, 34, 22], [12, 25, 36, 27], [8, 22, 37, 33], [4, 18, 38, 40], [0, 13, 38, 49]],
}

## ============================================================
##  流派机制 Lv 上限 + 技能流派倾向（原共鸣已删除，v6.72）
## ============================================================
##  v6.72：删除「技能让流派有效 Lv +1」的共鸣机制。
##  流派 Lv 现在只由防具机制决定（Lv1~4）；技能不再加 Lv。
##  下表保留为「技能流派倾向」的兜底，仅供软保底与方向提示使用，
##  不再参与任何战斗数值。主数据来自 talents.json 的 school_affinity 字段。
const SCHOOL_MECH_MAX_LEVEL: int = 4
const SCHOOL_BY_SKILL: Dictionary = {
	"active_fireball": "灼烧",
	"active_dragon_breath": "灼烧",
	"active_dive": "冰冻",
	"active_taunt": "守护",
	"active_charge": "暴击",
	"active_heavy_slash": "暴击",
	"active_mass_heal": "守护",
	"active_pierce": "暴击",
	"active_snipe": "暴击",
	"active_cleave": "暴击",
	"active_guard_break": "暴击",
	"active_swift_shot": "冰冻",
	"active_whirlwind": "灼烧",
	"active_battle_cry": "守护",
	"active_soul_burn": "中毒",
	"active_magic_pierce": "冰冻",
	"active_execute": "暴击",
}

## 单位流派槽名单（v6 冻结）。未列出的单位默认 2 槽。
## ★ v7.68：槽位数保持原样；防具部位（头/胸/手/靴/饰品）只是模板分类，不改单位槽数。
const MECHANISM_SLOTS: Dictionary = {
	"armored": 1, "dragonborn": 1,
	"spearman": 2, "pegasus": 2, "archer": 2, "axeman": 2, "cleric": 2,
	"swordsman": 3, "mage": 3,
}
const DEFAULT_MECHANISM_SLOTS: int = 2

## 品质 → 机制 Lv 上限（v6.34：cap 前移一档，让 common 也能升到 Lv2，
##   解决早期 common 占 60% 却 cap=1 导致"同流派并入升 Lv"毫无反馈的痛点）
const QUALITY_CAP: Dictionary = {"common": 2, "rare": 3, "epic": 4, "legendary": 4}

## 价格兜底（读取 economy_config.json 失败时使用）
const FALLBACK_ROLL_BASE: int = 60
const FALLBACK_ROLL_STEP: int = 25
const FALLBACK_UPGRADE_COSTS: Array = [100, 300, 900, 1800, 3500]  # 魂栈商店等级（共用旧键，不动）
## ★ v6.72：防具 roll 品质升级独立曲线（跨场持久，第二天初中期到顶）
const FALLBACK_ROLL_UPGRADE_COSTS: Array = [150, 350, 650, 1000, 1400]
const FALLBACK_ROLL_COST_FLOOR: int = 30
## ★ v8.x：每场战斗首次防具 roll 固定 40G（不参与 60+25n 递增）
const FIRST_ROLL_COST: int = 40

var _econ: Dictionary = {}
var _shop: Dictionary = {}
var _forge: Dictionary = {}
## quality_level(0..5) -> {quality: weight}
var _quality_weights: Array = []
## 防具品质 -> [level 0..5][tier 0..3 权重]（★ v8.x 第20条：词条独立倍率）
var _affix_mult_weights: Dictionary = {}

## ★ v6.70 方案E 软保底（隐藏概率修正）
var _pity_armor_miss_threshold: int = 2
var _pity_armor_boost_mult: float = 3.0
var _pity_skill_last_guarantee: bool = true
var _pity_max_day: int = 2
## 连续未出新流派次数（战斗内/本场会话有效，不写存档）
var _armor_no_new_school_streak: int = 0


func _ready() -> void:
	_reload_config()


func _reload_config() -> void:
	_econ = GameConfigManager.get_file("economy_config.json")
	_shop = _econ.get("shop", {})
	_forge = _econ.get("forge", {})
	var pity : Dictionary = _econ.get("soft_pity", {})
	_pity_armor_miss_threshold = maxi(1, int(pity.get("armor_miss_threshold", _pity_armor_miss_threshold)))
	_pity_armor_boost_mult = maxf(1.0, float(pity.get("armor_boost_mult", _pity_armor_boost_mult)))
	_pity_skill_last_guarantee = bool(pity.get("skill_last_roll_guarantee", _pity_skill_last_guarantee))
	_pity_max_day = maxi(0, int(pity.get("max_day", _pity_max_day)))
	_quality_weights = _shop.get("quality_weights", [])
	if _quality_weights.is_empty():
		_quality_weights = [
			{"common": 60, "rare": 30, "epic": 10, "legendary": 0},
			{"common": 45, "rare": 35, "epic": 18, "legendary": 2},
			{"common": 30, "rare": 40, "epic": 25, "legendary": 5},
			{"common": 15, "rare": 35, "epic": 40, "legendary": 10},
			{"common": 5, "rare": 25, "epic": 50, "legendary": 20},
			{"common": 0, "rare": 15, "epic": 50, "legendary": 35},
		]
	# ★ v8.x（第20条）：词条独立倍率权重表（品质 × roll 等级 → 四档权重）
	var amw : Variant = _shop.get("affix_mult_weights", null)
	if amw is Dictionary and not (amw as Dictionary).is_empty():
		_affix_mult_weights = amw as Dictionary
	else:
		_affix_mult_weights = FALLBACK_AFFIX_MULT_WEIGHTS.duplicate(true)


# ============================================================
#  流派 / 槽位 / 品质
# ============================================================

func is_school(tag: String) -> bool:
	return SCHOOL_ORDER.has(tag)


func get_school_color(school: String) -> Color:
	# ★ v8.x：流派色统一由 status_icons.json → palette.schools 提供（Palette 内带 UIConst 兜底）
	return Palette.school_color(school)


func get_school_mechanic(school: String) -> String:
	var info: Dictionary = SCHOOLS.get(school, {})
	return str(info.get("mechanic", ""))


func get_mechanism_slots(unit_name: String) -> int:
	return int(MECHANISM_SLOTS.get(unit_name, DEFAULT_MECHANISM_SLOTS))


## 新局重置一个单位的 v6 build 状态：清空机制、按名单重置流派槽上限。
func reset_unit_build(unit: UnitData) -> void:
	if not unit:
		return
	unit.mechanisms = {}
	unit.max_armor_slots = get_mechanism_slots(unit.unit_name)
	unit.basic_enhancements = []   # ★ v6.71：清空上一轮的普攻强化模板
	# ★ v7.19：第 1 格 = 单位固定魂火技能词条（默认装备）；第 2 格 = 默认被动天赋。
	#   roll 已取消，技能槽不再被替换。
	unit.talent_slots = []
	if unit.base_soul_skill != "" and TalentManager.get_talent_data(unit.base_soul_skill) != null:
		var base_inst := TalentInstance.new()
		base_inst.talent_id = unit.base_soul_skill
		base_inst.is_active = true
		base_inst.is_ready = true
		base_inst.is_base = true
		base_inst.locked = true   # 固定技能，配装 UI 也不允许手改
		unit.talent_slots.append(base_inst)
	else:
		unit.talent_slots.append(null)
	# 第 2 格：单位默认被动天赋（crit/block/parry 等）
	var udict := UnitDataManager.get_unit_data(unit.unit_name)
	var defaults : Array = udict.get("default_talents", []) if udict else []
	for tid in defaults:
		if str(tid) == unit.base_soul_skill: continue
		var p_inst := TalentInstance.new()
		p_inst.talent_id = str(tid)
		p_inst.is_active = true
		p_inst.is_ready = false  # 被动靠 accumulate 充能
		unit.talent_slots.append(p_inst)
		break
	while unit.talent_slots.size() < 2:
		unit.talent_slots.append(null)
	unit.max_talent_slots = 2


func get_quality_cap(quality: String) -> int:
	return int(QUALITY_CAP.get(quality, 1))


## 品质字符串 → 档位索引（0 common / 1 rare / 2 epic / 3 legendary）
func _quality_index(q: String) -> int:
	return maxi(0, ["common", "rare", "epic", "legendary"].find(q))


## ★ v8.x：并入更高品质防具时，把该流派代表件的品质同步抬升（供三件套质变判定与 UI 展示）。
func _upgrade_school_representative_quality(unit: UnitData, school: String, quality: String) -> void:
	if unit == null or quality == "":
		return
	var target_q : int = _quality_index(quality)
	for slot in unit.armor_slots:
		var inst : ItemInstance = slot as ItemInstance
		if inst != null and get_school_of_instance(inst) == school:
			if target_q > _quality_index(inst.get_quality()):
				inst.quality = quality
			return


func get_mechanic_lv_text(school: String, level: int) -> String:
	var mech := get_school_mechanic(school)
	if level <= 0:
		return "未激活 · %s" % mech
	if level < ACTIVATION_MIN_PIECES:
		return "%s 1件 · 未激活（再叠 1 条同流派词条激活）" % school
	return "%s %d件 · 已激活" % [school, level]


## ★ v8.x（第20条）：词条倍率相关工具。
##   四档：普通 ×1.0 / 精良 ×1.25 / 卓越 ×1.5 / 完美 ×2.0；旧存档缺 mult 字段按 1.0 普通处理。
func get_affix_mult(affix: Variant) -> float:
	if not (affix is Dictionary):
		return 1.0
	var m : float = float((affix as Dictionary).get("mult", 1.0))
	return clampf(m, AFFIX_MULT_MIN, AFFIX_MULT_MAX)


func get_affix_mult_name(m: float) -> String:
	for t in AFFIX_MULT_TIERS:
		if absf(float((t as Dictionary).get("mult", 1.0)) - m) < 0.001:
			return str((t as Dictionary).get("name", "普通"))
	return "普通"


func get_affix_mult_key(m: float) -> String:
	for t in AFFIX_MULT_TIERS:
		if absf(float((t as Dictionary).get("mult", 1.0)) - m) < 0.001:
			return str((t as Dictionary).get("key", "normal"))
	return "normal"


## ★ v8.x（第20条）：roll 一条词条的独立倍率档。
##   权重由「防具品质 × roll 品质等级(0..5)」共同决定——品质越高、roll 等级越高，精良/卓越/完美权重越大。
##   命运透镜（roll_high_quality_boost）同样放大 精良/卓越/完美 三档权重（与高品质权重提升同口径）。
##   返回 {tier, name, mult}。
func roll_affix_mult(quality: String, quality_level: int) -> Dictionary:
	var q : String = quality if quality != "" else "common"
	var table_v : Variant = _affix_mult_weights.get(q, _affix_mult_weights.get("common", []))
	var row : Array = []
	if table_v is Array and not (table_v as Array).is_empty():
		var table : Array = table_v
		var lv : int = clampi(quality_level, 0, table.size() - 1)
		var rv : Variant = table[lv]
		if rv is Array:
			row = rv as Array
	if row.size() < 4:
		row = [80, 16, 4, 0]
	var weights : Array = [float(row[0]), float(row[1]), float(row[2]), float(row[3])]
	var sm : Dictionary = GameState.get_slot_machine_relic_effects()
	var hq_boost : int = int(sm.get("roll_high_quality_boost", 0))
	if hq_boost > 0:
		for i in range(1, 4):
			weights[i] = float(weights[i]) * float(1 + hq_boost)
	var total : float = 0.0
	for w in weights:
		total += float(w)
	if total <= 0.0:
		return {"tier": "normal", "name": "普通", "mult": 1.0}
	var pick : float = randf() * total
	var acc : float = 0.0
	for i in range(AFFIX_MULT_TIERS.size()):
		acc += float(weights[i])
		if pick < acc:
			var t : Dictionary = AFFIX_MULT_TIERS[i]
			return {"tier": str(t.get("key", "normal")), "name": str(t.get("name", "普通")),
				"mult": float(t.get("mult", 1.0))}
	var fallback : Dictionary = AFFIX_MULT_TIERS[0]
	return {"tier": str(fallback.get("key", "normal")), "name": str(fallback.get("name", "普通")),
		"mult": float(fallback.get("mult", 1.0))}


## ★ v8.x（第20条）：某品质在某 roll 等级下四档倍率的期望值（UI 说明/校验用）。
func get_affix_mult_expected(quality: String, quality_level: int) -> float:
	var q : String = quality if quality != "" else "common"
	var table_v : Variant = _affix_mult_weights.get(q, _affix_mult_weights.get("common", []))
	if not (table_v is Array) or (table_v as Array).is_empty():
		return 1.0
	var table : Array = table_v
	var lv : int = clampi(quality_level, 0, table.size() - 1)
	var row_v : Variant = table[lv]
	if not (row_v is Array) or (row_v as Array).size() < 4:
		return 1.0
	var row : Array = row_v
	var total : float = 0.0
	var sum : float = 0.0
	for i in range(4):
		var w : float = maxf(0.0, float(row[i]))
		total += w
		sum += w * float((AFFIX_MULT_TIERS[i] as Dictionary).get("mult", 1.0))
	return (sum / total) if total > 0.0 else 1.0


func fmt_multiplier(m: float) -> String:
	if m <= 1.0:
		return "1"
	return ("%.3f" % m).trim_suffix("0").trim_suffix("0").trim_suffix(".")


## 防具 item_id → 流派名；无流派标签返回空串
func get_school_of_item(item_id: String) -> String:
	var data: ItemData = ItemManager.get_item_data(item_id)
	if not data:
		return ""
	for tag in data.tags:
		if is_school(str(tag)):
			return str(tag)
	return ""


## ★ v6.53：词条即流派——从词条 tags 推导流派（fallback 到防具本身 tags）。
##   优先取第一个词条的流派 tag；多词条时按 SCHOOL_ORDER 优先级取"最靠前"的流派，
##   保证同一件防具判定稳定。
func get_school_of_affixes(affixes: Array, fallback_item_id: String = "") -> String:
	var found : Array = []
	for a in affixes:
		if not (a is Dictionary):
			continue
		var data : Dictionary = AffixManager.get_affix(str(a.get("id", "")))
		for tag in data.get("tags", []):
			var t : String = str(tag)
			if is_school(t) and not found.has(t):
				found.append(t)
	# ★ v7.31：固定效果体系——流派直接由防具 tags 决定，不再有 affix_schools 专精池
	for school in SCHOOL_ORDER:
		if found.has(school):
			return school
	# 词条无流派（罕见，如旧存档）→ 回退防具 tag
	return get_school_of_item(fallback_item_id)


func get_school_of_instance(inst: ItemInstance) -> String:
	if inst == null:
		return ""
	return get_school_of_affixes(inst.affixes, inst.item_id)


# ============================================================
#  机制视图（从 UnitData.mechanisms 读取，玩家层唯一数据源）
# ============================================================

func _ensure_mechanisms(unit: UnitData) -> Dictionary:
	if not unit:
		return {}
	if not (unit.mechanisms is Dictionary):
		unit.mechanisms = {}
	return unit.mechanisms


## 返回 [{school, level, cap, count, multiplier, activated, color, mechanic, text}, ...]，按 SCHOOL_ORDER 排序
## ★ v8.x（第20条）：count = 该流派「真实词条数」；multiplier = 该流派词条的平均独立倍率（三件套缩放口径）；
##   level = min(count, cap) 仅作显示/兼容。
func get_unit_mechanisms(unit: UnitData) -> Array:
	var result: Array = []
	if not unit:
		return result
	var mechs: Dictionary = _ensure_mechanisms(unit)
	for school in SCHOOL_ORDER:
		if not mechs.has(school):
			continue
		var entry: Dictionary = mechs[school]
		if not (entry is Dictionary):
			continue
		var cap := int(entry.get("cap", 1))
		var count := get_school_affix_count(unit, school)
		var level := mini(count, cap) if count > 0 else mini(int(entry.get("level", 1)), cap)
		var mult := get_school_avg_multiplier(unit, school)
		result.append({
			"school": school,
			"level": level,
			"cap": cap,
			"count": count,
			"multiplier": mult,
			"activated": count >= ACTIVATION_MIN_PIECES,
			"color": get_school_color(school),
			"mechanic": get_school_mechanic(school),
			"text": get_mechanic_lv_text(school, count),
		})
	return result


func get_used_mechanism_slots(unit: UnitData) -> int:
	return get_unit_mechanisms(unit).size()


func has_school(unit: UnitData, school: String) -> bool:
	if not unit:
		return false
	return _ensure_mechanisms(unit).has(school)


## 该流派在单位身上的「真实词条数」——激活与倍率的唯一依据（扫描 armor_slots，逐条按词条 school 归属）。
func get_school_affix_count(unit, school: String) -> int:
	if school == "":
		return 0
	var ud : UnitData = _unit_data_of(unit)
	if ud == null:
		return 0
	var n : int = 0
	for slot in ud.armor_slots:
		if not (slot is ItemInstance):
			continue
		for a in (slot as ItemInstance).affixes:
			if not (a is Dictionary):
				continue
			var ad : Dictionary = AffixManager.get_affix(str((a as Dictionary).get("id", "")))
			if str(ad.get("school", "")) == school:
				n += 1
	return n


## ★ v8.x（第20条）：该流派在单位身上的词条列表（含每条自己的倍率档），供 UI 逐条显示。
##   返回 [{id, name, value, mult, tier, tier_name}]，按 armor_slots 顺序。
func get_school_affix_entries(unit, school: String) -> Array:
	var result : Array = []
	if school == "":
		return result
	var ud : UnitData = _unit_data_of(unit)
	if ud == null:
		return result
	for slot in ud.armor_slots:
		if not (slot is ItemInstance):
			continue
		for a in (slot as ItemInstance).affixes:
			if not (a is Dictionary):
				continue
			var aid : String = str((a as Dictionary).get("id", ""))
			var ad : Dictionary = AffixManager.get_affix(aid)
			if str(ad.get("school", "")) != school:
				continue
			var m : float = get_affix_mult(a)
			result.append({
				"id": aid,
				"name": str(ad.get("name", aid)),
				"value": int((a as Dictionary).get("value", 0)),
				"mult": m,
				"tier": get_affix_mult_key(m),
				"tier_name": get_affix_mult_name(m),
			})
	return result


## ★ v8.x（第20条）：该流派词条的「平均倍率」——每条词条独立倍率取平均。
##   只用于三件套比例型参数缩放；流派激活本身不再乘固定倍率。没有词条 → 1.0。
func get_school_avg_multiplier(unit, school: String) -> float:
	if school == "":
		return 1.0
	var ud : UnitData = _unit_data_of(unit)
	if ud == null:
		return 1.0
	var total : float = 0.0
	var n : int = 0
	for slot in ud.armor_slots:
		if not (slot is ItemInstance):
			continue
		for a in (slot as ItemInstance).affixes:
			if not (a is Dictionary):
				continue
			var ad : Dictionary = AffixManager.get_affix(str((a as Dictionary).get("id", "")))
			if str(ad.get("school", "")) != school:
				continue
			total += get_affix_mult(a)
			n += 1
	if n <= 0:
		return 1.0
	return total / float(n)


## 该流派是否已激活（同流派词条数 ≥ 2）——只作为三件套与机制反应的开关。
func is_school_activated(unit, school: String) -> bool:
	return get_school_affix_count(unit, school) >= ACTIVATION_MIN_PIECES


## ★ v8.x（第20条）：该单位「已激活」的流派列表（同流派词条数 ≥ 2），按 SCHOOL_ORDER 排序。
##   返回 [{school, count, multiplier(词条均倍率), affixes(每条词条及倍率档), color, text}]；Unit / UnitData 都接受。
##   供装备配置单位头顶标签、战场信息面板共用同一口径。
func get_activated_schools(unit) -> Array:
	var result : Array = []
	if unit == null:
		return result
	for school in SCHOOL_ORDER:
		var n : int = get_school_affix_count(unit, school)
		if n < ACTIVATION_MIN_PIECES:
			continue
		result.append({
			"school": school,
			"count": n,
			"multiplier": get_school_avg_multiplier(unit, school),
			"affixes": get_school_affix_entries(unit, school),
			"color": get_school_color(school),
			"text": "%s %d件" % [school, n],
		})
	return result


func get_school_level(unit: UnitData, school: String) -> int:
	if not unit:
		return 0
	# ★ v8.x：Lv 语义统一为「同流派真实词条数」（合并保留词条后 = 件数），激活倍率与三件套都读它。
	return get_school_affix_count(unit, school)


# ============================================================
#  战斗层统一入口：有效 Lv 与六特性流派数值表
# ============================================================

## Unit / UnitData 都接受；战斗层只认这里给出的有效 Lv。
func _unit_data_of(unit) -> UnitData:
	if unit == null:
		return null
	if unit is UnitData:
		return unit as UnitData
	var v: Variant = unit.get("unit_stats")
	if v is UnitData:
		return v as UnitData
	return null


## 技能 → 流派倾向（纯数据，v6.72）：仅供软保底挑选/roll 卡方向提示，
##   不再参与任何战斗数值（共鸣已删除）。优先读数据字段，缺失读兜底表。
func get_school_of_skill(talent_id: String) -> String:
	if talent_id == "":
		return ""
	var data: TalentData = TalentManager.get_talent_data(talent_id)
	if data != null and is_school(data.school_affinity):
		return data.school_affinity
	return str(SCHOOL_BY_SKILL.get(talent_id, ""))


## 流派有效词条数（= 防具同流派词条数；旧「等级加成」已并入激活倍率 M(n)）。
func get_effective_school_level(unit, school: String) -> int:
	return get_school_level(_unit_data_of(unit), school)


## ★ v7.27：流派倍率统一查询——词条值 × 挂靠属性 ÷ 10。
##   _affix_type 仅作语义标识；attr 由调用方显式传入（留空默认 strength）。
##   单位属性走 effective（含爆发加成）。返回词条原值量纲，消费方自行 /100 转比例。
##   ★ 当前主路径是 get_scaled_affix_total()（从词条自身读 scale_by_attr/attr）；本函数保留供外部传入数值的场景使用。
func get_scaled_affix_value(unit, _affix_type: String, value: int, attr: String = "") -> float:
	if unit == null or value == 0:
		return 0.0
	if attr == "":
		attr = "strength"
	var ud : UnitData = _unit_data_of(unit)
	if ud == null:
		return 0.0
	var attr_val : int = ud.get_effective_attr(attr)
	return float(value) * float(attr_val) / 10.0


## ★ v7.28 / v7.69 / v8.x：缩放词条聚合——从 Unit / UnitData 的 armor_slots 汇总某类型词条值。
##   每条词条按自身 scale_by_attr / attr 决定挂靠属性；无标记词条保持原值。
##   ★ v7.69：同名词条（同 id）只取最高，不同词条才按类型聚合；
##     机制反应读这个聚合值，因此"多带同一条"不会让反应强度翻倍。
##   ★ v8.x（第20条）：每条词条乘「自己的独立倍率」（普通×1.0/精良×1.25/卓越×1.5/完美×2.0），
##     同 id 取「最终值最高」的那条；流派激活不再提供额外固定倍率。
##   返回词条原值量纲，消费方自行 /100 转比例。Unit / UnitData 都可传。
func get_scaled_affix_total(unit, affix_type: String) -> float:
	var ud : UnitData = _unit_data_of(unit)
	if ud == null:
		return 0.0
	var slots_v : Variant = unit.get("armor_slots")
	if not (slots_v is Array):
		return 0.0
	var best_by_id : Dictionary = {}
	for sv in (slots_v as Array):
		if not (sv is ItemInstance):
			continue
		for a in (sv as ItemInstance).affixes:
			if not (a is Dictionary):
				continue
			var aid : String = str((a as Dictionary).get("id", ""))
			var ad : Dictionary = AffixManager.get_affix(aid)
			if str(ad.get("type", "")) != affix_type:
				continue
			var raw : int = int((a as Dictionary).get("value", 0))
			var val : float = float(raw)
			if bool(ad.get("scale_by_attr", false)):
				var attr : String = str(ad.get("attr", "strength"))
				val = float(raw) * float(ud.get_effective_attr(attr)) / 10.0
			val *= get_affix_mult(a)
			if not best_by_id.has(aid) or val > float(best_by_id[aid]):
				best_by_id[aid] = val
	var total : float = 0.0
	for v in best_by_id.values():
		total += float(v)
	return total


# ============================================================
#  ★ v6.34：Lv 阈值质变（B2）——Lv2/Lv4 解锁定性能力，而非纯数值。
#   战斗层各钩子通过 has_breakthrough(unit, school, key) 读取。
# ============================================================
const BREAKTHROUGH_LV2: int = 2
const BREAKTHROUGH_LV4: int = 4

## ★ v7.28：六特性流派质变——Lv2 倍率强化 / Lv4 额外效果。
## key：crit_focus / crit_execute / leech_surge / leech_renew /
##      frost_pierce / frost_shatter / burn_pierce / burn_wildfire /
##      poison_pierce / poison_deep / guard_fortify / guard_renew
func has_breakthrough(unit, school: String, key: String) -> bool:
	var lv := get_effective_school_level(unit, school)
	match key:
		"crit_focus", "leech_surge", "frost_pierce", "burn_pierce", "poison_pierce", "guard_fortify":
			return lv >= BREAKTHROUGH_LV2
		"crit_execute", "leech_renew", "frost_shatter", "burn_wildfire", "poison_deep", "guard_renew":
			return lv >= BREAKTHROUGH_LV4
	return false


## BuildViewer / 提示统一文案（v8.x：显示件数 + 是否激活 + 激活倍率）
func get_effective_mechanic_text(unit, school: String) -> String:
	var n: int = get_school_level(_unit_data_of(unit), school)
	if n <= 0:
		return ""
	return get_mechanic_lv_text(school, n)


# ============================================================
#  觉醒 / 并入 / 覆盖结算
# ============================================================

## 把一件防具的"机制贡献"应用到单位。
## 返回 Dictionary：
##   {result: "awaken"|"merge"|"full"|"plain", school, level, cap, replaced}
##  "full" 表示流派槽已满且是新流派，需要玩家选择覆盖 / 放弃（不自动执行）。
## ★ v8.x（第19条）：达上限后的「替换词条」落点——把新防具词条替换到该流派代表件上
##   属于该流派的一条旧词条（保持该流派词条数 n 不变），返回替换条数（0/1）。
##   slot_idx 传 -1 时自动找该流派代表件；每场战斗限 1 次由 ArmorRollUI 门控。
func inject_affixes(unit: UnitData, school: String, affixes: Array, slot_idx: int = -1) -> int:
	if unit == null or school == "" or affixes.is_empty():
		return 0
	var new_affix : Dictionary = {}
	for a in affixes:
		if a is Dictionary and str((a as Dictionary).get("id", "")) != "":
			new_affix = (a as Dictionary).duplicate()
			break
	if new_affix.is_empty():
		return 0
	var new_id : String = str(new_affix.get("id", ""))
	var target : ItemInstance = null
	if slot_idx >= 0 and slot_idx < unit.armor_slots.size():
		var sv : Variant = unit.armor_slots[slot_idx]
		if sv is ItemInstance and get_school_of_instance(sv as ItemInstance) == school:
			target = sv as ItemInstance
	if target == null:
		for slot in unit.armor_slots:
			var inst : ItemInstance = slot as ItemInstance
			if inst != null and get_school_of_instance(inst) == school:
				target = inst
				break
	if target == null:
		return 0
	# 已拥有同 id → 无变化
	for a in target.affixes:
		if a is Dictionary and str((a as Dictionary).get("id", "")) == new_id:
			return 0
	# 替换该件上属于该流派的第一条词条；找不到则追加
	for i in range(target.affixes.size()):
		var old_a : Dictionary = target.affixes[i] as Dictionary if target.affixes[i] is Dictionary else {}
		var old_d : Dictionary = AffixManager.get_affix(str(old_a.get("id", "")))
		if str(old_d.get("school", "")) == school:
			target.affixes[i] = new_affix
			build_changed.emit(unit.unit_name)
			return 1
	target.affixes.append(new_affix)
	build_changed.emit(unit.unit_name)
	return 1


func _inject_affixes_to_school(unit: UnitData, school: String, affixes: Array) -> int:
	var target : ItemInstance = null
	for slot in unit.armor_slots:
		var inst : ItemInstance = slot as ItemInstance
		if inst != null and get_school_of_instance(inst) == school:
			target = inst
			break
	if target == null:
		return 0
	var existing : Dictionary = {}
	for a in target.affixes:
		if a is Dictionary:
			existing[str(a.get("id", ""))] = true
	var added : int = 0
	for a in affixes:
		if not (a is Dictionary):
			continue
		var aid : String = str(a.get("id", ""))
		if aid == "" or existing.has(aid):
			continue
		target.affixes.append(a.duplicate())
		existing[aid] = true
		added += 1
	return added


## ★ v8.x：同单位重复词条防呆——新防具词条若与该单位已有词条同 id，
##   则用同一防具标签池重抽一条未拥有的（避免同流派多件重复、收益归零）。
func _dedupe_affixes_for_unit(unit: UnitData, affixes: Array, quality: String, item_id: String, quality_level: int = 0) -> Array:
	if unit == null or affixes.is_empty():
		return affixes
	var owned : Dictionary = {}
	for slot in unit.armor_slots:
		var inst : ItemInstance = slot as ItemInstance
		if inst == null:
			continue
		for a in inst.affixes:
			if a is Dictionary:
				owned[str((a as Dictionary).get("id", ""))] = true
	var has_dup : bool = false
	for a in affixes:
		if a is Dictionary and owned.has(str((a as Dictionary).get("id", ""))):
			has_dup = true
			break
	if not has_dup:
		return affixes
	var idata : ItemData = ItemManager.get_item_data(item_id)
	var tags : Array = idata.tags if idata != null else []
	var rerolled : Array = AffixManager.roll_affixes(quality, tags, [], owned.keys(), quality_level)
	return rerolled if not rerolled.is_empty() else affixes


func apply_armor(unit: UnitData, item_id: String, quality: String, forced_school: String = "", affixes: Array = [], target_slot: int = -1, quality_level: int = 0) -> Dictionary:
	# ★ v7.94：target_slot>=0 表示玩家明确点了某个【空槽】落位——此时必须把防具实例写进该槽，
	#   即便同流派也生成独立实例，不能并入旧槽（否则玩家点了空槽却"没反应"）。
	#   典型场景：重甲初始 1 槽（中毒已封顶），第二天 +1 空槽，roll 到中毒流派防具点第二槽，
	#   旧逻辑走 merge 只并入第一槽且因封顶无提升，第二槽始终为空。
	# ★ v8.x：落位规则统一——调用方只在「新流派」时传 target_slot；同流派统一走下方并入（count+1）。
	if target_slot >= 0 and unit != null:
		return _apply_armor_to_slot(unit, item_id, quality, affixes, target_slot, quality_level)

	# ★ v6.53：流派由词条决定（词条即流派）；fallback 防具 tag 兼容熔铸专属等无词条件
	var school := forced_school if forced_school != "" else get_school_of_affixes(affixes, item_id)
	var cap := get_quality_cap(quality)
	# ★ v8.x：同单位重复词条防呆（新件不抽已拥有的同 id 词条）
	affixes = _dedupe_affixes_for_unit(unit, affixes, quality, item_id, quality_level)
	if school == "" or not unit:
		# ★ v6.55：无流派防具也要占物理槽，满槽时拒绝（否则越界后战斗被裁掉）
		if _append_armor_instance(unit, item_id, affixes, quality):
			return {"result": "plain", "school": "", "level": 0, "cap": cap, "replaced": ""}
		return {"result": "full", "school": "", "level": 0, "cap": cap, "replaced": ""}

	var mechs: Dictionary = _ensure_mechanisms(unit)
	if mechs.has(school):
		# ★ v8.x（第19/20条）：并入保留词条——未达深度上限（n < cap）时把新词条追加到该流派代表件；
		#   n = 该流派真实词条数（= 件数）；数值深度来自每条词条各自的独立倍率，激活只作三件套/机制开关。
		#   已达上限（n ≥ cap）时不再静默丢弃：标记 capped，由 ArmorRollUI 弹「返还金币 / 替换词条」。
		var entry: Dictionary = mechs[school]
		if not (entry is Dictionary):
			entry = {}
		var old_cap := int(entry.get("cap", 1))
		var new_cap := maxi(old_cap, cap)
		var old_n : int = get_school_affix_count(unit, school)
		entry["cap"] = new_cap
		# ★ v8.x：记录同流派并入过的最高品质档（供三件套质变判定，即使该件被并入未落实例）
		entry["max_quality"] = maxi(int(entry.get("max_quality", 0)), _quality_index(quality))
		var added : int = 0
		var level_raised : bool = false
		if affixes.is_empty():
			# 无词条防具（熔铸专属等）沿用计数逻辑：件数 +1，受 cap 封顶
			var old_count := int(entry.get("count", old_n))
			var new_count := old_count + 1
			entry["count"] = new_count
			entry["level"] = mini(new_count, new_cap)
			level_raised = mini(new_count, new_cap) > mini(old_count, old_cap)
		else:
			if old_n < new_cap:
				added = _inject_affixes_to_school(unit, school, affixes)
				level_raised = added > 0
			var n : int = get_school_affix_count(unit, school)
			entry["count"] = n
			entry["level"] = mini(n, new_cap)
		var was_capped : bool = not level_raised
		mechs[school] = entry
		# ★ v8.x：并入更高品质防具时，把该流派代表件品质同步抬升（上限/词条档按代表件呈现）
		_upgrade_school_representative_quality(unit, school, quality)
		build_changed.emit(unit.unit_name)
		var n_after : int = get_school_affix_count(unit, school)
		# 激活（n=2）与三件套（n=3）时刻各播一次仪式感提示
		if level_raised and (n_after == ACTIVATION_MIN_PIECES or n_after == 3):
			SignalBus.build_awakened.emit(unit, school, n_after, get_school_color(school))
		return {"result": "merge", "school": school, "level": int(entry.get("level", 1)), "cap": new_cap,
				"replaced": "", "capped": was_capped, "level_raised": level_raised,
				"affixes_injected": added, "count": n_after,
				"multiplier": get_school_avg_multiplier(unit, school)}

	var used := mechs.size()
	var slots := unit.max_armor_slots
	# ★ v6.55：双重校验——流派数未满，但物理槽（含无流派防具）已满也要拒绝
	var used_phys : int = unit.count_used_armor_slots()
	if used >= slots or used_phys >= slots:
		return {"result": "full", "school": school, "level": 0, "cap": cap, "replaced": ""}

	mechs[school] = {"level": 1, "cap": cap, "count": 1, "max_quality": _quality_index(quality)}
	if not _append_armor_instance(unit, item_id, affixes, quality):
		# 写入失败则回滚机制，避免出现"机制已觉醒但没有防具"的口径脱节
		mechs.erase(school)
		return {"result": "full", "school": school, "level": 0, "cap": cap, "replaced": ""}
	var n0 : int = get_school_affix_count(unit, school)
	mechs[school]["count"] = n0
	mechs[school]["level"] = mini(n0, cap)
	build_changed.emit(unit.unit_name)
	SignalBus.build_awakened.emit(unit, school, 1, get_school_color(school))
	return {"result": "awaken", "school": school, "level": mini(n0, cap), "cap": cap, "replaced": "",
			"count": n0, "multiplier": get_school_avg_multiplier(unit, school)}


## ★ v7.94：把防具实例强制写入玩家指定的【空槽】。
##   与 apply_armor 默认路径不同：同流派不再并入旧槽，而是在该空槽生成独立实例，
##   同步把该流派 count+1 / 等级按 cap 提升，保证"点哪个空槽就落到哪个空槽"。
func _apply_armor_to_slot(unit: UnitData, item_id: String, quality: String, affixes: Array, target_slot: int, quality_level: int = 0) -> Dictionary:
	var cap := get_quality_cap(quality)
	# 目标槽必须存在且为空（非空槽应走覆盖/并入选项，不在这里处理）
	if target_slot < 0 or target_slot >= unit.armor_slots.size():
		return {"result": "full", "school": "", "level": 0, "cap": cap, "replaced": ""}
	if unit.armor_slots[target_slot] != null:
		return {"result": "full", "school": "", "level": 0, "cap": cap, "replaced": ""}

	var school := get_school_of_affixes(affixes, item_id)
	# ★ v8.x：同单位重复词条防呆
	affixes = _dedupe_affixes_for_unit(unit, affixes, quality, item_id, quality_level)
	var inst := ItemInstance.new()
	inst.item_id = item_id
	inst.count = 1
	inst.quality = quality
	if not affixes.is_empty():
		inst.affixes = affixes.duplicate()
	unit.armor_slots[target_slot] = inst

	if school == "" or not is_school(school):
		return {"result": "plain", "school": "", "level": 0, "cap": cap, "replaced": ""}

	# 同步机制：★ v8.x 统一按「该流派真实词条数」重算 count / level（不再盲目 +1）
	var mechs: Dictionary = _ensure_mechanisms(unit)
	var n_slot : int = get_school_affix_count(unit, school)
	if mechs.has(school):
		var entry: Dictionary = mechs[school]
		if not (entry is Dictionary): entry = {}
		var old_cap := int(entry.get("cap", 1))
		var new_cap := maxi(old_cap, cap)
		entry["cap"] = new_cap
		entry["count"] = n_slot
		entry["level"] = mini(n_slot, new_cap)
		entry["max_quality"] = maxi(int(entry.get("max_quality", 0)), _quality_index(quality))
		mechs[school] = entry
	else:
		mechs[school] = {"level": mini(n_slot, cap), "cap": cap, "count": n_slot,
			"max_quality": _quality_index(quality)}
	build_changed.emit(unit.unit_name)
	SignalBus.build_awakened.emit(unit, school, n_slot, get_school_color(school))
	return {"result": "awaken", "school": school, "level": mini(n_slot, cap), "cap": cap, "replaced": "",
			"count": n_slot, "multiplier": get_school_avg_multiplier(unit, school)}


## 升 Lv 是否跨过 2/4 质变阈值
func _crossed_breakthrough(old_lv: int, new_lv: int) -> bool:
	return (old_lv < BREAKTHROUGH_LV2 and new_lv >= BREAKTHROUGH_LV2) or \
		(old_lv < BREAKTHROUGH_LV4 and new_lv >= BREAKTHROUGH_LV4)


## 满槽时覆盖某流派：移除被覆盖流派，觉醒新流派。0G。
## ★ v7.68：替换指定槽位的流派，用新流派词条替换旧流派词条。
##   新流派以旧流派 Lv/cap/count 起步（不归零），新实例带 affixes。
func overwrite_at_slot(unit: UnitData, slot_idx: int, school_to_remove: String, item_id: String, quality: String, affixes: Array = [], _inherit_level: int = 1, quality_level: int = 0) -> Dictionary:
	if not unit:
		return {"result": "full", "school": "", "level": 0, "replaced": ""}
	var mechs: Dictionary = _ensure_mechanisms(unit)
	var old := mechs.get(school_to_remove, {}) as Dictionary
	var cap : int = maxi(int(old.get("cap", 1)), get_quality_cap(quality))
	var new_school : String = get_school_of_affixes(affixes, item_id)
	var same_school : bool = new_school != "" and new_school == school_to_remove
	# ★ v8.x（第19条）：同流派替换时把旧流派已累积的词条带过去（合并保留词条），避免整组词条凭空消失
	var carried : Array = []
	if same_school:
		for slot in unit.armor_slots:
			var cinst : ItemInstance = slot as ItemInstance
			if cinst == null or get_school_of_instance(cinst) != school_to_remove:
				continue
			for a in cinst.affixes:
				if a is Dictionary:
					carried.append((a as Dictionary).duplicate())
	# 移除被替换流派的所有实例（避免套装/词条口径脱节）
	for i in range(unit.armor_slots.size() - 1, -1, -1):
		var sv = unit.armor_slots[i]
		if sv == null:
			continue
		var sinst : ItemInstance = sv as ItemInstance
		if sinst and get_school_of_instance(sinst) == school_to_remove:
			unit.armor_slots[i] = null
	# ★ v8.x：同单位重复词条防呆
	affixes = _dedupe_affixes_for_unit(unit, affixes, quality, item_id, quality_level)
	mechs.erase(school_to_remove)
	# 把新防具（带新词条）放进玩家点击的那个槽
	var inst := ItemInstance.new()
	inst.item_id = item_id
	inst.count = 1
	inst.quality = quality
	var inst_affixes : Array = []
	if same_school:
		var seen : Dictionary = {}
		for a in carried:
			var aid : String = str((a as Dictionary).get("id", ""))
			if aid != "" and not seen.has(aid):
				seen[aid] = true
				inst_affixes.append(a)
		for a in affixes:
			if not (a is Dictionary):
				continue
			var aid2 : String = str((a as Dictionary).get("id", ""))
			if aid2 != "" and not seen.has(aid2):
				seen[aid2] = true
				inst_affixes.append((a as Dictionary).duplicate())
		if inst_affixes.size() > cap:
			inst_affixes = inst_affixes.slice(inst_affixes.size() - cap, inst_affixes.size())
	elif not affixes.is_empty():
		inst_affixes = affixes.duplicate()
	if not inst_affixes.is_empty():
		inst.affixes = inst_affixes
	if slot_idx >= 0 and slot_idx < unit.armor_slots.size():
		unit.armor_slots[slot_idx] = inst
	else:
		var free := unit.armor_slots.find(null)
		if free >= 0: unit.armor_slots[free] = inst
		else: unit.armor_slots.append(inst)
	var lvl : int = 1
	if new_school != "":
		var prev_v : Variant = old if same_school else mechs.get(new_school, {})
		var prev : Dictionary = prev_v if prev_v is Dictionary else {}
		var new_cap : int = maxi(int(prev.get("cap", 1)), get_quality_cap(quality))
		var n : int = get_school_affix_count(unit, new_school)
		lvl = mini(n, new_cap)
		cap = new_cap
		mechs[new_school] = {"level": lvl, "cap": new_cap, "count": n,
			"max_quality": maxi(int(prev.get("max_quality", 0)), _quality_index(quality))}
	build_changed.emit(unit.unit_name)
	return {"result": "overwrite", "school": new_school, "level": lvl, "cap": cap, "replaced": school_to_remove}


## 把防具实例塞进底层 armor_slots（供战斗层读属性 / 词条）。
## ★ v6.55 修复"落第二槽后防具掉了"：绝不越界 append 到 max_armor_slots 之外。
##   旧实现无空位就 append 到第3位，玩家可见槽只显示前2个，
##   进战斗时 Unit.restore_from_unit_data 的 pop_back 把第3件裁掉、同步后永久丢失。
## 返回 bool：true=写入成功，false=槽位已满拒绝写入。
func _append_armor_instance(unit: UnitData, item_id: String, affixes: Array = [], quality: String = "") -> bool:
	if not unit:
		return false
	var inst := ItemInstance.new()
	inst.item_id = item_id
	inst.count = 1
	inst.quality = quality
	# ★ v6.53：落位时带上 roll 出的词条（词条即流派，且词条数值要生效）
	if not affixes.is_empty():
		inst.affixes = affixes.duplicate()
	# 只在可见槽位范围内找空位
	var limit : int = mini(unit.armor_slots.size(), unit.max_armor_slots)
	for i in range(limit):
		if unit.armor_slots[i] == null:
			unit.armor_slots[i] = inst
			return true
	# 数组还没到上限才扩容；已满则拒绝，绝不越界
	if unit.armor_slots.size() < unit.max_armor_slots:
		unit.armor_slots.append(inst)
		return true
	push_warning("[BuildManager] 防具槽已满(%d)，拒绝写入 %s" % [unit.max_armor_slots, item_id])
	return false


## 公开：挂一件无流派防具（熔铸专属等），供熔铸面板调用
func append_plain_armor(unit: UnitData, item_id: String) -> bool:
	return _append_armor_instance(unit, item_id)


# ============================================================
#  单位成长：击杀得经验 → 自动升级（v6.61 起经验唯一来源）
# ============================================================

const LEVEL_CAP: int = 6   ## 单位等级上限（UI 显示 / 升级封顶统一口径）

## 升到下一级所需经验（按当前等级递增）
func exp_to_next_level(current_level: int) -> int:
	return 60 + maxi(0, current_level - 1) * 40


## v6.61：战后额外经验已移除——经验唯一来源是击杀（grant_kill_exp）。
## 旧的 battle_exp_reward(node_type, rating) 已删除。

## 给单个单位加经验并自动升级；返回本次升到的等级。
## 每次升级发 SignalBus.request_level_up_popup，战场据此播仪式感并弹增量框。
func grant_exp_and_auto_level(unit: UnitData, amount: int) -> int:
	if unit == null or unit.is_dead:
		return unit.level if unit else 0
	unit.experience += maxi(0, amount)
	var guard := 0
	while guard < 10:
		guard += 1
		var need := exp_to_next_level(unit.level)
		if unit.experience < need or unit.level >= LEVEL_CAP:
			break
		unit.experience -= need
		# ★ v8.x：升级前后各拍一次快照，把「这一级到底涨了什么」算成增量交给战场弹窗。
		var before : Dictionary = snapshot_level_stats(unit)
		if unit.apply_level_up():
			SignalBus.request_level_up_popup.emit(
				unit.unit_name, unit.level, diff_level_stats(before, unit))
	return unit.level


## 升级增量用的数值快照。
## 放在 UnitData 之外算，是为了让「弹窗该显示什么」这件事集中在经验/成长这一侧，
## UnitData 保持纯粹的数值容器语义。
## ★ v8.x：不再快照派生攻击——攻击 = 力量/智力 1:1，升级时「攻击 +N」永远与对应属性行
##   （物理看力量、魔法/治疗看智力）完全重复；弹窗行表已去掉 attack 行，只列属性本身。
static func snapshot_level_stats(unit: UnitData) -> Dictionary:
	if unit == null:
		return {}
	return {
		"max_hp":             float(unit.max_hp),
		"strength":           unit.strength,
		"dexterity":          unit.dexterity,
		"intelligence":       unit.intelligence,
		"faith":              unit.faith,
		"move_range":         float(unit.move_range),
		"attack_range_bonus": float(unit.attack_range_bonus),
	}


## 对比升级前后快照，返回只含「真的变了」的键的增量字典（带符号）。
static func diff_level_stats(before: Dictionary, unit: UnitData) -> Dictionary:
	var after : Dictionary = snapshot_level_stats(unit)
	var out : Dictionary = {}
	for k in after:
		var delta : float = float(after[k]) - float(before.get(k, 0.0))
		if absf(delta) > 0.0001:
			out[k] = delta
	return out


## ★ v6.58：击杀经验——从被击杀单位的 exp 字段取值给击杀者。
## victim 是敌方 Unit/UnitData；exp 由 unit_data.json 按强度配置。
func grant_kill_exp(killer: UnitData, victim_exp: int) -> int:
	if killer == null or killer.is_dead or victim_exp <= 0:
		return killer.level if killer else 0
	return grant_exp_and_auto_level(killer, victim_exp)


# ============================================================
#  开局主动技能 roll 池
# ============================================================

## 开局主动技能 roll 池（v6.66 全技能通用：所有主动技能对全部单位开放，
##   仍按单位阈值过滤费用3技能；单位特化见 SoulFireIdentity）。去重、保序。
func build_skill_pool(unit_names: Array) -> Array:
	TalentManager.load_talent_data()   # 确保技能库已加载
	var pool: Array = []
	for uname in unit_names:
		var key := UnitDataManager.normalize_unit_key(str(uname))
		for tid in TalentManager._talent_db.keys():
			var data: TalentData = TalentManager._talent_db[tid]
			if not data or not data.is_active_skill:
				continue
			if TalentManager.is_talent_compatible_with_unit(data.id, key) and not pool.has(data.id) \
					and _skill_cost_allowed_for_unit(data.id, key):
				pool.append(data.id)
	return pool


## 某单位可装备的全部主动技能 id（随机打乱，增加每局变化）
func _compatible_active_skills(unit_key: String) -> Array:
	var list: Array = []
	for tid in TalentManager._talent_db.keys():
		var data := TalentManager._talent_db[tid] as TalentData
		if data and data.is_active_skill \
				and TalentManager.is_talent_compatible_with_unit(data.id, unit_key) \
				and _skill_cost_allowed_for_unit(data.id, unit_key):
			list.append(str(data.id))
	list.shuffle()
	return list


## 按候选数从少到多排序（单位数很少，O(n²) 选择排序即可，避免 lambda 推断问题）
func _sorted_by_candidate_count(units: Array, cand: Dictionary) -> Array:
	var arr: Array = units.duplicate()
	for i in range(arr.size()):
		for j in range(i + 1, arr.size()):
			var ci: int = (cand.get(arr[i], []) as Array).size()
			var cj: int = (cand.get(arr[j], []) as Array).size()
			if cj < ci:
				var tmp: Variant = arr[i]
				arr[i] = arr[j]
				arr[j] = tmp
	return arr


## 二分图回溯匹配：给 units 中每个单位分配一个互不相同的技能。
## cand: unit_key -> 候选技能 id 数组；返回 {unit_key: talent_id}（尽量多匹配）。
func _match_units_to_skills(units: Array, cand: Dictionary) -> Dictionary:
	var order := _sorted_by_candidate_count(units, cand)
	var best: Dictionary = {}
	var assign: Dictionary = {}
	var used: Dictionary = {}
	_match_bt(order, 0, cand, assign, used, best)
	return best


func _match_bt(order: Array, idx: int, cand: Dictionary, assign: Dictionary, used: Dictionary, best: Dictionary) -> void:
	if assign.size() > best.size():
		best.clear()
		for k in assign:
			best[k] = assign[k]
	if idx >= order.size():
		return
	var u: String = str(order[idx])
	for tid in (cand.get(u, []) as Array):
		var sid: String = str(tid)
		if used.has(sid):
			continue
		used[sid] = true
		assign[u] = sid
		_match_bt(order, idx + 1, cand, assign, used, best)
		assign.erase(u)
		used.erase(sid)
		# 已找到覆盖全部单位的匹配，无需再搜
		if best.size() >= order.size():
			return


## 枚举前 limit 套"覆盖全部单位"的匹配，供 roll 挑选冗余度最高的一套。
## 只保留完整匹配（assign.size()==units.size()），避免半匹配混入。
func _enumerate_matchings(units: Array, cand: Dictionary, limit: int) -> Array:
	var order := _sorted_by_candidate_count(units, cand)
	var results: Array = []
	var assign: Dictionary = {}
	var used: Dictionary = {}
	_enum_bt(order, 0, cand, assign, used, results, limit)
	return results


func _enum_bt(order: Array, idx: int, cand: Dictionary, assign: Dictionary, used: Dictionary, results: Array, limit: int) -> void:
	if results.size() >= limit:
		return
	if idx >= order.size():
		if assign.size() == order.size():
			results.append(assign.duplicate())
		return
	var u: String = str(order[idx])
	for tid in (cand.get(u, []) as Array):
		var sid: String = str(tid)
		if used.has(sid):
			continue
		used[sid] = true
		assign[u] = sid
		_enum_bt(order, idx + 1, cand, assign, used, results, limit)
		assign.erase(u)
		used.erase(sid)
		if results.size() >= limit:
			return


## 一套匹配中，每张技能卡可被几个"已选单位"装备。
## 返回 min_cover（最窄那张卡的单位数），越大表示每张卡的选择越多。
func _matching_min_cover(matching: Dictionary, all_units: Array) -> int:
	var skills: Array = []
	for u in matching:
		skills.append(str(matching[u]))
	if skills.is_empty():
		return 0
	var min_cover: int = 9999
	for sid in skills:
		var data := TalentManager.get_talent_data(sid)
		var cover: int = 0
		if data:
			for u in all_units:
				if TalentManager.is_talent_compatible_with_unit(str(sid), str(u)):
					cover += 1
		min_cover = mini(min_cover, cover)
	return min_cover


## 从当前队伍找单位数据（roll 时排除第 1 格已被占用的单位）
func _find_party_unit(unit_key: String) -> UnitData:
	for ud in GameState.party:
		if ud != null and UnitDataManager.normalize_unit_key(ud.unit_name) == unit_key:
			return ud
	return null


## ★ v6.71：该单位是否还能接受一次 roll 落位。
##   开局 slot0 是基础技能（可替换）；一旦落过 roll（soul_skill 替换 或 basic_attack 强化）
##   就不再接受第二次。basic_attack 不占 slot0，但用 basic_enhancements 标记"已 roll 过"。
## ★ v7.19：名字沿用历史，实际语义 = "该单位本次 roll 机会是否未用"。
##   roll 已不再替换技能位（只加普攻强化），故判断依据改为 basic_enhancements 是否为空。
func is_skill_slot_replaceable(unit: UnitData) -> bool:
	if unit == null:
		return false
	# 已用 basic_attack 模板强化过普攻 → 本次 roll 机会已用
	if not unit.basic_enhancements.is_empty():
		return false
	if unit.talent_slots.is_empty() or unit.talent_slots[0] == null:
		return true
	var inst = unit.talent_slots[0]
	if inst is TalentInstance:
		return (inst as TalentInstance).is_base
	return false


func _has_empty_skill_slot(unit_key: String) -> bool:
	var ud := _find_party_unit(unit_key)
	if ud == null:
		return true   # 找不到数据时保持旧行为，避免误伤其他调用
	return is_skill_slot_replaceable(ud)


## roll count 次主动技能：先按单位做匹配，保证存在一套"每个单位各得一个可装备技能"的分配，
## 再把这套技能打乱顺序返回。杜绝"roll 出无人能装的技能 → 跳过 → 单位无技能"。
func roll_active_skills(unit_names: Array, count: int = 3, unit_data_override: Array = []) -> Array:
	TalentManager.load_talent_data()
	var units: Array = []
	for uname in unit_names:
		var key := UnitDataManager.normalize_unit_key(str(uname))
		# ★ v6 修复：默认词条/旧档可能占住第 1 格，这类单位不能参与 roll 匹配，
		#   否则会 roll 出一个"唯一兼容者技能格已满"的死卡。
		# ★ v6.16：Arena 单单位注入——用注入对象的槽位状态，不从 GameState.party 查，
		#   避免主线队伍里同名单位已占格导致竞技场单位被误排除（空池秒关）。
		var slot_free: bool = true
		if not unit_data_override.is_empty():
			for ud in unit_data_override:
				if ud != null and UnitDataManager.normalize_unit_key(str(ud.unit_name)) == key:
					slot_free = is_skill_slot_replaceable(ud)   # ★ v6.71：基础技能槽可被 roll 替换
					break
		else:
			slot_free = _has_empty_skill_slot(key)
		if not units.has(key) and slot_free:
			units.append(key)

	var cand: Dictionary = {}
	for u in units:
		cand[u] = _compatible_active_skills(str(u))

	# ★ v6.17：不再取"第一套"完美匹配（那会组成紧耦合技能集，每张卡只有一个落点）。
	#   枚举多套完整匹配，挑"最窄技能卡也能被最多单位装备"的一套，
	#   让每张 roll 出的技能卡都有更多可选单位，同时仍保证无人无技能。
	var candidates: Array = _enumerate_matchings(units, cand, 240)
	var assign: Dictionary = {}
	if candidates.is_empty():
		assign = _match_units_to_skills(units, cand)
	else:
		var best_cover: int = -1
		var best_idx: int = 0
		for i in range(candidates.size()):
			var m: Dictionary = candidates[i]
			var cover: int = _matching_min_cover(m, units)
			if cover > best_cover:
				best_cover = cover
				best_idx = i
		assign = candidates[best_idx]

	var result: Array = []
	for u in assign:
		result.append(str(assign[u]))
	result.shuffle()
	if result.size() > count:
		result = result.slice(0, count)
	# ★ v6.70 方案E：软保底——开局技能最后一次 roll 优先保证至少一张能衔接
	#   已有消费链的技能（流派倾向 ∈ 队伍已觉醒流派）。仅窗口期内、且未满足时替换末张。
	if _pity_skill_last_guarantee and _is_pity_window() and result.size() > 0:
		var owned: Dictionary = _owned_school_set()
		var has_chain: bool = false
		for tid in result:
			var s: String = get_school_of_skill(str(tid))
			if s != "" and owned.has(s):
				has_chain = true
				break
		if not has_chain and not owned.is_empty():
			# 末张对应的落位单位必须仍兼容替换技能，避免保底制造死卡。
			var last_sid: String = str(result[result.size() - 1])
			var target_key: String = ""
			for u in assign:
				if str(assign[u]) == last_sid:
					target_key = str(u)
					break
			var rep: String = _find_chain_skill(owned, [target_key] if target_key != "" else units, result)
			if rep != "" and not result.has(rep):
				result[result.size() - 1] = rep
	return result


## ★ v6.70：找一个流派倾向属于已觉醒流派、且兼容本次 roll 单位的技能（软保底替换用）。
func _find_chain_skill(owned: Dictionary, units: Array, exclude: Array) -> String:
	TalentManager.load_talent_data()
	var fallback: String = ""
	for tid in TalentManager._talent_db.keys():
		var sid: String = str(tid)
		if exclude.has(sid):
			continue
		var data: TalentData = TalentManager._talent_db[tid]
		if data == null or not data.is_active_skill:
			continue
		var s: String = get_school_of_skill(sid)
		if s == "" or not owned.has(s):
			continue
		for u in units:
			var key: String = str(u)
			if TalentManager.is_talent_compatible_with_unit(sid, key) \
					and _skill_cost_allowed_for_unit(sid, key):
				return sid
		if fallback == "":
			fallback = sid
	return fallback




## ★ v6.18：贴合"老虎机逐轮重 roll"模型的落位判定。
## 当前 SkillRollUI 每轮都从全体技能池重新 roll（不是一次性发完固定几张），
## 因此落位时不必用"剩余那几张固定技能"去精确覆盖——那是旧模型的过紧约束，
## 会把每张技能卡的可落位单位压到只剩 1 个（1 对 1）。
## 新口径：只要 ①目标兼容且第 1 格空；②把该技能给目标后，
## 其余每个空槽单位在"全体技能池"里都能分到一个互不相同的可装备技能（二分匹配），
## 就允许落位。这样每张卡通常有 2~4 个可选单位，同时仍杜绝任何单位最终无技能。
func can_place_with_future(unit: UnitData, talent_id: String, remaining_unit_names: Array) -> bool:
	if not can_place_skill(unit, talent_id):
		return false
	# 剩余单位（排除当前目标）
	var left_units: Array = []
	for un in remaining_unit_names:
		var key := UnitDataManager.normalize_unit_key(str(un))
		if key != UnitDataManager.normalize_unit_key(unit.unit_name):
			left_units.append(key)
	if left_units.is_empty():
		return true
	# 从全体主动技能池为每个剩余单位建候选（当前技能已被目标占用，排除掉）
	var all_pool: Array = _all_active_skill_ids()
	var cand: Dictionary = {}
	for u in left_units:
		var lst: Array = []
		for sid in all_pool:
			if str(sid) == talent_id:
				continue
			if str(u) in _compatible_units_of(str(sid)) \
					and _skill_cost_allowed_for_unit(str(sid), str(u)):
				lst.append(str(sid))
		cand[u] = lst
	var assign := _match_units_to_skills(left_units, cand)
	return assign.size() >= left_units.size()


## 全体主动技能 id（去重）
func _all_active_skill_ids() -> Array:
	TalentManager.load_talent_data()
	var out: Array = []
	for tid in TalentManager._talent_db.keys():
		var data := TalentManager._talent_db[tid] as TalentData
		if data and data.is_active_skill and not out.has(str(data.id)):
			out.append(str(data.id))
	return out


func _compatible_units_of(talent_id: String) -> Array:
	var data := TalentManager.get_talent_data(talent_id)
	if data == null:
		return []
	var cu: Array = data.compatible_units if data.compatible_units != null else []
	# ★ v6.66：全技能通用——兼容列表为空的主动技能视为全部玩家单位可装。
	if cu.is_empty() and data.is_active_skill:
		return ["swordsman", "mage", "cleric", "armored", "archer",
				"spearman", "pegasus", "axeman", "dragonborn"]
	return cu


## ★ v6.66 旧规则：费用3技能只配阈值≥4的单位（快爆型阈值3单位永远在爆发态，
##   费用3技能会让它失去"普通释放窗口"，故从这类单位的 roll 池排除）。
## ★ v6.72d：按需求取消该过滤——初始 roll 的所有主动技能对全部单位开放，
##   飞马/法师/龙裔（阈值3）也能 roll 到费用3技能。保留函数签名兼容现有调用点。
func _skill_cost_allowed_for_unit(_talent_id: String, _unit_key: String) -> bool:
	return true


## 某技能对某单位是否可落位（兼容 + 该单位尚未占用第 1 技能格）
func can_place_skill(unit: UnitData, talent_id: String) -> bool:
	if not unit:
		return false
	var adv := str(unit.advanced_class)
	if not TalentManager.is_talent_compatible_with_unit(talent_id, unit.unit_name, adv):
		return false
	# ★ v6.66：费用3技能不落阈值3（快爆）单位
	var key := UnitDataManager.normalize_unit_key(str(unit.unit_name))
	if not _skill_cost_allowed_for_unit(talent_id, key):
		return false
	# ★ v6.71：anchor=basic_attack 的模板只做普攻强化（被动），不占技能位，
	#   但仍要求该单位的本次 roll 机会未用（避免同一单位被 roll 两次）。
	var tdata := TalentManager.get_talent_data(talent_id)
	var anchor : String = tdata.get_anchor() if tdata else "soul_skill"
	if anchor == "basic_attack":
		return is_skill_slot_replaceable(unit) and not unit.basic_enhancements.has(talent_id)
	# 第 1 格为空或仍是基础魂火技能 = 可被 roll 强化/替换
	return is_skill_slot_replaceable(unit)


## ★ v7.19：把 roll 到的技能落到单位——【只给普攻强化/被动，不再替换固定魂火技能】。
##   单位魂火技能(base_soul_skill)现在是固定的（剑舞/陨石球/狙击…），
##   开局 roll 出的技能无论原锚点是 soul_skill/basic_attack/both，一律只记入
##   basic_enhancements（普攻被动强化），不写 talent_slots[0]。
func place_skill(unit: UnitData, talent_id: String) -> bool:
	if not can_place_skill(unit, talent_id):
		return false
	# 所有锚点统一：只记入被动增强列表，基础魂火技能槽保持固定不变
	if not unit.basic_enhancements.has(talent_id):
		unit.basic_enhancements.append(talent_id)
	return true


# ============================================================
#  战后防具 roll
# ============================================================

func get_roll_cost(roll_count_in_session: int) -> int:
	# ★ v8.x：防具 roll 用独立曲线（roll_base_cost/roll_step），不再与魂栈刷新共用 base_reset_cost/reset_step。
	#   首次固定 first_roll_cost；第 N 次（N≥2）= base + step*(N-2)，即 n=1 时为 base。
	var base := int(_shop.get("roll_base_cost", FALLBACK_ROLL_BASE))
	var step := int(_shop.get("roll_step", FALLBACK_ROLL_STEP))
	var first := int(_shop.get("first_roll_cost", FIRST_ROLL_COST))
	var n := maxi(0, roll_count_in_session)
	#   _roll_count 是 ArmorRollUI 的场结算内成员，UI 关闭即销毁，天然实现"离开结算重置"。
	# ★ 定额筹码：价格恒等于首次价（"无论转多少次，价钱都像第一次那样诚实"）
	var sm: Dictionary = GameState.get_slot_machine_relic_effects()
	var cost : float
	if n == 0:
		cost = float(first)
	elif bool(sm.get("roll_no_price_growth", false)):
		cost = float(first)
	else:
		cost = float(base + step * (n - 1))
	# ★ 节俭之轮：花费 -N（效果值存 0.2 表示 20%）
	var discount := float(sm.get("roll_cost_discount", 0.0))
	if discount > 0.0:
		cost *= (1.0 - clampf(discount, 0.0, 0.9))
	# ★ v6.65：经济上限——任何折扣后成本仍 ≥30G（防止集齐经济遗物后无限廉价 roll）。
	var floor_cost := int(_shop.get("roll_cost_floor", FALLBACK_ROLL_COST_FLOOR))
	return maxi(floor_cost, int(round(cost)))


## ★ v6.59：老虎机遗物——每次 roll 后的金币返还（ArmorRollUI 调用）
func get_roll_gold_rebate(cost_paid: int) -> int:
	var sm: Dictionary = GameState.get_slot_machine_relic_effects()
	var rate := float(sm.get("roll_gold_rebate", 0.0))
	if rate <= 0.0: return 0
	return maxi(0, int(round(float(cost_paid) * clampf(rate, 0.0, 1.0))))


## ★ v6.72：防具 roll 品质升级用独立曲线 roll_upgrade_costs，
##   与魂栈商店等级 upgrade_costs 分离（后者保持不变）。
func get_upgrade_cost(quality_level: int) -> int:
	var costs: Array = _shop.get("roll_upgrade_costs", FALLBACK_ROLL_UPGRADE_COSTS)
	if quality_level < 0 or quality_level >= costs.size():
		return -1
	return int(costs[quality_level])


## 按品质权重表抽一个品质；quality_level 为 0..5 级
func roll_quality(quality_level: int) -> String:
	var lv := clampi(quality_level, 0, _quality_weights.size() - 1)
	var weights: Dictionary = (_quality_weights[lv] as Dictionary).duplicate()
	# ★ v6.59：命运透镜——高品质权重翻倍（rare/epic/legendary）
	# ★ v8.x：倍率 = 1 + roll_high_quality_boost（未精炼 1 → ×2；精炼 2 → ×3）
	var sm: Dictionary = GameState.get_slot_machine_relic_effects()
	var hq_boost : int = int(sm.get("roll_high_quality_boost", 0))
	if hq_boost > 0:
		for hq in ["rare", "epic", "legendary"]:
			if weights.has(hq):
				weights[hq] = int(weights[hq]) * (1 + hq_boost)
	var total := 0
	for q in weights:
		total += int(weights[q])
	if total <= 0:
		return "common"
	var pick := randi() % total
	var acc := 0
	for q in QUALITY_CAP:
		acc += int(weights.get(q, 0))
		if pick < acc:
			return q
	return "common"


## roll 一件防具，返回 {item_id, quality, school, name, mechanic}
## ★ v6.70：新局重置软保底计数（不写存档）。
func reset_soft_pity() -> void:
	_armor_no_new_school_streak = 0

## ★ v6.70：软保底窗口——仅当前天数 <= max_day 时生效（第一天到第二天之间）。
func _is_pity_window() -> bool:
	if _pity_max_day <= 0:
		return true
	return GameState.current_day <= _pity_max_day

## ★ v6.70：队伍已觉醒流派集合（从 UnitData.mechanisms 读取）。
##   ★ v6.71 修复：get_unit_mechanisms 返回 Array[Dictionary]，必须取 s["school"]，
##     旧代码 owned[str(s)] 把整个字典字符串化当 key，导致 owned.has("烈焰") 恒 false，
##     技能/防具两处软保底全部空转。
func _owned_school_set() -> Dictionary:
	var owned: Dictionary = {}
	for u in GameState.get_party_units():
		if u == null:
			continue
		for s in get_unit_mechanisms(u):
			if s is Dictionary:
				var school_name : String = str((s as Dictionary).get("school", ""))
				if school_name != "":
					owned[school_name] = true
	return owned

## ★ v8.x：队伍各流派当前件数（同流派并入计数累加），用于软保底判断「未满 3 件」。
func _school_progress_counts() -> Dictionary:
	var counts: Dictionary = {}
	for u in GameState.get_party_units():
		if u == null:
			continue
		for s in get_unit_mechanisms(u):
			if s is Dictionary:
				var school_name : String = str((s as Dictionary).get("school", ""))
				if school_name != "":
					counts[school_name] = int(counts.get(school_name, 0)) + int((s as Dictionary).get("count", 1))
	return counts

func roll_armor(quality_level: int) -> Dictionary:
	var quality := roll_quality(quality_level)
	# ★ v8.x（第22条）：防具模板自带品质档（common/rare/epic/legendary，各流派每档均有模板），
	#   先由品质曲线 roll 出品质，再只在该品质的模板池里抽防具——
	#   「升级品质」因此真正提高抽到高品级防具（更高词条档 + 更高倍率权重）的概率。
	#   若该品质无模板（如未解锁），依次向下回退到低一档，再兜底全池。
	var pools: Dictionary = {"common": [], "rare": [], "epic": [], "legendary": []}
	for iid in ItemManager.get_all_item_ids():
		var data: ItemData = ItemManager.get_item_data(iid)
		if not data:
			continue
		if (data.type == "armor" or data.equipment_slot == "armor") and not str(data.id).begins_with("melt_"):
			var q : String = str(data.quality)
			if not pools.has(q):
				q = "common"
			(pools[q] as Array).append(iid)
	var candidates: Array = []
	var q_order : Array = ["common", "rare", "epic", "legendary"]
	var qi : int = maxi(0, q_order.find(quality))
	for i in range(qi, -1, -1):
		if not (pools[q_order[i]] as Array).is_empty():
			candidates = (pools[q_order[i]] as Array).duplicate()
			if i != qi:
				quality = str(q_order[i])
			break
	if candidates.is_empty():
		for i in range(qi + 1, q_order.size()):
			if not (pools[q_order[i]] as Array).is_empty():
				candidates = (pools[q_order[i]] as Array).duplicate()
				quality = str(q_order[i])
				break
	if candidates.is_empty():
		return {}
	# ★ v6.70 方案E：软保底——连续 N 次未出新流派时，给"队伍尚未觉醒流派"的防具加权。
	#   隐藏概率修正，不改 UI 文案与规则表述；窗口仅在 max_day 之前。
	var weighted: Array = []
	var pity_active: bool = _is_pity_window() and _armor_no_new_school_streak >= _pity_armor_miss_threshold
	var owned_schools: Dictionary = _owned_school_set()
	# ★ v8.x：软保底目标与套装目标对齐——未拥有 或 已拥有但未满 3 件的流派都算「有成长空间」
	var school_counts: Dictionary = _school_progress_counts()
	if pity_active:
		for iid in candidates:
			var d: ItemData = ItemManager.get_item_data(iid)
			if d == null:
				continue
			# ★ v7.31：固定效果体系——流派由防具 tags 决定
			var pool_tags: Array = d.tags
			var fresh: bool = false
			for t in pool_tags:
				if is_school(str(t)) and int(school_counts.get(str(t), 0)) < 3:
					fresh = true
					break
			if fresh:
				for _w in range(int(_pity_armor_boost_mult * 2.0)):
					weighted.append(iid)
			else:
				weighted.append(iid)
	var item_id: String = ""
	if weighted.is_empty():
		item_id = str(candidates[randi() % candidates.size()])
	else:
		item_id = str(weighted[randi() % weighted.size()])
	var idata : ItemData = ItemManager.get_item_data(item_id)
	# ★ v7.68：每件防具 1 个词条槽，品质决定词条档 C/R/E/L；流派优先由词条 tags 判定。
	# ★ v8.x：词条池 = 该防具流派标签对应的词条池（当前 build 的词条随机出现），
	#   不传 allowed_schools，避免「异常词条永远优先」导致其余流派词条永远抽不到。
	var affixes : Array = []
	if idata != null and idata.type == "armor":
		affixes = AffixManager.roll_affixes(quality, idata.tags, [], [], quality_level)
	var school := get_school_of_affixes(affixes, item_id)
	# 更新连续未出新流派计数
	if school != "" and not owned_schools.has(school):
		_armor_no_new_school_streak = 0
	else:
		_armor_no_new_school_streak += 1
	return {
		"item_id": item_id,
		"quality": quality,
		"school": school,
		"affixes": affixes,
		"name": idata.name if idata != null else item_id,
		"mechanic": get_school_mechanic(school),
	}


## v6.3：给老虎机提供一池可选防具（每个条目都是一次合法 roll 结果）
func get_armor_roll_pool(quality_level: int, count: int = 8) -> Array:
	var entries: Array = []
	var seen: Dictionary = {}
	var guard: int = 0
	while entries.size() < count and guard < count * 20:
		guard += 1
		var rolled: Dictionary = roll_armor(quality_level)
		if rolled.is_empty():
			break
		var iid := str(rolled.get("item_id", ""))
		if seen.has(iid):
			continue
		seen[iid] = true
		var data: ItemData = ItemManager.get_item_data(iid)
		var school := str(rolled.get("school", ""))
		var color := Color(0.82, 0.82, 0.86)
		if school != "":
			color = get_school_color(school)
		var quality := str(rolled.get("quality", "common"))
		# ★ v6.20：轮盘符号直接带流派文字 —— 玩家转动时就能看到"哪个流派"，
		#   配合流派色（color）形成文字+颜色双重识别，避免"铁甲"这类看不出流派的名字。
		var base_name := str(rolled.get("name", iid))
		var display_name := ("【%s】%s" % [school, base_name]) if school != "" else base_name
		entries.append({
			"id": iid,
			"item_id": iid,
			"name": display_name,
			"quality": quality,
			"school": school,
			"mechanic": str(rolled.get("mechanic", "")),
			# ★ v7.68：轮盘候选必须携带本次 roll 的词条，领取/落位沿用同一组，避免预览与实例不一致。
			"affixes": (rolled.get("affixes", []) as Array).duplicate(true),
			"color": color,
			"icon": data.icon if data != null else null,
		})

	# ★ v6.59：流派罗盘——目标流派条目在池里重复 N 份，提高轮盘停在该流派的概率
	var sm: Dictionary = GameState.get_slot_machine_relic_effects()
	var boost := float(sm.get("roll_school_boost", 0.0))
	var target_school := str(sm.get("roll_school_target", ""))
	if boost > 0.0 and target_school != "":
		var extra_count := clampi(int(boost), 1, 4)
		var originals : Array = entries.duplicate()
		for e in originals:
			if str(e.get("school", "")) == target_school:
				for _i in range(extra_count):
					if entries.size() >= count * 3: break
					entries.append((e as Dictionary).duplicate(true))

	# ★ v6.34：品质保底——若整池全是 common，强制把第一个条目替换为一件 rare+ 防具，
	#   避免早期 8 个候选全是 Lv 上限低的价值重复项。重 roll 保证 item_id 与 quality 一致。
	var has_high: bool = false
	for e in entries:
		if str(e.get("quality", "common")) != "common":
			has_high = true
			break
	if not has_high and not entries.is_empty():
		var hi: Dictionary = {}
		for attempt in range(30):
			var q: String = ["rare", "epic", "legendary"][randi() % 3]
			var r: Dictionary = roll_armor(_quality_index_for(q))
			if not r.is_empty() and str(r.get("quality", "common")) != "common" and not seen.has(str(r.get("item_id", ""))):
				hi = r
				break
		if not hi.is_empty():
			var hd: ItemData = ItemManager.get_item_data(str(hi.get("item_id", "")))
			var hs: String = str(hi.get("school", ""))
			var hcolor := get_school_color(hs) if hs != "" else Color(0.82, 0.82, 0.86)
			entries[0] = {
				"id": str(hi.get("item_id", "")),
				"item_id": str(hi.get("item_id", "")),
				"name": ("【%s】%s" % [hs, str(hi.get("name", ""))]) if hs != "" else str(hi.get("name", "")),
				"quality": str(hi.get("quality", "rare")),
				"school": hs,
				"mechanic": str(hi.get("mechanic", "")),
				"affixes": (hi.get("affixes", []) as Array).duplicate(true),
				"color": hcolor,
				"icon": hd.icon if hd != null else null,
			}
	return entries


## 品质字符串 → quality_level 索引（用于保底重 roll）
func _quality_index_for(q: String) -> int:
	match q:
		"rare": return 2
		"epic": return 4
		"legendary": return 5
	return 0


## 重铸流派：保留品质与词条，只改流派。返回新的 school。
# ============================================================
#  遗物生命周期（光环并入）
# ============================================================

## relic / aura id → "persistent" | "consumable"
## 口径：只有直接产出魂火的原光环做消耗型，其余全部持续型。
const CONSUMABLE_RELICS: Array = ["aura_ember", "aura_cycle"]


func get_relic_lifetime(relic_id: String) -> String:
	var data: Dictionary = RelicManager.get_relic_data(relic_id)
	var lt := str(data.get("lifetime", ""))
	if lt == "persistent" or lt == "consumable":
		return lt
	return "consumable" if CONSUMABLE_RELICS.has(relic_id) else "persistent"


func is_consumable_relic(relic_id: String) -> bool:
	return get_relic_lifetime(relic_id) == "consumable"
