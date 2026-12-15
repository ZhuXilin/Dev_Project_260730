extends Node

## ★ v7.80：武器品质/QUALITY_MULT 整套删除，原倍率已并入 unit_data.json 的 modifier。
## ★ v7.31：升级层级倍率（与稀有度解耦，只乘防御基础值，不改效果身份）。0=普通 1=金 2=钻
var UPGRADE_TIER_MULT : Dictionary = {"0":1.0,"1":1.5,"2":2.0}
# ★ v7.17：裸暴击常量已删——暴击率只来自遗物/防具词条 crit_chance + crit天赋 + 首攻必暴击。
var CRIT_DAMAGE_MULT : float = 1.5
var CRIT_DAMAGE_CAP : float = 2.0
var REDUCTION_CAP : float = 0.75
var MIN_DAMAGE_FLOOR : float = 0.10
# ★ v7.84：追击阈值 4→2，配合 v7.84 敏捷梯队（玩家 2~10 / Boss 4~12）让高敏普遍追击低敏。
var FOLLOW_UP_DEX_GAP : int = 2
# ★ v7.11：FOLLOW_UP_DAMAGE_MULT(0.6) 已废弃——追加攻击伤害完全等同主攻击，不打折。

## ★ v7.16：技能范围格工具——十字5格 / 九宫格9格 / 直线3格（含目标格）。
## ★ v7.26：实现已抽离到 AreaCells.get_cells；此处保留为转发壳，兼容 DragMoveController 等外部调用。
func get_area_cells(center: Vector2i, area: int, from_cell: Vector2i = Vector2i(-999,-999)) -> Array[Vector2i]:
	return AreaCells.get_cells(center, area, from_cell)


var DOUBLE_ATTACK_MULT : Array = [0.8, 0.9, 1.0]
var BLEED_DAMAGE_PERCENT : Array = [0.15, 0.20, 0.25]
var BLEED_MAX_STACKS : int = 5
var SPELL_CHAIN_MULT : Array = [0.8, 0.9, 1.0]
var COUNTER_BOOST_MULT : Array = [1.5, 1.75, 2.0]
var HEAL_BOOST_MULT : Array = [1.3, 1.5, 1.7]
var LIFESTEAL_PERCENT : Array = [0.2, 0.3, 0.4]
var COMBO_MULT_PER_HIT : Array = [0.15, 0.25, 0.35]
var BLOOD_RAGE_HEAL_PERCENT : Array = [0.15, 0.20, 0.25]
var ZEAL_PER_STACK : Array = [0.10, 0.15, 0.20]
var ZEAL_MAX_STACKS : int = 5

# ★ v6.71：Build 觉醒技已删除（其流派全场质变由魂火爆发 + unit 身份 burst_trait 接管）

const PERFORMANCE_DURATION : float = 0.5
const LUNGE_DURATION : float = 0.15
const PRE_DAMAGE_DELAY : float = 0.10
const POST_DAMAGE_DELAY : float = 0.28
const EXTRA_HIT_DELAY : float = 0.15
const POSITION_POPUP_DELAY : float = 0.30   # 击退二次伤害跳字比主伤害晚一拍，顺序显示
const POSITION_POPUP_GAP : float = 0.15     # 多个位置后果跳字之间的间隔

const DEBUG_DAMAGE_LOG : bool = true

# ★ v8.x：核心特性范围光环常量（实时按站位查询，不写单位字段）
const AURA_BULWARK_REDUCTION : float = 0.15    # 壁垒：相邻友军通用减伤
const AURA_DRAGON_MIGHT_PENALTY : float = 0.10 # 龙威：相邻敌方攻击削减


## ★ v8.x：实时查询单位当前从「壁垒」光环获得的通用减伤。
##   遍历战场单位，若 defender 相邻有存活的我方重甲（bulwark）即返回 0.15（多源不叠加）。
##   只处理战场 Unit（有 grid_cell + unit_stats.team_id）；竞技场/模拟器的 UnitData 不走这里。
##   ★ 纯查询、不读实例字段 → 声明为 static；外部（StatusManager 的静态推导）必须用
##     `preload(CombatManager.gd).xxx()` 形式静态调用，避免 STATIC_CALLED_ON_INSTANCE。
static func get_core_aura_damage_reduction(defender) -> float:
	if defender == null or not (defender is Unit): return 0.0
	var us : UnitData = (defender as Unit).unit_stats
	if us == null or us.team_id != 0: return 0.0
	var dirs = [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]
	for d in dirs:
		var near : Unit = UnitManager.get_unit_at_cell((defender as Unit).grid_cell + d)
		if near and is_instance_valid(near) and near.hit_points > 0 \
			and near != defender and near.has_core_trait("bulwark") \
			and near.unit_stats != null and near.unit_stats.team_id == 0:
			return AURA_BULWARK_REDUCTION
	return 0.0


## ★ v8.x：实时查询单位当前从「龙威」光环获得的攻击削减（返回负数，直接加进攻击倍率）。
##   敌方单位相邻有存活的我方龙裔（dragon_might）即返回 -0.10（多源不叠加）。
##   ★ 同 get_core_aura_damage_reduction：纯查询 → static，外部走脚本类静态调用。
static func get_core_aura_attack_penalty(attacker) -> float:
	if attacker == null or not (attacker is Unit): return 0.0
	var us : UnitData = (attacker as Unit).unit_stats
	if us == null or us.team_id != 1: return 0.0
	var dirs = [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]
	for d in dirs:
		var near : Unit = UnitManager.get_unit_at_cell((attacker as Unit).grid_cell + d)
		if near and is_instance_valid(near) and near.hit_points > 0 \
			and near.has_core_trait("dragon_might") \
			and near.unit_stats != null and near.unit_stats.team_id == 0:
			return -AURA_DRAGON_MIGHT_PENALTY
	return 0.0

# ★ v7.24：灰烬地块已抽离到 AshTileSystem；此引用保持外部调用兼容（同一 Dictionary 实例）
var ash_tiles : Dictionary = AshTileSystem.tiles

func _ready():
	reload_config()
	# ★ v7.24：确保 ash_tiles 与 AshTileSystem 是同一 Dictionary 实例（不依赖 autoload 初始化顺序）
	ash_tiles = AshTileSystem.tiles
	# ★ v7.24：灰烬地块击杀由 AshTileSystem 发信号，统一走这里结算（复用 _on_kill + 注销）
	if not AshTileSystem.tile_kill_requested.is_connected(_on_ash_tile_kill):
		AshTileSystem.tile_kill_requested.connect(_on_ash_tile_kill)


func _on_ash_tile_kill(killer, victim) -> void:
	if not is_instance_valid(victim): return
	if killer is Unit and is_instance_valid(killer as Unit) and not _try_boss_revive(victim, killer as Unit):
		_on_kill(killer as Unit, victim)
	UnitManager.unregister_unit(victim)
	victim.queue_free()

func reload_config():
	var cfg := GameConfigManager.get_file("combat_config.json")
	UPGRADE_TIER_MULT = cfg.get("upgrade_tier_mult", UPGRADE_TIER_MULT).duplicate()
	CRIT_DAMAGE_MULT = float(cfg.get("crit_damage_mult", CRIT_DAMAGE_MULT))
	CRIT_DAMAGE_CAP = float(cfg.get("crit_damage_cap", CRIT_DAMAGE_CAP))
	REDUCTION_CAP = float(cfg.get("reduction_cap", REDUCTION_CAP))
	MIN_DAMAGE_FLOOR = float(cfg.get("min_damage_floor", MIN_DAMAGE_FLOOR))
	FOLLOW_UP_DEX_GAP = int(cfg.get("follow_up_dex_gap", FOLLOW_UP_DEX_GAP))

	var tp : Dictionary = cfg.get("talent_params", {})
	DOUBLE_ATTACK_MULT = tp.get("double_attack_mult", DOUBLE_ATTACK_MULT).duplicate()
	BLEED_DAMAGE_PERCENT = tp.get("bleed_damage_percent", BLEED_DAMAGE_PERCENT).duplicate()
	BLEED_MAX_STACKS = int(tp.get("bleed_max_stacks", BLEED_MAX_STACKS))
	SPELL_CHAIN_MULT = tp.get("spell_chain_mult", SPELL_CHAIN_MULT).duplicate()
	COUNTER_BOOST_MULT = tp.get("counter_boost_mult", COUNTER_BOOST_MULT).duplicate()
	HEAL_BOOST_MULT = tp.get("heal_boost_mult", HEAL_BOOST_MULT).duplicate()
	LIFESTEAL_PERCENT = tp.get("lifesteal_percent", LIFESTEAL_PERCENT).duplicate()
	COMBO_MULT_PER_HIT = tp.get("combo_mult_per_hit", COMBO_MULT_PER_HIT).duplicate()
	BLOOD_RAGE_HEAL_PERCENT = tp.get("blood_rage_heal_percent", BLOOD_RAGE_HEAL_PERCENT).duplicate()
	ZEAL_PER_STACK = tp.get("zeal_per_stack", ZEAL_PER_STACK).duplicate()
	ZEAL_MAX_STACKS = int(tp.get("zeal_max_stacks", ZEAL_MAX_STACKS))

	print("[CombatManager] 已加载")


## ★ v7.08：爆发态的射程加成（弓手 +2）——与攻击判定/预览/面板共用同一口径。
func get_burst_range_bonus(unit: Unit) -> int:
	if unit == null or not is_instance_valid(unit) or unit.unit_stats == null:
		return 0
	if unit.unit_stats.team_id != 0:
		return 0
	if not SoulFireManager.is_bursting(unit.unit_stats.unit_name, unit.unit_stats.advanced_class):
		return 0
	var bt : Dictionary = SoulFireIdentity.get_burst_trait(
		unit.unit_stats.unit_name, unit.unit_stats.advanced_class)
	return int(bt.get("attack_range_bonus", 0))


func get_active_skill_range_bonus(unit: Unit) -> int:
	if unit == null: return 0
	var ready_skills : Array = TalentManager.get_ready_active_skills(unit)
	var bonus : int = 0
	for skill_id in ready_skills:
		var data = TalentManager.get_talent_data(skill_id)
		if data == null:
			continue
		# ★ v6.17：射程加成必须同时满足"技能就绪 + 魂火付得起"。
		#   旧实现只看就绪，导致魂火不足时预览显示"可攻击"（射程+2），
		#   松手后 _show_attack_menu 因 can_spend 过滤掉技能、普攻又被射程限制，
		#   total_options==0 只弹提示不攻击——表现为"拖拽攻击有时不生效"。
		#   这里与菜单的 can_spend 口径统一，魂火不足时不再虚增预览射程。
		if not SoulFireManager.can_spend(_get_active_skill_cost(data)):
			continue
		bonus = maxi(bonus, int(data.effect_params.get("range_bonus", 0)))
	return bonus


func get_attackable_targets(unit: Unit) -> Array:
	var s = unit.unit_stats
	if s == null or s.weapon_name == "": return []

	var max_range : int = s.attack_range + unit.bonus_attack_range
	var min_range : int = s.min_attack_range
	max_range += get_active_skill_range_bonus(unit)
	max_range += get_burst_range_bonus(unit)  # ★ v7.08：弓手爆发射程+2
	var is_healer = (s.weapon_category == "staff" or s.attack_style == "heal")

	var heal_targets : Array = []
	var attack_targets : Array = []
	for x in range(-max_range, max_range+1):
		for y in range(-max_range, max_range+1):
			var dist = abs(x) + abs(y)
			if dist < min_range or dist > max_range: continue
			var cell = unit.grid_cell + Vector2i(x, y)
			if cell.x < 0 or cell.x >= TerrainManager.grid_size.x or cell.y < 0 or cell.y >= TerrainManager.grid_size.y: continue
			var target = UnitManager.get_unit_at_cell(cell)
			if not target or target.hit_points <= 0: continue
			# ★ v7.22：猎杀者【隐藏】——上回合未攻击的单位本回合不可被单体发现/攻击
			#   （AOE 范围伤害走独立循环，不经过这里，仍能击中隐藏单位）
			if StatusManager.has(target, StatusManager.HIDE) and target.unit_stats.team_id != unit.unit_stats.team_id:
				continue
			if is_healer:
				if target.unit_stats.team_id == unit.unit_stats.team_id:
					heal_targets.append(target)
				else:
					attack_targets.append(target)
			else:
				if target.unit_stats.team_id != unit.unit_stats.team_id:
					attack_targets.append(target)

	if is_healer:
		var wounded = heal_targets.filter(func(t): return t.hit_points < t.unit_stats.max_hp)
		if not wounded.is_empty():
			wounded.sort_custom(func(a, b):
				return (a.unit_stats.max_hp - a.hit_points) > (b.unit_stats.max_hp - b.hit_points))
			return wounded
		if not attack_targets.is_empty():
			attack_targets.sort_custom(func(a, b):
				var da = abs(a.grid_cell.x - unit.grid_cell.x) + abs(a.grid_cell.y - unit.grid_cell.y)
				var db = abs(b.grid_cell.x - unit.grid_cell.x) + abs(b.grid_cell.y - unit.grid_cell.y)
				return da < db)
			return attack_targets
		return []

	attack_targets.sort_custom(func(a, b):
		var da = abs(a.grid_cell.x - unit.grid_cell.x) + abs(a.grid_cell.y - unit.grid_cell.y)
		var db = abs(b.grid_cell.x - unit.grid_cell.x) + abs(b.grid_cell.y - unit.grid_cell.y)
		return da < db)
	return attack_targets


func _is_magic_attack(s: UnitData) -> bool:
	if s == null: return false
	if s.attack_style == "magic": return true
	if s.weapon_category == "staff": return true
	if s.magic_attack.get("ignore_defense", false): return true
	return false


## ★ v6.91：全工程【唯一】减伤计算入口。
## 战场伤害、竞技场、模拟器、信息面板全部取这里的结果，不再各写一份。
## defender 可为 Unit（战场）或 UnitData（竞技场/模拟器）——同名字段鸭子类型读取，缺失按 0。
## current_hp：外部血量覆盖（模拟器用引擎维护的 _php/_ehp）；<0 时用 defender.hit_points。
## opts：
##   soulfire=false  关掉魂火燃烧态减伤（竞技场/模拟器无此系统）
##   terrain=false   关掉地形减伤（竞技场/模拟器无格子）
##   guard_self=false关掉守护自身减伤（UnitData 本就没有该字段，默认会按 0 处理）
##   extra_reduction 额外减伤（竞技场/模拟器把套装 defense_flat 折算后传入，避免改写持久 UnitData）
## 返回字典：各分项 + total（已 clamp 到 REDUCTION_CAP）。
func calculate_reduction(defender, is_magic: bool, current_hp: int = -1, opts: Dictionary = {}) -> Dictionary:
	var use_soulfire : bool = bool(opts.get("soulfire", true))
	var use_terrain : bool = bool(opts.get("terrain", true))
	var use_guard_self : bool = bool(opts.get("guard_self", true))
	var extra_reduction : float = float(opts.get("extra_reduction", 0.0))

	var armor_bonus : float = 0.0
	var affix_bonus : float = 0.0
	var slots = defender.get("armor_slots")
	if slots != null:
		for slot in slots:
			if slot == null:
				continue
			var d : ItemData = ItemManager.get_item_data(slot.item_id)
			if d:
				# ★ v7.69：防具品质只决定词条档，不影响基础防御；旧品质/升级防御倍率已移除。
				armor_bonus += d.get_defense_points(is_magic) * 0.01
	# ★ v8.x：铁壁改为百分比减伤词条（damage_reduction，按力量缩放），不再加基础防御点数
	affix_bonus += BuildManager.get_scaled_affix_total(defender, "damage_reduction") * 0.01

	var low_hp_bonus : float = 0.0
	var relic_reduce : float = _num(defender.get("relic_low_hp_damage_reduce"))
	if relic_reduce > 0.0:
		var hp : int = current_hp if current_hp >= 0 else _numi(defender.get("hit_points"))
		var hp_max : int = max(1, _numi(defender.get("max_hp")))
		if float(hp) / float(hp_max) < _num(defender.get("relic_low_hp_threshold")):
			low_hp_bonus = relic_reduce

	var buff_bonus : float = _num(defender.get("buff_magic_reduction" if is_magic else "buff_physical_reduction"))
	buff_bonus += _num(defender.get("buff_damage_reduction"))
	# ★ v8.x：壁垒范围光环按当前站位实时计算（通用减伤，物魔都吃）；离开范围立即归零。
	#   竞技场/模拟器传 UnitData，get_core_aura_damage_reduction 返回 0，自动跳过。
	buff_bonus += get_core_aura_damage_reduction(defender)
	# ★ v7.22：圣骑士【披甲】——物理减伤 +25%（常驻被动）
	if not is_magic and TalentManager.has_passive(defender, "pass_armor"):
		buff_bonus += float(TalentManager.get_passive_params(defender, "pass_armor").get("physical_reduction", 0.25))
	# ★ v8.x：初始魂火技能的「常驻被动减伤」统一从 base_soul_skill 的 effect_params 读取
	#   （slot0 固定装配即生效，不看魂火就绪；物减只挡物理、魔减只挡魔法）：
	#   重甲「砥石」物减 35%、枪兵「冲击」物减 20%；法师「陨石球」魔减 35%、牧师「群体治愈」魔减 30%、龙裔「龙息」魔减 30%。
	#   单位/UnitData（战场/竞技场/模拟器/面板）同源，不再针对某个技能 id 写死。
	if is_magic:
		buff_bonus += TalentManager.get_initial_passive_float(defender, "passive_magic_reduction")
	else:
		buff_bonus += TalentManager.get_initial_passive_float(defender, "passive_physical_reduction")
	var guard_self_bonus : float = 0.0
	if use_guard_self:
		guard_self_bonus = _num(defender.get("guard_self_dr"))

	var soulfire_bonus : float = 0.0
	# ★ v7.33：魂火是我方专属资源，敌方不吃魂火——减伤增益只在我方单位身上生效。
	if use_soulfire and SoulFireManager.is_unit_bursting(defender):
		var uname : String = ""
		var aclass : String = ""
		var us = defender.get("unit_stats")
		if us != null:
			uname = str(us.unit_name)
			aclass = str(us.advanced_class)
		else:
			uname = str(defender.get("unit_name"))
			aclass = str(defender.get("advanced_class"))
		var bt : Dictionary = SoulFireIdentity.get_burn_trait(uname, aclass)
		soulfire_bonus = float(bt.get("damage_reduction", 0.0))

	var terrain_bonus : float = 0.0
	if use_terrain:
		var cell = defender.get("grid_cell")
		if cell != null and cell.x >= 0 and cell.y >= 0:
			var td : Dictionary = TerrainManager.TERRAIN_DATA.get(TerrainManager.get_terrain(cell), {})
			terrain_bonus = float(td.get("magic_reduction" if is_magic else "physical_reduction", 0.0))

	var shred : float = 0.0
	if not is_magic:
		shred = _num(defender.get("buff_defense_shred"))

	var total : float = clampf(armor_bonus + affix_bonus + low_hp_bonus + buff_bonus \
		+ guard_self_bonus + soulfire_bonus + terrain_bonus + extra_reduction - shred, 0.0, REDUCTION_CAP)
	# ★ v7.69：原圣伤已并入【易伤】——目标处于易伤时减伤减半（不再归零），
	#   保留守护/减伤流派的收益，避免异常 Build 一家独大。
	# ★ v8.x：只有战场 Unit 才有状态字段；UnitData（竞技场/模拟器/装备面板）跳过，避免属性访问报错。
	if defender is Unit and StatusManager.has(defender, StatusManager.VULNERABLE):
		total *= StatusManager.VULNERABLE_REDUCTION_FACTOR
	return {
		"armor": armor_bonus, "affix": affix_bonus, "low_hp": low_hp_bonus,
		"buff": buff_bonus, "guard_self": guard_self_bonus, "soulfire": soulfire_bonus,
		"terrain": terrain_bonus, "shred": shred, "total": total
	}


static func _num(v) -> float:
	return float(v) if v != null else 0.0


static func _numi(v) -> int:
	return int(v) if v != null else 0


## 战场伤害链的薄包装——行为与旧 _calc_reduction 完全一致。
func _calc_reduction(defender: Unit, is_magic: bool) -> float:
	return calculate_reduction(defender, is_magic)["total"]


## ★ v8.x：真实伤害比例（0~1）——替代旧「穿透（物穿/魔穿）」概念。
##   口径：攻击时额外造成「攻击力 × 真实伤害比例」的真实伤害，**无视减伤**（不参与 (1-减伤) 计算）；
##   与主伤害同源结算（同样吃暴击倍率 / 易伤 / 冰封加成，同样被护盾与格挡吸收）。
##   来源：
##     1) 防具词条 physical_true_damage（破甲，暴击池，按力量缩放）/ magic_true_damage（咒破，冰冻池，按智力缩放）
##     2) 技能临时效果 effect_params.physical_true_damage / magic_true_damage（temp_*）
##     3) 转职被动 pass_crush（破甲）/ pass_silence（破魔）
##     4) 初始魂火技能常驻被动 passive_physical_true_damage / passive_magic_true_damage
func _calc_true_damage_ratio(attacker: Unit, is_magic: bool) -> float:
	if attacker == null:
		return 0.0
	var affix_td : float = 0.0
	if is_magic:
		affix_td = attacker.get_scaled_affix_value_float("magic_true_damage")
	else:
		affix_td = attacker.get_scaled_affix_value_float("physical_true_damage")

	var temp_td : float = attacker.temp_magic_true_damage if is_magic else attacker.temp_physical_true_damage

	var passive_td : float = 0.0
	var td_talent : String = "pass_silence" if is_magic else "pass_crush"
	var td_key : String = "magic_true_damage" if is_magic else "physical_true_damage"
	if TalentManager.has_passive(attacker, td_talent):
		passive_td = float(TalentManager.get_passive_params(attacker, td_talent).get(td_key, 0.0))
	# ★ v8.x：初始魂火技能常驻真实伤害（斧手「震地」20%、法师「陨石球」15%）
	passive_td += TalentManager.get_initial_passive_float(attacker, "passive_" + td_key)

	return clampf(affix_td + temp_td + passive_td, 0.0, 1.0)


func calculate_damage(attacker: Unit, defender: Unit, is_normal_attack: bool = true) -> int:
	var s = attacker.unit_stats
	if s.weapon_name == "": return 0

	var is_magic : bool = _is_magic_attack(s)
	# ★ v7.79：统一走 get_current_attack_base，攻击来源（属性/防具/魂火/遗物/buff）只维护一份。
	var total_attack : float = get_current_attack_base(attacker)
	# ★ v7.31：爆发态单位专属伤害倍率（斧手 ×1.25）——严格只作用于普攻。
	#   is_normal_attack 由调用方传入：execute_attack 传 not has_skill，技能传 false，
	#   技能伤害只吃技能自身 damage_mult，不再叠加身份爆发倍率。
	if is_normal_attack and SoulFireManager.is_unit_bursting(attacker):
		var bt : Dictionary = SoulFireIdentity.get_burst_trait(s.unit_name, s.advanced_class)
		var dm : float = float(bt.get("damage_mult", 1.0))
		if dm > 1.0:
			total_attack *= dm
	# ★ v8.x：飞马「俯冲之势」——本回合移动过后伤害 +20%（普攻与技能都吃，鼓励机动打法；站桩打不触发）
	if attacker is Unit and (attacker as Unit).has_moved:
		var mv_bonus : float = TalentManager.get_initial_passive_float(attacker, "passive_damage_after_move")
		if mv_bonus > 0.0:
			total_attack *= (1.0 + mv_bonus)

	var ignore_def : bool = s.magic_attack.get("ignore_defense", false)
	var effective_reduction : float = 0.0
	# ★ v8.x：真实伤害比例——额外造成「攻击力 × 该比例」的无视减伤伤害（替代旧「穿透扣减伤」）。
	var true_ratio : float = 0.0
	if not ignore_def:
		var reduction : float = _calc_reduction(defender, is_magic)
		effective_reduction = clampf(reduction, 0.0, 1.0)
		true_ratio = _calc_true_damage_ratio(attacker, is_magic)

	# ★ v7.22：普攻专属被动倍率（技能攻击不吃）——神射手【狙击】距离越远伤害越高；
	#   灰烬劈砍者【蓄力斩】上回合未攻击则本回合×1.5。
	var is_skill_atk : bool = bool(attacker.get_meta("skill_attack_active")) if attacker.has_meta("skill_attack_active") else false
	if not is_skill_atk:
		if TalentManager.has_passive(attacker, "pass_snipe"):
			var step : float = float(TalentManager.get_passive_params(attacker, "pass_snipe").get("range_damage_step", 0.1))
			var dist : int = absi(attacker.grid_cell.x - defender.grid_cell.x) + absi(attacker.grid_cell.y - defender.grid_cell.y)
			total_attack *= maxf(1.0, 1.0 + float(maxi(0, dist - 1)) * step)
		if TalentManager.has_passive(attacker, "pass_stockpile") and StatusManager.has(attacker, StatusManager.STOCKPILE):
			var sm : float = float(TalentManager.get_passive_params(attacker, "pass_stockpile").get("stockpile_multiplier", 1.5))
			total_attack *= sm

	# ★ v7.69：易伤独立状态——受到伤害 ×1.3（★ v8.x：×1.2，可与其他状态叠加）
	var vuln_mult : float = StatusManager.VULNERABLE_MULT if StatusManager.has(defender, StatusManager.VULNERABLE) else 1.0
	# ★ v8.x：对特定异常目标增伤——冰封（冻寒）/ 焚身+灼烧套（灼烧）/ 蚀骨（中毒），全部按百分比，不再有固定附加伤害
	var target_bonus : float = 0.0
	if StatusManager.has(defender, StatusManager.FROST):
		target_bonus += attacker.get_scaled_affix_value_float("frost_target_damage")
	if StatusManager.has(defender, StatusManager.BURN):
		target_bonus += attacker.get_scaled_affix_value_float("burn_target_damage")
		target_bonus += SetBonusManager.get_unit_set_effect_value(attacker, "burn_target_damage")
	if StatusManager.has(defender, StatusManager.POISON):
		target_bonus += attacker.get_scaled_affix_value_float("poison_target_damage")
	var damage_mult : float = vuln_mult * (1.0 + target_bonus)
	# ★ v8.x：真实伤害 = 攻击力 × true_ratio（无视减伤）；等价于 atk×(1-减伤)×mult + atk×true_ratio×mult。
	#   对零减伤目标真伤也全额生效（旧「穿透」在 减伤-穿透<0 时会被截断为 0 收益）。
	var damage_raw : float = total_attack * (1.0 - effective_reduction + true_ratio) * damage_mult
	var floor_raw : float = total_attack * MIN_DAMAGE_FLOOR * damage_mult
	var damage : int = max(1, int(max(damage_raw, floor_raw)))
	return damage


func _calculate_damage_ignore_defense(attacker: Unit, defender: Unit, _apply_heavy: bool = true) -> int:
	if attacker == null or defender == null:
		return 0
	var s = attacker.unit_stats
	if s.weapon_name == "": return 1

	# ★ v7.79：无视防御路径同样走统一攻击基数，避免漏掉 buff/遗物加成。
	var total_attack : float = get_current_attack_base(attacker)
	# ★ v7.59：易伤独立状态——无视防御路径同样吃 ×1.5
	var vuln_mult : float = StatusManager.VULNERABLE_MULT if StatusManager.has(defender, StatusManager.VULNERABLE) else 1.0
	return max(1, int(total_attack * vuln_mult))


## ★ v7.80：所有攻击伤害的统一攻击基数（主战场/竞技场/模拟器/面板/反应共用）。
##   口径：派生攻击(基础属性+防具属性+魂火爆发属性+遗物四维，品质已并入 modifier)
##         + buff_attack_flat (+ 魔攻时 buff_magic_attack_flat)
##         × (1 + buff_attack_percent + 攻击百分比词条)
##         × (1 + 有效力量 × relic_strength_scale_damage)
##   不含魂火 damage_mult（该倍率只加普攻，由调用方在技能倍率之外单独处理）。
##   ★ v8.x：词条不再加基础攻击点数，改为攻击百分比（锋锐 attack_percent）。
func get_current_attack_base(attacker: Unit) -> float:
	if attacker == null or attacker.unit_stats == null: return 0.0
	var s = attacker.unit_stats
	var total : float = s.compute_attack()
	total += float(attacker.buff_attack_flat)
	if _is_magic_attack(s):
		total += float(attacker.buff_magic_attack_flat)
	var atk_pct : float = attacker.buff_attack_percent + get_core_aura_attack_penalty(attacker) \
		+ BuildManager.get_scaled_affix_total(attacker, "attack_percent") / 100.0
	total *= (1.0 + atk_pct)
	if attacker.relic_strength_scale_damage > 0.0:
		total *= (1.0 + float(s.get_effective_attr("strength")) * attacker.relic_strength_scale_damage)
	return total


## ★ v7.17：暴击率只来自【遗物/防具词条 crit_chance】——
##   已移除裸暴击(基础5%+敏捷×0.5%+武器品质)，crit天赋走充能触发、首攻必暴击走遗物。
func _roll_crit(attacker: Unit) -> bool:
	# ★ v7.27：暴击流——暴击率按力量缩放（词条值×力量÷10）
	var chance : float = attacker.get_scaled_affix_value_float("crit_chance")
	# ★ v7.22：转职被动【斩杀】——暴击率 +25%（3个转职复用同一词条）
	if TalentManager.has_passive(attacker, "pass_execute"):
		chance += float(TalentManager.get_passive_params(attacker, "pass_execute").get("crit_chance", 0.25))
	# ★ v8.x：初始魂火技能常驻暴击率（剑士「剑心」+15%、弓手「鹰眼」+20%）
	chance += TalentManager.get_initial_passive_float(attacker, "passive_crit_chance")
	return randf() < chance


func _can_follow_up(attacker: Unit, defender: Unit) -> bool:
	if attacker == null or defender == null: return false
	if not _is_alive(defender): return false
	var atk_dex : int = attacker.unit_stats.get_effective_attr("dexterity")
	var def_dex : int = defender.unit_stats.get_effective_attr("dexterity")
	return atk_dex >= def_dex + FOLLOW_UP_DEX_GAP


func _get_active_skill_cost(sdata) -> int:
	if sdata == null: return SoulFireManager.COST_SKILL_MIN
	# ★ v6.72：优先读新字段 cost（兼容旧 effect_params.soul_fire_cost），
	#   让 v6.71 全量迁移的字段真正生效。
	if sdata is TalentData:
		var new_cost : int = (sdata as TalentData).get_cost()
		if new_cost > 0: return new_cost
	var ep : Dictionary = sdata.effect_params if sdata.effect_params else {}
	var explicit : int = int(ep.get("soul_fire_cost", 0))
	if explicit > 0: return explicit
	if sdata.effect_type == "heal": return SoulFireManager.COST_SKILL_MAX
	return SoulFireManager.COST_SKILL_MIN


## 主动技能结算：把就绪状态转为冷却。
## 魂火已在 execute_attack 技能确认时预扣（v5.9），此处不再重复扣，
## 否则会二次扣费、且被命中/击杀收益抵消成"看不到消耗"。
## 击杀 / 攻击者阵亡等分支会提前 return，必须在每条 return 路径显式调用，
## 否则技能不进冷却，可无限连发（v5.8 修复）。
func _settle_active_skill(attacker: Unit, skill_id: String, sdata) -> void:
	if skill_id == "" or sdata == null:
		return
	if is_instance_valid(attacker):
		TalentManager.consume_active_skill(attacker, skill_id)

func _try_boss_revive(defender : Unit, _attacker : Unit) -> bool:
	if not BossMechanicManager.on_boss_defeated(defender): return false
	SignalBus.request_screen_shake.emit(0.4, 8.0, Vector2.ZERO)
	return true


func execute_attack(attacker: Unit, defender: Unit, forced_skill_id: String = "") -> bool:
	# ★ v7.24：本回合已攻击标记（供蓄力斩/隐藏的"上回合未攻击"判定）
	if is_instance_valid(attacker):
		CombatStatus.on_attack(attacker)
		# ★ v8.x：技能驱动的累积施加（死亡枯萎等）每次攻击前先清空——
		#   上一次攻击残留会让普攻也带上枯萎。真正的写入在下面确定 active_skill_data 之后。
		attacker.remove_meta("skill_status_on_hit")
		attacker.remove_meta("skill_soh_applied")
	if attacker.get_equipped_weapon_id() == "":
		Globals.is_performing_action = false
		return false

	if defender.unit_stats.team_id == attacker.unit_stats.team_id:
		if attacker.get_weapon_type() != "staff":
			Globals.is_performing_action = false
			SoundManager.play_cancel_sound()
			SignalBus.request_hint_override.emit("不能攻击友军", 1.0)
			return false

	_face_each_other(attacker, defender)
	Globals.is_performing_action = true
	# 每次攻击开始清空击退标记（技能自带击退/身份爆发击退共用，避免重复推）
	attacker.set_meta("kb_applied_this_attack", false)
	# 先清掉上次攻击可能残留的受击延迟标记（如上次目标被击杀未消费）；
	# 击退格数与延迟标记在下面确认「本次是主动技能攻击」后才设置（普攻不推人）。
	if is_instance_valid(defender):
		if defender.has_meta("hurt_fx_deferred"): defender.remove_meta("hurt_fx_deferred")
		if defender.has_meta("pending_hurt_dir"): defender.remove_meta("pending_hurt_dir")

	if attacker.get_weapon_type() == "staff" \
			and defender.unit_stats.team_id == attacker.unit_stats.team_id:
		if defender.hit_points >= defender.unit_stats.max_hp:
			Globals.is_performing_action = false
			SoundManager.play_cancel_sound()
			SignalBus.request_hint_override.emit("目标未受伤", 1.0)
			return false
		await _execute_heal(attacker, defender, forced_skill_id)
		Globals.is_performing_action = false
		return true

	# ★ v5.0：删除旧的"每次攻击 +1 魂火"，改为命中/击杀分别结算
	# if attacker.unit_stats.team_id == 0:
	#     SoulFireManager.add(1)

	# ★ v6.73：魂火爆发改为「状态增益」——魂火≥单位阈值即进入持续爆发态，不清空魂火。
	#   爆发态只作用于【普攻】：普攻获得固定倍率 + 单位/转职 burst_trait 特效。
	#   主动技能照常释放（照常扣 cost），不再触发爆发、不叠加 burst_trait。
	#   旧入口 soul_fire_burst 视为普攻爆发，兼容保留。
	# ★ v7.33：爆发只对持有魂火的我方单位生效；敌方单位一律按未爆发处理。
	var is_soul_fire_burst : bool = SoulFireManager.is_unit_bursting(attacker)
	if forced_skill_id == "soul_fire_burst":
		forced_skill_id = ""

	var has_skill : bool = false
	var active_skill_id : String = ""
	var active_skill_data = null
	# 技能释放时不进入爆发（爆发态只给普攻）
	if forced_skill_id != "":
		is_soul_fire_burst = false

	if forced_skill_id != "":
		var sdata = TalentManager.get_talent_data(forced_skill_id)
		if sdata:
			if sdata.effect_type == "heal" and defender.unit_stats.team_id != attacker.unit_stats.team_id:
				print("[主动技能] %s 是治疗技能，不能对敌人释放，已回退为普攻" % sdata.display_name)
			else:
				active_skill_id = forced_skill_id
				active_skill_data = sdata
				has_skill = true
				# ★ v8.x：敌方不放魂火——Boss 专属技能直接生效，既不扣也不读玩家的魂火池。
				#   旧逻辑对敌方也走 can_spend/spend，而魂火是全场共享池，会让 Boss 消耗玩家的魂火。
				if attacker.unit_stats.team_id != 0:
					SignalBus.request_hint_override.emit(sdata.display_name, 1.2)
				else:
					var cost : int = _get_active_skill_cost(sdata)
					if SoulFireManager.can_spend(cost):
						SoulFireManager.spend(cost)
						SignalBus.request_hint_override.emit(
							"%s 消耗 %d 魂火" % [sdata.display_name, cost], 1.2)
					else:
						# 魂火不足 → 回退普攻：清理技能状态、恢复爆发态判定
						SignalBus.request_hint_override.emit(
							"魂火不足（需 %d），本次改为普通攻击" % cost, 1.2)
						active_skill_id = ""
						active_skill_data = null
						has_skill = false
						is_soul_fire_burst = SoulFireManager.is_unit_bursting(attacker)

	# ★ v8.x：技能驱动的累积施加（Boss 专属「枯萎之息」的死亡枯萎）。
	#   写入本次攻击的临时上下文，由 _apply_damage_with_effects 在命中结算时读取；
	#   用 meta 而非 Unit.status_apply_on_hit，是为了让「本次技能带什么」和
	#   「单位常驻带什么」互不覆盖，将来给单位加常驻配置时不会打架。
	if active_skill_data != null:
		var soh_raw : Variant = active_skill_data.effect_params.get("status_apply_on_hit", {})
		if soh_raw is Dictionary and not (soh_raw as Dictionary).is_empty():
			attacker.set_meta("skill_status_on_hit", (soh_raw as Dictionary).duplicate(true))

	# ★ 攻击上下文：标记本次是否为主动技能攻击，供 _on_kill 等子流程判定
	#   ★ v7.16：修正——必须在 has_skill 赋值之后设置（之前放在前面导致永远是 false）。
	attacker.set_meta("skill_attack_active", has_skill)
	# ★ 攻击特效：把本次技能 id 存入上下文，_play_hurt_effect 据此选择对应特效；
	#   魂火不足回退普攻时 active_skill_id 已清空，自然回落到普攻特效。
	attacker.set_meta("current_attack_skill_id", active_skill_id)

	# ★ v7.31 口径修正：魂火爆发的攻击增益/攻击方式增益只作用于普攻。
	#   击退属于 burst_trait 的攻击方式增益，故只在「爆发态普攻」触发；
	#   技能攻击（含魂火不足回退前的技能判定）不推人。旧实现写成 if has_skill，恰好反了。
	#   is_soul_fire_burst 在释放技能时已被置 false，魂火不足回退普攻时会恢复。
	#   延后到本次攻击所有段（主伤害/贯穿/横扫/多段/追击/反击）打完后统一执行。
	var pending_kb : int = 0
	if is_soul_fire_burst and not has_skill:
		pending_kb = int(SoulFireIdentity.get_burst_trait(
			attacker.unit_stats.unit_name, attacker.unit_stats.advanced_class).get("knockback", 0))
	# 有击退：主伤害的受击 shader 动画延后到击退位移到位后再播（只播一次）
	if pending_kb > 0 and is_instance_valid(defender):
		defender.set_meta("hurt_fx_deferred", true)

	# ★ v7.50：突进表演移到暴击判定之后——先算出是否暴击，再在表演前弹预警感叹号
	var hp_cost_percent : float = 0.0
	var taunt_rounds : int = 0
	if active_skill_data:
		var ep0 : Dictionary = active_skill_data.effect_params
		attacker.temp_physical_true_damage = float(ep0.get("physical_true_damage", 0.0))
		attacker.temp_magic_true_damage = float(ep0.get("magic_true_damage", 0.0))
		hp_cost_percent = float(ep0.get("hp_cost_percent", 0.0))
		taunt_rounds = int(ep0.get("taunt_rounds", 0))

	# ★ v8.x：剑舞类技能——「以普攻为模板的多段攻击」（effect_params.as_normal_attack=true）。
	#   这类技能不再走独立技能伤害公式：主击按普攻口径结算，追加段各自重算一次完整普攻
	#   （含暴击、词条施加/消费异常、护甲/格挡/反击等全部普攻互动），只是次数由 multi_attack 决定。
	var skill_as_normal : bool = has_skill and active_skill_data != null \
			and bool(active_skill_data.effect_params.get("as_normal_attack", false))

	var damage = calculate_damage(attacker, defender, not has_skill or skill_as_normal)

	if active_skill_data:
		var ep : Dictionary = active_skill_data.effect_params
		if bool(ep.get("ignore_defense", false)):
			damage = _calculate_damage_ignore_defense(attacker, defender, false)

	# ★ v6.72h-P0：提前取身份爆发词条，供穿甲重算与后续爆发附加共用（一次查询、两处消费）。
	var burst_trait : Dictionary = {}
	attacker.set_meta("burst_reset_pending", false)
	if is_soul_fire_burst:
		burst_trait = SoulFireIdentity.get_burst_trait(
			attacker.unit_stats.unit_name, attacker.unit_stats.advanced_class)
		# ★ v6.72h-P0：斧手爆发击杀再动——必须在击杀结算前预置。
		#   此前写在 _apply_burst_trait_effects 内（defeated 分支之后），击杀时永远赶不上 _on_kill。
		if bool(burst_trait.get("reset_action_on_kill", false)):
			var once_ok : bool = not bool(burst_trait.get("per_battle_once", false)) \
					or not attacker.get_meta("burst_reset_used", false)
			attacker.set_meta("burst_reset_pending", once_ok)

	attacker.temp_physical_true_damage = 0.0
	attacker.temp_magic_true_damage = 0.0

	# ★ v6.80：技能倍率——玩家主动选技能、数字变化在预期内，保留技能本体 damage_mult。
	#   燃烧额外伤害加成（damage_bonus）、爆发穿甲重算、蓄力重击已移除。
	# ★ v8.x：as_normal_attack 类技能（剑舞）不吃技能倍率——每段就是一次普攻，倍率恒为 1.0。
	if active_skill_data and not skill_as_normal:
		var ep2 : Dictionary = active_skill_data.effect_params
		var skill_mult : float = float(ep2.get("damage_mult", 1.0))
		# ★ v7.16：允许 <1 倍（剑舞 ×0.5 三段），不再 clamp 到 1.0
		damage = int(damage * maxf(skill_mult, 0.01))

	# ★ v7.17：暴击恢复——来源只有【遗物(首攻必暴击) + 技能(crit天赋充能) + 防具/遗物词条(crit_chance)】。
	#   已移除裸暴击(基础5%+敏捷+武器品质)，与竞技场/模拟器统一口径。
	var is_crit : bool = false
	var crit_mult : float = CRIT_DAMAGE_MULT
	# ★ v7.27：暴击流——暴伤加成按力量缩放（词条值×力量÷10）
	crit_mult += attacker.get_scaled_affix_value_float("crit_damage")
	crit_mult += attacker.static_crit_damage_bonus
	crit_mult += attacker.buff_crit_damage_bonus
	var crit_talent_triggered : bool = false
	if attacker.relic_first_attack_crit_remaining > 0:
		# 遗物"首攻必暴击"——消耗一次
		is_crit = true
		attacker.relic_first_attack_crit_remaining -= 1
	elif TalentManager.is_talent_ready(attacker, "crit"):
		# crit天赋（充能触发）——按天赋等级提高倍率，触发后破甲
		var lv_crit : int = _get_effective_talent_level(attacker, "crit")
		var cdata = TalentManager.get_talent_data("crit")
		var base_mult : float = float(cdata.effect_params.get("damage_multiplier", 1.5)) if cdata else 1.5
		crit_mult = base_mult + float(lv_crit - 1) * 0.25 \
			+ attacker.get_scaled_affix_value_float("crit_damage") \
			+ attacker.static_crit_damage_bonus + attacker.buff_crit_damage_bonus
		is_crit = true
		crit_talent_triggered = true
		TalentManager.reset_talent(attacker, "crit")
	elif _roll_crit(attacker):
		is_crit = true
	if is_crit:
		# ★ v7.52：致命一击条件由机制反应表判定
		MechanicReactionManager.trigger("crit_hit", attacker, defender)
		# ★ v8.x：三件套「处刑」——暴击命中易伤/眩晕目标：本次暴伤 +15%、无视 20% 防御（每回合 1 次）
		var execution_ignore : float = 0.0
		if SetBonusManager.has_school_set(attacker, "set_execution") \
				and (StatusManager.has(defender, StatusManager.VULNERABLE) \
					or StatusManager.has(defender, StatusManager.STUN)):
			if int(attacker.get_meta("execution_used_turn", -1)) != Globals.current_battle_turn:
				attacker.set_meta("execution_used_turn", Globals.current_battle_turn)
				# ★ v8.x：处刑的暴伤加成与无视防御比例按流派主属性（力量）缩放
				crit_mult += SetBonusManager.get_school_set_value(attacker, "set_execution", "damage_bonus", 0.15)
				execution_ignore = SetBonusManager.get_school_set_value(attacker, "set_execution", "defense_ignore", 0.2)
				SignalBus.request_hint_override.emit("处刑 · 暴击撕裂", 0.8)
		crit_mult = minf(crit_mult, CRIT_DAMAGE_CAP)
		# 抗暴词条（defender 的 anti_crit 减免暴伤；v7.28 守护流派按力量放大）
		var anti_crit : float = clampf(BuildManager.get_scaled_affix_total(defender, "anti_crit") / 100.0, 0.0, 0.8)
		var effective_crit_mult : float = 1.0 + (crit_mult - 1.0) * (1.0 - anti_crit)
		damage = int(float(damage) * effective_crit_mult)
		# 处刑：无视 20% 防御（按当前减伤折算为等效增伤）
		if execution_ignore > 0.0:
			var red_now : float = clampf(_calc_reduction(defender, _is_magic_attack(attacker.unit_stats)), 0.0, 0.95)
			if red_now > 0.0:
				damage = int(float(damage) * (1.0 - red_now * (1.0 - execution_ignore)) / maxf(0.05, 1.0 - red_now))
		if crit_talent_triggered:
			# crit天赋破甲20%（写防守方下次受击生效）
			defender.buff_defense_shred = minf(defender.buff_defense_shred + 0.2, 0.5)

	# ★ v7.50：暴击预警——攻击单位头顶弹白描边黄色感叹号，短暂停留后开始突进表演。
	#   敌我双方通用，玩家能看清是哪个单位触发了暴击。
	if is_crit:
		var bf = get_node_or_null("/root/Battlefield")
		if bf != null and bf.has_method("show_crit_indicator"):
			await bf.show_crit_indicator(attacker)
	await _play_lunge_attack(attacker, defender)

	if hp_cost_percent > 0.0:
		var hp_cost = int(attacker.unit_stats.max_hp * hp_cost_percent)
		attacker.hit_points = max(1, attacker.hit_points - hp_cost)
		attacker.update_hp_label()
		SignalBus.request_damage_popup.emit(attacker.global_position, hp_cost, false, false, false)

	if DEBUG_DAMAGE_LOG:
		print("[伤害链] %s → %s | 技能=%s | 最终=%d" % [
			attacker.unit_stats.unit_name, defender.unit_stats.unit_name,
			active_skill_id if active_skill_id != "" else "-", damage
		])

	await get_tree().create_timer(PRE_DAMAGE_DELAY, true, false, true).timeout
	var defeated = _apply_damage_with_effects(defender, damage, attacker, is_crit)

	await _wait_dialogue()

	# ★ v5.0：主伤害命中但未击杀 → on_hit(1)
	#   击杀由下方 defeated 分支的 _on_kill(1) 统一处理（互斥）
	if attacker.unit_stats.team_id == 0 and not defeated:
		SoulFireManager.on_hit(1)

	await get_tree().create_timer(POST_DAMAGE_DELAY, true, false, true).timeout
	await _wait_dialogue()

	# ★ v7.25：命中型被动必须在【击杀分支之前】结算——击杀分支会 queue_free 主目标并提前 return。
	#   灰烬剑圣【吸血】：普攻与攻击技能命中时按本次伤害的 20% 回血（击杀也触发）。
	#   ★ v7.26：回血表现统一走 CombatHeal（吸血不受禁疗影响，respect_no_heal=false）。
	if _is_alive(attacker) and damage > 0 and TalentManager.has_passive(attacker, "pass_lifesteal"):
		var lp : float = float(TalentManager.get_passive_params(attacker, "pass_lifesteal").get("lifesteal_percent", 0.2))
		CombatHeal.apply(attacker, int(float(damage) * lp))

	# ★ v7.25：大魔导【灭杀】——普攻与攻击技能均对目标所在格九宫范围（3×3）内其他敌人造成同等伤害。
	#   与技能自带 AOE（如龙息）分开结算：若技能已配 aoe_area=9，这里跳过，避免同一目标被打两次。
	#   中心格取 defender.grid_cell（击杀后对象仍在同一帧，grid_cell 可读），AOE 内部会跳过该格。
	if _is_alive(attacker) and is_instance_valid(defender) and TalentManager.has_passive(attacker, "pass_annihilate"):
		var skill_has_area9 : bool = has_skill and active_skill_data != null \
				and int(active_skill_data.effect_params.get("aoe_area", 0)) == 9
		if not skill_has_area9:
			await _apply_passive_aoe(attacker, defender, damage)

	# ★ 技能自生状态（砥石/俯冲的护甲）是命中收益，目标被击杀也要照常获得。
	#   放在击杀分支之前，避免击杀分支提前 return 把自生状态吞掉。
	if active_skill_data and bool(active_skill_data.effect_params.get("grant_shell", false)):
		StatusManager.apply(attacker, StatusManager.SHELL, {"show_hint": true})

	if defeated:
		# ★ v7.45：灰烬火焰——击杀/boss 复活分支都会提前 return，跳过下方第 715 行的投放。
		#   这里先投放，保证"攻击过的格子"在目标死亡后仍留下火焰；取击退/变形前的当前格，
		#   与目标存活路径的落点一致。
		drop_ash_flame_tile(attacker, defender, damage)
		if _try_boss_revive(defender, attacker):
			# ★ v5.0：boss 变形复活 → 算命中不算击杀
			attacker.set_meta("burst_reset_pending", false)
			if attacker.unit_stats.team_id == 0:
				SoulFireManager.on_hit(1)
			_settle_active_skill(attacker, active_skill_id, active_skill_data)
			_finish_attack(attacker, defender)
			Globals.is_performing_action = false
			return true

		# ★ 击退致死：先播击退位移到落点，再表演死亡（原本这里直接死亡、看不到推动）
		await _play_death_knockback(attacker, defender, pending_kb)

		# ★ v5.0：真击杀，_on_kill 内部统一 on_kill(1)
		var cleave_triggered: bool = await _on_kill(attacker, defender)
		await _play_death_animation(defender)
		UnitManager.unregister_unit(defender)
		defender.queue_free()
		_settle_active_skill(attacker, active_skill_id, active_skill_data)
		if cleave_triggered:
			_show_menu_after_action(attacker)
			Globals.is_performing_action = false
			return true
		_finish_attack(attacker, defender)
		Globals.is_performing_action = false
		return true

	if not _is_alive(attacker) or not _is_alive(defender):
		_settle_active_skill(attacker, active_skill_id, active_skill_data)
		Globals.is_performing_action = false
		return true

	if active_skill_data:
		if taunt_rounds > 0:
			attacker.taunt_rounds = taunt_rounds
			for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
				var c = attacker.grid_cell + d
				var e = UnitManager.get_unit_at_cell(c)
				if e and e.unit_stats.team_id != attacker.unit_stats.team_id and e.hit_points > 0:
					e.taunt_by = attacker
					e.taunt_rounds_left = taunt_rounds
		# ★ v7.65：单位技能只影响战场数据/自生状态——技能给敌人挂眩晕的通用入口已删除，
		#   被赋予状态统一走防具 build 词条/机制反应。技能自生护甲已在击杀分支前结算。
		_settle_active_skill(attacker, active_skill_id, active_skill_data)

	if has_skill and TalentManager.is_talent_ready(attacker, "lifesteal"):
		var lv_ls = _get_effective_talent_level(attacker, "lifesteal")
		var pct = LIFESTEAL_PERCENT[clampi(lv_ls - 1, 0, LIFESTEAL_PERCENT.size() - 1)]
		pct += attacker.buff_lifesteal_percent
		CombatHeal.apply(attacker, int(damage * pct))
		TalentManager.reset_talent(attacker, "lifesteal")

	# ★ v7.64：三个旧「施加状态」转职词条已改为纯数值被动——不再给敌人挂状态。
	#   pass_holy_wound→圣疗(治疗强化)、pass_crush→破甲(物真伤)、pass_silence→破魔(魔真伤)。
	#   数值分别在 get_expected_heal_amount / _calc_true_damage_ratio 读取；
	#   易伤/眩晕等「被赋予状态」统一由防具 build 施加词条或累积条触发。

	# ★ v7.22：灰烬吐息者【灰烬火焰】——攻击过的格子下回合还有伤害（内部检查被动）
	drop_ash_flame_tile(attacker, defender, damage)

	# ★ v7.16：技能范围/双伤效果——AOE(震地十字5格/龙息九宫9格)、直线(冲击)、物法双伤(陨石球)。
	#   只在技能攻击且目标仍存活时结算；伤害与本次主伤害 damage 同源（含技能倍率）。
	if has_skill and active_skill_data != null and _is_alive(defender):
		await _apply_skill_special_effects(attacker, defender, damage, active_skill_data.effect_params)

	# ★ v7.11：多段攻击系统（火纹基础 + 可扩展 build）
	# ★ v7.12：技能与普攻的次数口径分离——
	#   · 魂火技能（has_skill）：默认单次释放，不吃敏捷追击/double_attack/爆发加成；
	#     只有技能 effect_params.multi_hits 显式配置才追加（特殊多次释放技能）。
	#   · 普攻：火纹追击(敏捷差≥FOLLOW_UP_DEX_GAP) +1、double_attack 天赋 +1、burst_trait.extra_hits +N。
	#   每次追加攻击伤害【完全等同主攻击 damage】，不打折。
	var extra_hits : int = 0
	if has_skill:
		# 技能：只认显式多次配置
		if active_skill_data != null:
			var sep : Dictionary = active_skill_data.effect_params
			# ★ v7.16：剑舞 multi_attack=3 独立三段（主击已结算，追加2次；每段伤害=主伤害=×0.5）
			var multi_atk : int = int(sep.get("multi_attack", 0))
			if multi_atk > 1:
				extra_hits = multi_atk - 1
			else:
				extra_hits = maxi(0, int(sep.get("multi_hits", 0)))
	else:
		# 普攻：敏捷追击 + 天赋 + 爆发扩展
		if _is_alive(attacker) and _is_alive(defender) and _can_follow_up(attacker, defender):
			extra_hits += 1  # 火纹速度差追击
		if TalentManager.is_talent_ready(attacker, "double_attack"):
			extra_hits += 1  # 二次攻击天赋
			TalentManager.reset_talent(attacker, "double_attack")
		if SoulFireManager.is_unit_bursting(attacker):
			var bt_extra : Dictionary = SoulFireIdentity.get_burst_trait(
				attacker.unit_stats.unit_name, attacker.unit_stats.advanced_class)
			extra_hits += maxi(0, int(bt_extra.get("extra_hits", 0)))

	var _cleaved := false
	for _hit_i in range(extra_hits):
		if not _is_alive(attacker) or not is_instance_valid(defender) or not _is_alive(defender):
			break
		await get_tree().create_timer(EXTRA_HIT_DELAY, true, false, true).timeout
		await _wait_dialogue()
		if is_instance_valid(attacker) and is_instance_valid(defender) \
				and _is_alive(attacker) and _is_alive(defender):
			await _play_lunge_attack(attacker, defender)
			await get_tree().create_timer(PRE_DAMAGE_DELAY, true, false, true).timeout
			if not is_instance_valid(defender):
				Globals.is_performing_action = false
				return true
			# ★ 每次追加攻击伤害完全等同主攻击（不打折、不重算，避免魂火时序导致波动）
			# ★ v8.x：剑舞类「多段普攻」技能例外——每段都是一次【完整普攻】：
			#   重新计算伤害（吃目标当前减伤/易伤/异常层）、独立 roll 暴击、走 _apply_damage_with_effects
			#   结算护甲/格挡/反击/异常施加与消费，和玩家手动普攻完全同源。
			var follow_dead : bool = false
			if skill_as_normal:
				var hit_damage : int = calculate_damage(attacker, defender, true)
				var hit_crit : bool = _roll_crit(attacker)
				if hit_crit:
					var hit_crit_mult : float = CRIT_DAMAGE_MULT \
							+ attacker.get_scaled_affix_value_float("crit_damage") \
							+ attacker.static_crit_damage_bonus + attacker.buff_crit_damage_bonus
					MechanicReactionManager.trigger("crit_hit", attacker, defender)
					var hit_anti : float = clampf(
						BuildManager.get_scaled_affix_total(defender, "anti_crit") / 100.0, 0.0, 0.8)
					hit_damage = int(float(hit_damage) * (1.0
						+ (minf(hit_crit_mult, CRIT_DAMAGE_CAP) - 1.0) * (1.0 - hit_anti)))
				follow_dead = _apply_damage_with_effects(defender, hit_damage, attacker, hit_crit)
			else:
				follow_dead = defender.apply_damage(damage)
				_play_hurt_effect(defender, attacker)
				SignalBus.request_damage_popup.emit(defender.global_position, damage, false, false, false)
			await get_tree().create_timer(POST_DAMAGE_DELAY, true, false, true).timeout
			if follow_dead:
				if not _try_boss_revive(defender, attacker):
					# ★ 追加段击退致死：先推到落点再表演死亡
					await _play_death_knockback(attacker, defender, pending_kb)
					_cleaved = await _on_kill(attacker, defender)
					await _play_death_animation(defender)
					UnitManager.unregister_unit(defender)
					defender.queue_free()
					break
				else:
					# boss 变形复活 → 算命中不算击杀
					if attacker.unit_stats.team_id == 0:
						SoulFireManager.on_hit(1)
			else:
				# 追加攻击命中但未击杀 → on_hit(1)
				if attacker.unit_stats.team_id == 0:
					SoulFireManager.on_hit(1)
	if _cleaved:
		_show_menu_after_action(attacker)
		Globals.is_performing_action = false
		return true

	if not _is_alive(attacker) or not is_instance_valid(defender) or not _is_alive(defender):
		Globals.is_performing_action = false
		return true

	# ★ 所有攻击段（主伤害/贯穿/横扫/多段/二次/连击/追击/反击）打完后，统一结算一次击退。
	#   表现（位移动画）与结算（逻辑落点+撞击伤害）都在这里触发，保证「最后一次伤害后才后退」。
	#   defender 若被任一段击杀则 apply_knockback 内部会安全跳过。
	if pending_kb > 0:
		await apply_knockback(attacker, defender, pending_kb, damage)

	var free_action : bool = _consume_first_spell_free(attacker)
	# ★ v6.73：爆发态是持续状态，不再强制结束行动（普攻正常走行动结算）。

	_finish_attack(attacker, defender, free_action)
	Globals.is_performing_action = false
	return true


func _execute_heal(attacker: Unit, defender: Unit, forced_skill_id: String = "") -> bool:
	if defender.unit_stats.team_id != attacker.unit_stats.team_id:
		Globals.is_performing_action = false
		return false

	if defender.hit_points >= defender.unit_stats.max_hp:
		SoundManager.play_cancel_sound()
		SignalBus.request_hint_override.emit("目标未受伤", 1.0)
		Globals.is_performing_action = false
		return false

	# ★ v6.62y：引爆 epic+ 禁疗——目标在禁疗回合内无法接受主动治疗（被动吸血/再生不受影响）。
	if defender.no_heal_rounds > 0:
		SoundManager.play_cancel_sound()
		SignalBus.request_hint_override.emit("目标被禁疗", 1.0)
		Globals.is_performing_action = false
		return false

	var total_heal : int = get_expected_heal_amount(attacker, defender)
	# ★ v6.64：牧师燃烧态身份增益——治疗量 +30%（v7.33：只对我方生效）
	if SoulFireManager.is_unit_bursting(attacker):
		var bt : Dictionary = SoulFireIdentity.get_burn_trait(attacker.unit_stats.unit_name, attacker.unit_stats.advanced_class)
		total_heal = int(total_heal * (1.0 + float(bt.get("heal_bonus", 0.0))))
		# 治疗时给目标回魂火（牧师魂火引擎）
		var sfo : int = int(bt.get("soulfire_on_heal", 0))
		if sfo > 0:
			SoulFireManager.add(sfo)

	if TalentManager.is_talent_ready(attacker, "heal_boost"):
		TalentManager.reset_talent(attacker, "heal_boost")

	# ★ v7.26：回血表现统一走 CombatHeal（禁疗已在上面拦截；主动治疗出音效）
	# ★ v7.56：治疗不触发血盾（血盾只来自吸血/再生溢出），守护者的圣盾另有 pass_holy_shield 钩子
	var actual_heal : int = CombatHeal.apply(defender, total_heal, false, true, true, false)
	# ★ v7.24：守护者【圣盾】——被普攻回复的我方单位产生一次护盾（技能治疗不算）
	if forced_skill_id == "" and actual_heal > 0 and TalentManager.has_passive(attacker, "pass_holy_shield"):
		StatusManager.apply(defender, StatusManager.SHELL)

	# ★ v7.07：爆发态普攻治疗——全局 ×1.3 倍率已删除，只保留 burst_trait 特效（团队治疗/净化/回魂火）。
	#   主动技能治疗照常释放，不触发爆发。
	if forced_skill_id == "" and SoulFireManager.is_unit_bursting(attacker):
		var heal_bt : Dictionary = SoulFireIdentity.get_burst_trait(
			attacker.unit_stats.unit_name, attacker.unit_stats.advanced_class)
		if not heal_bt.is_empty():
			_apply_burst_trait_effects(attacker, defender, actual_heal, false, heal_bt)

	if forced_skill_id != "":
		var skill_data = TalentManager.get_talent_data(forced_skill_id)
		if skill_data:
			var mass_pct = float(skill_data.effect_params.get("mass_heal_percent", 0.0))
			var cost : int = _get_active_skill_cost(skill_data)
			# ★ v6.72：治疗技能付费成功后就进冷却（不再只在 mass_heal_percent>0 分支写），
			#   否则未来新增单体主动治疗技能时冷却永远不生效。
			if mass_pct <= 0.0 and SoulFireManager.can_spend(cost):
				TalentManager.consume_active_skill(attacker, forced_skill_id)
				SoulFireManager.spend(cost)
			if mass_pct > 0.0:
				if SoulFireManager.can_spend(cost):
					TalentManager.consume_active_skill(attacker, forced_skill_id)
					var mass_heal = int(actual_heal * mass_pct)
					# ★ v7.16：群体治愈改为【目标所在九宫格9格】范围，非全队；
					#   每格治疗值 = 单次治疗值（不额外打折）。
					var heal_area : int = int(skill_data.effect_params.get("heal_area", 0))
					var area_cells : Array[Vector2i] = get_area_cells(defender.grid_cell, heal_area) if heal_area == 9 else []
					for u in UnitManager.unit_list:
						if u.unit_stats.team_id != attacker.unit_stats.team_id: continue
						if u == defender or u.hit_points <= 0 or not is_instance_valid(u): continue
						if heal_area == 9 and not area_cells.has(u.grid_cell):
							continue
						CombatHeal.apply(u, mass_heal, false, true, false, false)
					SoulFireManager.spend(cost)
					SignalBus.request_hint_override.emit(
						"%s 消耗 %d 魂火" % [skill_data.display_name, cost], 1.2)
				else:
					SignalBus.request_hint_override.emit(
						"魂火不足（需 %d），%s 群疗未发动" % [cost, skill_data.display_name], 1.2)

	await get_tree().create_timer(PERFORMANCE_DURATION, true, false, true).timeout

	if TalentManager.is_talent_ready(attacker, "spell_chain"):
		if attacker.get_weapon_type() == "staff":
			var level = _get_effective_talent_level(attacker, "spell_chain")
			var mult = SPELL_CHAIN_MULT[level - 1]
			TalentManager.reset_talent(attacker, "spell_chain")
			await get_tree().create_timer(EXTRA_HIT_DELAY, true, false, true).timeout
			if not _is_alive(attacker) or not is_instance_valid(defender):
				Globals.is_performing_action = false
				return true
			var base_heal_val : int = _calc_staff_heal(attacker, defender)
			CombatHeal.apply(defender, int(base_heal_val * mult), false, true, false, false)

	var free_action : bool = _consume_first_spell_free(attacker)
	_finish_attack(attacker, defender, free_action)
	Globals.is_performing_action = false
	return true

func _play_lunge_attack(attacker: Unit, defender: Unit) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(defender): return
	if not attacker.animated_sprite: return
	var dir = (defender.global_position - attacker.global_position)
	if dir.length() < 0.001: return
	dir = dir.normalized()
	# ★ 攻击方向动画：朝目标方向播一次移动帧，突进结束自动回 idle，
	#   让"是谁在攻击、朝哪个方向打"一眼可读（现有四方向：down/idle/side/up）
	attacker.play_directional_action(dir, LUNGE_DURATION)
	var snd_tween = attacker.create_tween()
	snd_tween.set_ignore_time_scale(true)
	snd_tween.tween_callback(func(): SoundManager.play_attack_sound()).set_delay(LUNGE_DURATION * 0.35)
	var mat = attacker.animated_sprite.material as ShaderMaterial
	if not mat:
		await get_tree().create_timer(0.08, true, false, true).timeout
		return
	mat.set_shader_parameter("hit_offset_amount", dir * 6.0)
	mat.set_shader_parameter("hit_duration", LUNGE_DURATION)
	mat.set_shader_parameter("hit_elapsed", 0.0)
	mat.set_shader_parameter("hit_flash_color", Color.WHITE)
	mat.set_shader_parameter("hit_enable_flash", false)
	var tween = attacker.create_tween()
	tween.set_ignore_time_scale(true)
	tween.tween_method(func(val):
		if is_instance_valid(mat): mat.set_shader_parameter("hit_elapsed", val),
		0.0, LUNGE_DURATION, LUNGE_DURATION)
	tween.tween_callback(func():
		if is_instance_valid(mat):
			mat.set_shader_parameter("hit_elapsed", 0.0)
			mat.set_shader_parameter("hit_offset_amount", Vector2.ZERO))
	await tween.finished


func _play_hurt_effect(defender: Unit, attacker: Unit) -> void:
	if not is_instance_valid(defender): return
	var hit_dir = Vector2(1, 0)
	if is_instance_valid(attacker):
		var d = defender.global_position - attacker.global_position
		if d.length() > 0.001: hit_dir = d.normalized()
	# ★ 屏幕震动与音效属于打击感，无论是否延后都立即触发
	SignalBus.request_screen_shake.emit(0.15, 4.0, hit_dir)
	# ★ 攻击序列帧特效：在受击单位所在格播放一次，属于受击表演的一部分。
	#   由攻击者的单位配置决定用普攻还是技能特效；此处只发信号，不依赖特效实现。
	#   与受击 shader 不同：击退导致 shader 延后时，本特效仍随命中立即演出。
	if is_instance_valid(attacker) and attacker.unit_stats != null:
		var stats : UnitData = attacker.unit_stats
		var effect_id : String = ""
		# 单位没配 attack_effects 时用注册表全局默认；配了但值为空 = 该单位/该技能刻意不播。
		if stats.attack_effects.is_empty():
			effect_id = AttackEffectCatalog.get_default_effect_id()
		else:
			var skill_id : String = str(attacker.get_meta("current_attack_skill_id", ""))
			effect_id = stats.get_attack_effect_id(skill_id)
			if effect_id == "" and skill_id != "":
				effect_id = stats.get_attack_effect_id("")   # 技能未单独配 → 回落到该单位普攻特效
		if effect_id != "":
			# ★ v8.x：按攻击者「激活的主流派」染色；无流派传 no_tint()（保留原黄色）。
			var tint : Color = Palette.effect_tint_for(stats)
			SignalBus.request_attack_effect.emit(effect_id, defender.global_position, tint)
	var snd_tween = defender.create_tween()
	snd_tween.set_ignore_time_scale(true)
	snd_tween.tween_callback(func(): SoundManager.play_hit_sound()).set_delay(MapConst.HIT_OFFSET_DURATION * 0.35)
	# ★ 若本次攻击会击退：受击 shader 动画延后到击退位移到位后统一播（只播一次），
	#   这里只记方向、跳过播放。
	if bool(defender.get_meta("hurt_fx_deferred", false)):
		defender.set_meta("pending_hurt_dir", hit_dir)
		return
	defender.play_hit_effect(hit_dir, true)


func _play_death_animation(unit: Unit) -> void:
	if not is_instance_valid(unit): return
	# ★ 在 unit 被 free 之前先捕获 team_id（值拷贝），避免 tween 延迟回调时访问失效对象
	var team_id : int = unit.unit_stats.team_id
	var snd_tween = unit.create_tween()
	snd_tween.set_ignore_time_scale(true)
	snd_tween.tween_callback(func(): SoundManager.play_death_sound(team_id)).set_delay(0.05)
	var hp_label = unit.get_node_or_null("HPLabel")
	if hp_label: hp_label.visible = false
	if not unit.animated_sprite: return
	var mat = unit.animated_sprite.material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("hit_flash_color", Color(1.0, 1.0, 1.0))
		mat.set_shader_parameter("hit_duration", 1.0)
		mat.set_shader_parameter("hit_elapsed", 0.0)
		mat.set_shader_parameter("hit_offset_amount", Vector2.ZERO)
		for i in range(3):
			mat.set_shader_parameter("hit_enable_flash", true)
			await get_tree().create_timer(0.08, true, false, true).timeout
			mat.set_shader_parameter("hit_enable_flash", false)
			await get_tree().create_timer(0.08, true, false, true).timeout
		mat.set_shader_parameter("hit_enable_flash", false)
	unit.animated_sprite.visible = false
	await get_tree().create_timer(0.1, true, false, true).timeout


func _on_kill(attacker: Unit, _defender: Unit) -> bool:
	# ★ v6.57：判胜提到早退之前——即使攻击者已失效（如连锁反击致死），
	#   也要排队一次胜利判定。v6.17 的判定原在早退后，攻击者失效时会漏判。
	#   （v6.57 起 Unit.apply_damage 也会在 HP 归零时兜底判胜，此处是双保险）
	if TurnManager and TurnManager.is_battle_ready():
		TurnManager.call_deferred("check_victory")
	if not is_instance_valid(attacker): return false
	# ★ v8.x：记录被击杀者是否带中毒（供三件套「疫核」死亡扩散判定，死亡清理前读取）
	var victim_had_poison : bool = is_instance_valid(_defender) \
		and AbnormalManager.get_turns(_defender, AbnormalManager.TYPE_POISON) > 0

	# ★ v7.68：余烬(burn_spread)——击杀时给目标相邻敌人传播灼烧累积
	var spread_amt : int = int(attacker.get_scaled_affix_value("burn_spread"))
	if spread_amt > 0 and is_instance_valid(_defender):
		for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var near : Unit = UnitManager.get_unit_at_cell(_defender.grid_cell + d)
			if near == null or not is_instance_valid(near) or near.hit_points <= 0: continue
			if near.unit_stats.team_id == attacker.unit_stats.team_id: continue
			StatusBuildupManager.add_buildup(near, StatusBuildupManager.TYPE_BURN, spread_amt, attacker)

	# ★ v6.59：阵型系统已移除（见 FormationManager），不再重算

	if is_instance_valid(_defender) and _defender.unit_stats.team_id == 1:
		ItemBattlefieldManager.try_spawn_orb(_defender.grid_cell)

	if is_instance_valid(_defender) and _defender.unit_stats.is_boss:
		var hook_id : String = str(_defender.unit_stats.boss_dialogue_hooks.get("on_death", ""))
		if hook_id != "" and StoryManager.play_dialogue_by_id(hook_id):
			await _await_dialogue_with_timeout()

	# ★ 蓄力型攻击词条只在主动技能攻击时触发；普攻击杀不消耗其蓄力。
	#   读取后立即清除令牌，避免跨攻击/间接击杀（DOT、地形）误用上一次的攻击类型。
	var skill_atk: bool = bool(attacker.get_meta("skill_attack_active", false))
	if attacker.has_meta("skill_attack_active"): attacker.remove_meta("skill_attack_active")
	if skill_atk and TalentManager.is_talent_ready(attacker, "blood_rage"):
		var lv = _get_effective_talent_level(attacker, "blood_rage")
		var pct = BLOOD_RAGE_HEAL_PERCENT[clampi(lv - 1, 0, BLOOD_RAGE_HEAL_PERCENT.size() - 1)]
		CombatHeal.apply(attacker, int(attacker.unit_stats.max_hp * pct))
		TalentManager.reset_talent(attacker, "blood_rage")

	var cleave_triggered := false
	if skill_atk and TalentManager.is_talent_ready(attacker, "cleave"):
		attacker.has_attacked = false
		attacker.has_acted = false
		attacker.movement_after_attack = false
		TalentManager.reset_talent(attacker, "cleave")
		cleave_triggered = true
	# ★ v6.79：爆发身份「斩杀回魂火」（soulfire_gain_on_kill）——爆发态击杀时回魂火，非伤害型身份特效。
	#   只在击杀时触发、不随每次普攻回，避免魂火无限膨胀；敌方击杀不会给我方回魂火（v7.33）。
	if SoulFireManager.is_unit_bursting(attacker):
		var sf_kill_gain : int = int(SoulFireIdentity.get_burst_trait(
			attacker.unit_stats.unit_name, attacker.unit_stats.advanced_class).get("soulfire_gain_on_kill", 0))
		if sf_kill_gain > 0:
			SoulFireManager.add(sf_kill_gain)
			SignalBus.request_hint_override.emit("斩杀回魂 · +%d 魂火" % sf_kill_gain, 1.0)
	# ★ v6.72h-P0：斧手爆发击杀再动（reset_action_on_kill/per_battle_once）
	if attacker.get_meta("burst_reset_pending", false):
		attacker.set_meta("burst_reset_pending", false)
		attacker.set_meta("burst_reset_used", true)
		attacker.has_attacked = false
		attacker.has_acted = false
		attacker.movement_after_attack = false
		SignalBus.request_hint_override.emit("斩杀再动 · %s 可再行动" % attacker.unit_stats.unit_name, 1.0)

	if attacker.relic_kill_grants_extra_move > 0:
		attacker.remaining_move += attacker.relic_kill_grants_extra_move
		attacker.has_moved = false

	# ★ v6.35：光环已并入遗物（relic_data.json 的 aura_* + effects），独立光环击杀效果已移除。

	var bonus_sf : int = 0
	for slot in attacker.armor_slots:
		if slot: bonus_sf += slot.get_affix_value("soul_fire_gain")
	if bonus_sf > 0: SoulFireManager.add(bonus_sf)

	# ★ v8.x：build 无队伍级效果，原交叉套装 kill_soul_fire 已移除。

	# ★ v8.x：余温（kill_heal_percent）——击杀后按最大 HP 百分比回复自身
	#   词条 kill_heal_percent 与光环遗物「血脉燃烧」(aura_sacrifice) 同口径叠加。
	if attacker.hit_points > 0:
		var kill_heal : float = attacker.get_scaled_affix_value_float("kill_heal_percent") \
			+ attacker.relic_kill_heal_percent
		if kill_heal > 0.0:
			CombatHeal.apply(attacker, maxi(1, int(float(attacker.unit_stats.max_hp) * kill_heal)))

	# ★ v8.x：消耗型光环遗物「轮回流转」(aura_cycle) —— 战场释放后挂在 active_auras 上，
	#   击杀时按 aura 效果结算（kill_gain_soul_fire → 回魂火）。仅我方单位持有该钩子。
	if attacker.unit_stats.team_id == 0:
		for aid in attacker.active_auras:
			if attacker.active_auras[aid]:
				_apply_aura_kill_effect(attacker, aid)

	# ★ v8.x：三件套「疫核」——中毒目标死亡时，对周围 2 格敌人施加中毒累积并禁疗
	if victim_had_poison and is_instance_valid(_defender):
		SchoolSetEffects.on_poison_target_death(attacker, _defender)

	# ★ v6.33：击杀走 on_kill（配置 kill=3 / 多杀+2 / 触底反弹+1），
	#   而非 on_hit(1)——后者只是命中收益，旧实现让击杀魂火配置完全失效。
	#   其余 8 处 on_hit(1) 均为"命中未击杀"分支，保持不变。
	if attacker.unit_stats.team_id == 0:
		# ★ v6.58：击杀得经验——按被击杀敌人的强度(exp，来自 unit_data.json)给击杀者。
		#   升级会在 grant_exp_and_auto_level 内发信号，战场播升级仪式感。
		var kill_exp : int = _defender.unit_stats.kill_exp if is_instance_valid(_defender) and _defender.unit_stats != null else 0
		if kill_exp > 0:
			BuildManager.grant_kill_exp(attacker.unit_stats, kill_exp)
		# ★ v7.27：旧「轮回击杀额外回魂火 + 治疗队友」觉醒机制已删除（基础击杀 on_kill(1) 保留）。
		# ★ v6.70 方案A：钩子遗物「轮回余烬」——击杀时给最近存活敌人挂灼烧（遗物效果，保留）。
		if attacker.relic_cycle_kill_burn > 0:
			var near: Unit = _nearest_enemy(attacker)
			if near != null:
				StatusManager.apply(near, StatusManager.BURN, {
					"source": attacker, "quality": "epic"})
				SignalBus.request_hint_override.emit("轮回余烬 · %s 灼烧" % near.unit_stats.unit_name, 0.8)
		SoulFireManager.on_kill(1)
		# ★ v6.59：F3 轮回链阵型效果已移除（轮回自身击杀回魂火仍保留）
	return cleave_triggered


# ★ v6.71：Build 觉醒技已删除。流派全场质变由魂火爆发态（burst_trait）
#   + 单位身份 burst_trait（SoulFireIdentity）接管；防具 build 回归被动机制层。


## 找同队中"当前 HP 比例最低且存活"的队友（用于轮回 Lv2 治疗质变）
func _lowest_hp_ally(unit: Unit) -> Unit:
	if not is_instance_valid(unit):
		return null
	var best: Unit = null
	var best_ratio: float = 2.0
	for u in UnitManager.unit_list:
		if not is_instance_valid(u) or u.hit_points <= 0:
			continue
		if u.unit_stats.team_id != unit.unit_stats.team_id:
			continue
		var ratio: float = float(u.hit_points) / float(maxi(1, u.unit_stats.max_hp))
		if ratio < best_ratio:
			best_ratio = ratio
			best = u
	return best


## ★ v6.70 方案A：找离 origin 最近的存活敌对单位（用于"轮回击杀溅灼烧"钩子）。
func _nearest_enemy(origin: Unit) -> Unit:
	if not is_instance_valid(origin):
		return null
	var best: Unit = null
	var best_dist: int = 2147483647
	for u in UnitManager.unit_list:
		if not is_instance_valid(u) or u.hit_points <= 0:
			continue
		if u.unit_stats.team_id == origin.unit_stats.team_id:
			continue
		var d: int = absi(u.grid_cell.x - origin.grid_cell.x) + absi(u.grid_cell.y - origin.grid_cell.y)
		if d < best_dist:
			best_dist = d
			best = u
	return best


func _apply_aura_kill_effect(attacker : Unit, aura_id : String):
	var d : Dictionary = AuraManager.get_aura(aura_id)
	if d.is_empty(): return
	var params : Dictionary = d.get("params", {})
	match d.get("effect", ""):
		"kill_gain_soul_fire":
			var gain : int = int(params.get("soul_fire_gain", 1))
			if gain > 0:
				SoulFireManager.add(gain)
				SignalBus.request_hint_override.emit("轮回流转 · +%d 魂火" % gain, 0.8)
		"kill_heal_percent":
			var pct : float = float(params.get("heal_percent", 0.15))
			CombatHeal.apply(attacker, int(attacker.unit_stats.max_hp * pct))


func _apply_burning_splash(attacker : Unit, center : Unit, base_damage : int, percent : float):
	# ★ v5.0：BURNING 被动溅射不奖励魂火（被动效果，避免滚雪球）
	for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		var t : Unit = UnitManager.get_unit_at_cell(center.grid_cell + d)
		if not t or t.hit_points <= 0: continue
		if t.unit_stats.team_id == attacker.unit_stats.team_id: continue
		var splash_dmg : int = maxi(1, int(base_damage * percent))
		var dead : bool = _apply_damage_with_effects(t, splash_dmg, attacker, false, false)
		await _wait_dialogue()
		if dead:
			if _try_boss_revive(t, attacker): continue
			_on_kill(attacker, t)
			await _play_death_animation(t)
			UnitManager.unregister_unit(t)
			t.queue_free()


## ★ v6.72h-P0：燃烧态直线贯穿——弓手 pierce_targets / 枪兵 second_target_multiplier。
##   沿攻击者→目标的主轴方向，对目标身后第 1..N 格的第一个敌人追加伤害。
func _apply_burning_pierce(attacker: Unit, target: Unit, base_damage: int) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(target):
		return
	if not SoulFireManager.is_unit_bursting(attacker):
		return
	var bt : Dictionary = SoulFireIdentity.get_burn_trait(attacker.unit_stats.unit_name, attacker.unit_stats.advanced_class)
	var pierce_n : int = maxi(0, int(bt.get("pierce_targets", 0)))
	var second_mult : float = float(bt.get("second_target_multiplier", 0.0))
	if pierce_n <= 0 and second_mult <= 0.0:
		return
	var diff : Vector2i = target.grid_cell - attacker.grid_cell
	var dir : Vector2i = Vector2i.ZERO
	if absi(diff.x) >= absi(diff.y):
		dir = Vector2i(1 if diff.x >= 0 else -1, 0)
	else:
		dir = Vector2i(0, 1 if diff.y >= 0 else -1)
	if dir == Vector2i.ZERO:
		return
	var hit_count : int = maxi(pierce_n, 1 if second_mult > 0.0 else 0)
	var dmg : int = maxi(1, int(base_damage * (second_mult if second_mult > 0.0 else 0.5)))
	var found : int = 0
	for step in range(1, hit_count + 2):
		var cell : Vector2i = target.grid_cell + dir * step
		var t : Unit = UnitManager.get_unit_at_cell(cell)
		if t == null or not is_instance_valid(t) or t.hit_points <= 0:
			continue
		if t.unit_stats.team_id == attacker.unit_stats.team_id:
			continue
		var dead : bool = _apply_damage_with_effects(t, dmg, attacker, false, false)
		await _wait_dialogue()
		SignalBus.request_hint_override.emit("贯穿 · %s 受 %d 伤害" % [t.unit_stats.unit_name, dmg], 0.8)
		if dead:
			_on_kill(attacker, t)
			await _play_death_animation(t)
			UnitManager.unregister_unit(t)
			t.queue_free()
		found += 1
		if found >= hit_count:
			break


func _apply_splash(attacker: Unit, defender: Unit, base_damage: int, percent: float, is_crit: bool = false) -> void:
	var behind = defender.grid_cell + (defender.grid_cell - attacker.grid_cell)
	var splash_target = UnitManager.get_unit_at_cell(behind)
	if not splash_target or splash_target.hit_points <= 0: return
	if splash_target.unit_stats.team_id == attacker.unit_stats.team_id: return
	var splash_dmg = int(base_damage * percent)
	var dead = _apply_damage_with_effects(splash_target, splash_dmg, attacker, is_crit, false)
	await _wait_dialogue()
	# ★ v5.0：贯穿溅射命中但未击杀 → on_hit
	if attacker.unit_stats.team_id == 0 and not dead:
		SoulFireManager.on_hit(1)
	if dead:
		if _try_boss_revive(splash_target, attacker):
			if attacker.unit_stats.team_id == 0:
				SoulFireManager.on_hit(1)
			return
		_on_kill(attacker, splash_target)
		await _play_death_animation(splash_target)
		UnitManager.unregister_unit(splash_target)
		splash_target.queue_free()


## ★ v6.64：单位/转职特有的爆发附加效果。
##   只处理有现成接口的字段；击退/眩晕/护盾/再行动/破甲等字段在数据里保留为设计口径，
##   待对应系统接入后再消费，此处安全忽略，不影响爆发主流程。
func _apply_burst_trait_effects(attacker: Unit, _defender: Unit, _base_damage: int, _is_crit: bool, cfg: Dictionary) -> void:
	if not is_instance_valid(attacker) or cfg.is_empty():
		return
	# ★ v6.72h-P0：身份表此前配了但无消费的字段，逐项补实现。
	# 0) 净化（牧师爆发 cleanse）：清全队异常状态 + 禁疗/减速负面各 1 回合。
	var cleanse : int = int(cfg.get("cleanse", 0))
	if cleanse > 0:
		for u in UnitManager.unit_list:
			if not is_instance_valid(u) or u.unit_stats.team_id != attacker.unit_stats.team_id:
				continue
			for _i in range(cleanse):
				# ★ v7.62：净化只清白名单（眩晕/易伤/禁疗/出血·眩晕·死亡枯萎累积）；
				#   灼烧/中毒/冻寒的持续掉血与减速不受影响（烙印型效果）。
				StatusManager.purge(u)
		SignalBus.request_hint_override.emit("净化 · 全队清除负面状态", 1.0)
	# ★ v7.65：爆发给敌人挂灼烧（burn_stacks）已删除——爆发只影响战场数值/自生增益，
	#   被赋予状态统一走防具 build 词条。龙裔爆发已改为 damage_mult 增伤。
	# 3) 团队治疗 + 回魂火（牧师爆发）
	var team_heal : float = float(cfg.get("team_heal_ratio", 0.0))
	if team_heal > 0.0:
		for u in UnitManager.unit_list:
			if not is_instance_valid(u) or u.hit_points <= 0: continue
			if u.unit_stats.team_id != attacker.unit_stats.team_id: continue
			CombatHeal.apply(u, int(u.unit_stats.max_hp * team_heal), false, true, false, false)
	var sf_gain : int = int(cfg.get("soulfire_gain", 0))
	if sf_gain > 0:
		SoulFireManager.add(sf_gain)
	# 4) 嘲讽（重甲爆发站场）
	var taunt : int = int(cfg.get("taunt_rounds", 0))
	if taunt > 0:
		attacker.taunt_rounds = taunt
		for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var e : Unit = UnitManager.get_unit_at_cell(attacker.grid_cell + d)
			if e != null and e.hit_points > 0 and e.unit_stats.team_id != attacker.unit_stats.team_id:
				e.taunt_by = attacker
				e.taunt_rounds_left = taunt
	# 5) 减伤强化（重甲燃烧/爆发近似"护盾"，用现有 buff_damage_reduction）
	var dr : float = float(cfg.get("shield_damage_reduction", 0.0))
	# ★ v7.08：重甲"20%HP护盾"——沿用现有减伤型护盾机制，按 shield_hp_ratio 折算减伤。
	dr += float(cfg.get("shield_hp_ratio", 0.0))
	if dr > 0.0:
		# ★ v7.07：爆发专属 shield_reduction_cap 已删，统一用 CombatManager.REDUCTION_CAP。
		attacker.buff_damage_reduction = minf(attacker.buff_damage_reduction + dr, REDUCTION_CAP)
	# 6) 击退已在 execute_attack 开头记入 pending_kb，统一在所有攻击段打完后执行（见收尾段）。
	# 7) ★ v7.64：爆发给目标挂 debuff（旧眩晕 stun_rounds / 旧破甲 armor_break）已移除——
	#   被赋予状态统一走防具 build 词条/累积条；撞墙眩晕仍由 GridPushManager 处理。
	# ★ v6.80：爆发身份的伤害型特效（引爆/灰烬地块/多段突进）已移除，仅保留非伤害特效。

	# 12) 击杀再动已在 execute_attack 击杀结算前预置（见 burst_trait 读取处），此处不再写 meta。


## ★ v7.16：技能特殊效果统一处理——AOE(十字5/九宫9)、直线三格、物法双伤。
##   base_damage 是已含技能 damage_mult 的主伤害，范围内每格伤害一致。
##   ★ v7.34：跳字统一由 _apply_damage_with_effects 内部发出；此处调用方不再手动 emit，
##   否则同一目标会双跳字（两个单位合计三次）。
func _apply_skill_special_effects(attacker: Unit, target: Unit, base_damage: int, sep: Dictionary) -> void:
	# ---- 物法双伤（陨石球）：物理主伤害已结算，这里追加一次魔法伤害 ----
	if bool(sep.get("dual_damage", false)):
		var mm : float = float(sep.get("magic_damage_mult", 1.5))
		# ★ v7.85：副伤改用统一攻击基数（含 modifier/防具/魂火/遗物/buff），
		#   此前用裸智力导致不吃任何加成，与主伤害口径脱节。
		var magic_atk : float = get_current_attack_base(attacker)
		var magic_dmg : int = maxi(1, int(magic_atk * mm))
		await get_tree().create_timer(EXTRA_HIT_DELAY, true, false, true).timeout
		if _is_alive(attacker) and _is_alive(target):
			var mdead = _apply_damage_with_effects(target, magic_dmg, attacker, false, false)
			await _wait_dialogue()
			if mdead:
				await _handle_skill_kill(attacker, target)

	# ---- AOE 范围伤害（震地十字5格 / 龙息九宫9格）----
	var aoe_area : int = int(sep.get("aoe_area", 0))
	if aoe_area > 0:
		var cells : Array[Vector2i] = get_area_cells(target.grid_cell, aoe_area)
		for c in cells:
			if c == target.grid_cell:
				continue  # 主目标已结算
			var u = UnitManager.get_unit_at_cell(c)
			if not _is_alive(u) or u.unit_stats.team_id == attacker.unit_stats.team_id:
				continue
			await get_tree().create_timer(EXTRA_HIT_DELAY, true, false, true).timeout
			if not _is_alive(attacker): break
			var dead = _apply_damage_with_effects(u, base_damage, attacker, false, false)
			await _wait_dialogue()
			if attacker.unit_stats.team_id == 0 and not dead:
				SoulFireManager.on_hit(1)
			if dead:
				await _handle_skill_kill(attacker, u)

	# ---- 直线三格（冲击）：目标格 + 沿线后2格，但目标格已结算，这里打后2格 ----
	var line_n : int = int(sep.get("line_attack", 0))
	if line_n > 1:
		var cells : Array[Vector2i] = get_area_cells(target.grid_cell, 3, attacker.grid_cell)
		for i in range(1, line_n):
			if i >= cells.size(): break
			var u = UnitManager.get_unit_at_cell(cells[i])
			if not _is_alive(u): continue
			if u.unit_stats.team_id == attacker.unit_stats.team_id: continue
			await get_tree().create_timer(EXTRA_HIT_DELAY, true, false, true).timeout
			if not _is_alive(attacker): break
			var dead = _apply_damage_with_effects(u, base_damage, attacker, false, false)
			await _wait_dialogue()
			if attacker.unit_stats.team_id == 0 and not dead:
				SoulFireManager.on_hit(1)
			if dead:
				await _handle_skill_kill(attacker, u)


## ★ v7.25：大魔导【灭杀】被动词条——目标所在格九宫范围（3×3）内其他敌人各吃一次同等伤害。
##   与技能自带 AOE 共用 get_area_cells / _apply_damage_with_effects / _handle_skill_kill，
##   但由被动词条驱动，普攻也生效；主目标格跳过，避免重复结算。
func _apply_passive_aoe(attacker: Unit, center: Unit, base_damage: int) -> void:
	var area : int = int(TalentManager.get_passive_params(attacker, "pass_annihilate").get("aoe_area", 9))
	var cells : Array[Vector2i] = get_area_cells(center.grid_cell, area)
	for c in cells:
		if c == center.grid_cell:
			continue
		var u = UnitManager.get_unit_at_cell(c)
		if not _is_alive(u) or u.unit_stats.team_id == attacker.unit_stats.team_id:
			continue
		await get_tree().create_timer(EXTRA_HIT_DELAY, true, false, true).timeout
		if not _is_alive(attacker): break
		var dead = _apply_damage_with_effects(u, base_damage, attacker, false, false)
		await _wait_dialogue()
		if attacker.unit_stats.team_id == 0 and not dead:
			SoulFireManager.on_hit(1)
		if dead:
			await _handle_skill_kill(attacker, u)


## ★ v7.16：技能范围伤害的击杀统一收尾（避免 AOE 多处重复写）。
func _handle_skill_kill(attacker: Unit, target: Unit) -> void:
	if not is_instance_valid(target): return
	if _try_boss_revive(target, attacker):
		return
	await _on_kill(attacker, target)
	await _play_death_animation(target)
	if is_instance_valid(target):
		UnitManager.unregister_unit(target)
		target.queue_free()


func _apply_aoe(attacker: Unit, center: Unit, base_damage: int, percent: float, is_crit: bool = false) -> void:
	for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		var target = UnitManager.get_unit_at_cell(center.grid_cell + d)
		if not target or target.hit_points <= 0: continue
		if target.unit_stats.team_id == attacker.unit_stats.team_id: continue
		var aoe_dmg = int(base_damage * percent)
		var dead = _apply_damage_with_effects(target, aoe_dmg, attacker, is_crit, false)
		await _wait_dialogue()
		# ★ v5.0：AOE 命中但未击杀 → on_hit
		if attacker.unit_stats.team_id == 0 and not dead:
			SoulFireManager.on_hit(1)
		if dead:
			if _try_boss_revive(target, attacker):
				if attacker.unit_stats.team_id == 0:
					SoulFireManager.on_hit(1)
				continue
			_on_kill(attacker, target)
			await _play_death_animation(target)
			UnitManager.unregister_unit(target)
			target.queue_free()


## ★ v6.63：trigger_abnormal 控制异常施加/消费——只有普攻/技能主伤害触发；
##   溅射 / AOE / 追击 / 反击只算附加伤害，不触发异常（体系的统一出口约束）。
## ★ v7.64：防具 build 施加词条统一入口——把「被赋予状态」从职业/技能解绑。
##   四个词条的聚合值作为每次命中累积量，走 StatusBuildupManager 满阈值触发。
static func _apply_status_affixes(attacker: Unit, defender: Unit) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(defender):
		return
	var mapping : Dictionary = {
		"vulnerable_apply": StatusBuildupManager.TYPE_VULNERABLE,
		"stun_apply": StatusBuildupManager.TYPE_STUN,
		"no_heal_apply": StatusBuildupManager.TYPE_NO_HEAL,
		"slow_apply": StatusBuildupManager.TYPE_SLOW,
		"bleed_apply": StatusBuildupManager.TYPE_BLEED,  # ★ v7.68：裂伤施加出血
	}
	for affix_type : String in mapping.keys():
		var amount : int = int(attacker.get_scaled_affix_value(affix_type))
		if amount <= 0:
			continue
		StatusBuildupManager.add_buildup(defender, str(mapping[affix_type]), amount, attacker)


func _apply_damage_with_effects(defender: Unit, damage: int, attacker: Unit, is_crit: bool = false, trigger_abnormal: bool = true, show_popup: bool = true) -> bool:
	# ★ v7.24：护甲免疫一次物理受击（统一走 CombatStatus）
	# ★ v7.34：消耗成功时补一条文字提示，避免"图标没了但不知道发生了什么"的困惑；
	#   魔法攻击按设计不消耗物理护甲（盾牌挡法术无效），此时护甲图标保留是正确的。
	if attacker != null and not _is_magic_attack(attacker.unit_stats) and StatusManager.remove(defender, StatusManager.SHELL):
		SignalBus.request_damage_popup.emit(defender.global_position, 0, false, false, false)
		var shield_name : String = defender.unit_stats.display_name if defender.unit_stats != null and defender.unit_stats.display_name != "" else "单位"
		SignalBus.request_hint_override.emit("护甲抵挡 · %s 免疫本次物理受击" % shield_name, 0.9)
		# ★ v8.x：三件套「壁垒」——护盾被物理攻击消耗时，对攻击者减速并反击
		_trigger_bastion(defender, attacker)
		return false
	if defender.unit_stats.team_id == 0 and defender.get_meta("gm_god", false):
		damage = 0

	# ★ v6.59：F2 铁壁护卫阵型效果已移除

	if TalentManager.is_talent_ready(defender, "parry"):
		var level = _get_effective_talent_level(defender, "parry")
		var reflect_mult = 0.5 + (level - 1) * 0.15
		var parry_base = calculate_damage(defender, attacker)
		var parry_damage = max(1, int(parry_base * reflect_mult))
		attacker.apply_damage(parry_damage)
		SignalBus.request_damage_popup.emit(attacker.global_position, parry_damage, false, false, false)
		TalentManager.reset_talent(defender, "parry")

	# ★ v7.22：焚身者【反击】——受击对攻击方反击，伤害为自身普攻的50%（常驻被动）
	if attacker != null and _is_alive(attacker) and TalentManager.has_passive(defender, "pass_counter"):
		var cm : float = float(TalentManager.get_passive_params(defender, "pass_counter").get("counter_multiplier", 0.5))
		var cbase : int = calculate_damage(defender, attacker)
		var cdmg : int = max(1, int(float(cbase) * cm))
		attacker.apply_damage(cdmg)
		SignalBus.request_damage_popup.emit(attacker.global_position, cdmg, false, false, false)
		SignalBus.request_hint_override.emit("反击 · %s" % defender.unit_stats.display_name, 0.8)

	if TalentManager.is_talent_ready(defender, "block"):
		var level = _get_effective_talent_level(defender, "block")
		var reduction = 0.5 + (level - 1) * 0.1
		damage = int(damage * (1.0 - reduction))
		TalentManager.reset_talent(defender, "block")

	# ★ v7.27：旧「守护受击反弹/自身减伤」觉醒机制已删除（格挡天赋 block 保留）。

	# ★ v6.72h-P0：重甲燃烧态身份反弹（burn_trait.reflect）——独立于流派，不递归。
	if is_instance_valid(attacker) and damage > 0 \
			and defender.unit_stats.team_id != attacker.unit_stats.team_id \
			and SoulFireManager.get_state() == SoulFireManager.State.BURNING \
			and defender.unit_stats.team_id == 0:
		var bt_reflect : Dictionary = SoulFireIdentity.get_burn_trait(
			defender.unit_stats.unit_name, defender.unit_stats.advanced_class)
		var rr : float = float(bt_reflect.get("reflect", 0.0))
		if rr > 0.0:
			var rd : int = maxi(1, int(damage * rr))
			attacker.apply_damage(rd)
			SignalBus.request_damage_popup.emit(attacker.global_position, rd, false, false, false)
			SignalBus.request_hint_override.emit("重甲 · 反伤 %d" % rd, 0.7)

	if TalentManager.is_talent_ready(attacker, "bleed"):
		if defender.unit_stats.team_id != attacker.unit_stats.team_id:
			defender.bleed_stacks += 1
			TalentManager.reset_talent(attacker, "bleed")
			if defender.bleed_stacks >= BLEED_MAX_STACKS:
				var level = _get_effective_talent_level(attacker, "bleed")
				var percent = BLEED_DAMAGE_PERCENT[level - 1]
				var bleed_damage = int(defender.unit_stats.max_hp * percent)
				SignalBus.request_damage_popup.emit(defender.global_position, bleed_damage, false, false, false)
				var bleed_dead = defender.apply_damage(bleed_damage)
				defender.bleed_stacks = 0
				if bleed_dead:
					if _try_revive(defender): return false
					return true

	if BossMechanicManager:
		damage = BossMechanicManager.modify_damage_to_boss(attacker, defender, damage)

	if DEBUG_DAMAGE_LOG:
		print("[伤害] %s → %s | 最终=%d | HP %d→%d | 攻方武器=%s" % [
			attacker.unit_stats.unit_name if attacker else "环境",
			defender.unit_stats.unit_name,
			damage, defender.hit_points, max(0, defender.hit_points - damage),
			attacker.get_equipped_weapon_id() if attacker else "-"
		])

	var old_hp : int = defender.hit_points

	var defeated = defender.apply_damage(damage)
	# ★ v7.24：盾卫【护盾】——受击后产生一次护盾（只在真受伤且存活时）
	if not defeated and TalentManager.has_passive(defender, "pass_shield"):
		StatusManager.apply(defender, StatusManager.SHELL)
	if show_popup:
		SignalBus.request_damage_popup.emit(defender.global_position, damage, is_crit, false, false)
	_play_hurt_effect(defender, attacker)

	# ★ v7.27：旧「烈焰攻击附带灼烧」觉醒机制已删除——灼烧现在只来自灼烧流派词条的异常施加层。

	# ★ v6.62y / v6.63：异常状态——只由普攻/技能主伤害触发施加/消费；
	#   溅射 / AOE / 追击 / 反击传 trigger_abnormal=false，只结算附加伤害。
	if trigger_abnormal and not defeated and is_instance_valid(attacker) and damage > 0 \
			and defender.unit_stats.team_id != attacker.unit_stats.team_id:
		# 消费端优先：目标已有对应异常且攻击方有消费词条时引爆（DOT 击杀归引爆者）
		var consume_dmg : int = AbnormalManager.consume_on_attack(attacker, defender)
		if consume_dmg > 0 and defender.hit_points <= 0:
			defeated = true
			if not _try_revive(defender):
				return true
		# 施加端：按累积条给目标施加异常（放在消费之后，避免刚上的异常被自己立刻引爆吃掉）
		AbnormalManager.apply_from_attack(attacker, defender)
		# ★ v7.62：出血/眩晕/死亡枯萎累积（由技能/敌人配置 status_apply_on_hit 提供）
		for buid : String in attacker.status_apply_on_hit.keys():
			StatusBuildupManager.add_buildup(defender, buid,
				int(attacker.status_apply_on_hit[buid]), attacker)
		# ★ v7.64：被赋予状态改由防具 build 触发——读取四个施加词条的聚合量累积。
		#   词条值经 get_scaled_affix_value 按属性缩放，满目标阈值才施加对应状态。
		# ★ v8.x：技能驱动的累积施加——Boss 专属「枯萎之息」的死亡枯萎走这里。
		#   一次攻击只施加一次：多段技能（剑舞式）会多次进本函数，若逐段累加
		#   三段的技能一回合就能打满，与「连续几回合被同类攻击」的设计口径不符。
		if attacker.has_meta("skill_status_on_hit") and not attacker.get_meta("skill_soh_applied", false):
			var skill_soh : Variant = attacker.get_meta("skill_status_on_hit")
			if skill_soh is Dictionary and not (skill_soh as Dictionary).is_empty():
				attacker.set_meta("skill_soh_applied", true)
				var filled : bool = false
				for buid2 : String in (skill_soh as Dictionary).keys():
					if StatusBuildupManager.add_buildup(defender, buid2,
							int((skill_soh as Dictionary)[buid2]), attacker):
						filled = true
				# 只报「在累积 / 已满」不报具体数字——与累积条不做 UI 的口径一致，让玩家猜而非算
				var dname : String = defender.unit_stats.display_name
				if dname == "":
					dname = defender.unit_stats.unit_name
				if filled:
					SignalBus.request_hint_override.emit("★ 枯萎之息 · %s 死亡枯萎已满" % dname, 1.6)
				else:
					SignalBus.request_hint_override.emit("★ 枯萎之息 · %s 死亡枯萎累积中" % dname, 1.2)
		_apply_status_affixes(attacker, defender)

	# ★ 受击端「寒霜」给攻击方上冻寒：这属于攻击方命中收益，目标被击杀也不能吞掉。
	#   单独放在 defeated 判断之外；消费端引爆仍只在目标存活时走上面的分支。
	if trigger_abnormal and damage > 0 and is_instance_valid(attacker) \
			and defender.unit_stats.team_id != attacker.unit_stats.team_id:
		AbnormalManager.apply_frost_on_hit(defender, attacker)

	if BossMechanicManager and BossMechanicManager.has_method("process_damage_phase"):
		var phase_result: Dictionary = BossMechanicManager.process_damage_phase(defender, attacker, damage, old_hp)
		if phase_result.get("prevent_death", false):
			defeated = false
		elif defender.hit_points > 0:
			defeated = false

	# ★ v7.27：吸血流——吸血率按信仰缩放（词条值×信仰÷10）
	# ★ v8.x：吸血套只保留「攻击造成伤害→回复自身 HP」这一效果（damage_lifesteal）；
	#   三件套「血契」= 每次攻击的吸血比例额外 +10%（无条件、无次数限制，不做溢出转盾）。
	#   ★ v8.x：套装吸血与血契同样按流派主属性（信仰）缩放（属性 10 = 基准）。
	#   三者合并为一次治疗。
	var blood_pact_bonus : float = 0.0
	if is_instance_valid(attacker) and SetBonusManager.has_school_set(attacker, "set_blood_pact"):
		blood_pact_bonus = SetBonusManager.get_school_set_value(attacker, "set_blood_pact", "lifesteal_bonus", 0.1)
	var ls_total : float = attacker.get_scaled_affix_value_float("lifesteal") \
		+ SetBonusManager.get_unit_set_effect_value(attacker, "damage_lifesteal") + blood_pact_bonus
	if ls_total > 0.0 and damage > 0:
		CombatHeal.apply(attacker, int(damage * ls_total))

	if not defeated and defender.relic_turn_first_hit_regen > 0.0 and not defender.relic_turn_first_hit_regen_used:
		CombatHeal.apply(defender, int(damage * defender.relic_turn_first_hit_regen))
		defender.relic_turn_first_hit_regen_used = true

	if defeated and defender.relic_auto_revive_available:
		CombatHeal.fill(defender)
		defender.relic_auto_revive_available = false
		if defender.relic_phoenix_revive_attack_bonus > 0.0:
			defender.buff_attack_percent += defender.relic_phoenix_revive_attack_bonus
		return false

	if defeated and _try_revive(defender): return false

	return defeated


## 击退致死的表现补救：目标 HP 已归零时，apply_knockback 的安全检查会跳过位移，
## 导致"带推动的攻击把人打死"时原地消失、看不到推动。这里在死亡动画之前补播一次
## 纯位移（只改视觉 position，不结算撞击伤害/眩晕——已死无意义），await 到位后再死。
func _play_death_knockback(attacker: Unit, defender: Unit, kb: int) -> void:
	if kb <= 0 or not is_instance_valid(attacker) or not is_instance_valid(defender): return
	var diff : Vector2i = defender.grid_cell - attacker.grid_cell
	var dir : Vector2i = Vector2i(signi(diff.x), signi(diff.y))
	if dir == Vector2i.ZERO: return
	var info : Dictionary = GridPushManager.resolve(attacker, defender, kb, dir, true)
	var tween: Tween = GridPushManager.play_travel(defender, dir, info, true)
	if tween:
		await tween.finished


## 击退表现+结算（v7.31 起唯一来源 = 身份爆发 burst_trait.knockback，且只在爆发态普攻触发）。
##   kb: 格数；main_damage: 本次主伤害，位置后果按其 50% 结算。
##   dir / resolved: 可选的预计算方向与落点；缺省时这里现算。
##   在本次攻击所有伤害段打完后调用——先播位移动画（表现），再用同一落点提交
##   逻辑位置与撞击伤害（结算），保证击退发生在最后一次伤害之后。
func apply_knockback(attacker: Unit, defender: Unit, kb: int, main_damage: int, \
		dir: Vector2i = Vector2i.ZERO, resolved: Dictionary = {}) -> void:
	if kb <= 0 or not is_instance_valid(attacker) or not is_instance_valid(defender):
		return
	if defender.hit_points <= 0:
		return
	if dir == Vector2i.ZERO:
		var diff : Vector2i = defender.grid_cell - attacker.grid_cell
		# ★ 斜向攻击沿斜向格子推（只看斜前方一格，不要求正交方向为空）
		dir = Vector2i(signi(diff.x), signi(diff.y))
	if dir == Vector2i.ZERO:
		return
	attacker.set_meta("kb_applied_this_attack", true)
	# 所有攻击段打完后的此刻才启动位移动画（保证击退发生在最后一次伤害之后）；
	# resolve 与 push 共用同一落点，避免表现与结算不一致。
	var info: Dictionary = resolved if not resolved.is_empty() else GridPushManager.resolve(attacker, defender, kb, dir)
	# ★ 先播位移动画并等待到位，再结算撞击伤害/死亡——保证"先推到格子，再表演死亡"
	var travel_tween: Tween = GridPushManager.play_travel(defender, dir, info)
	if travel_tween:
		await travel_tween.finished
	var kb_res: Dictionary = GridPushManager.push(attacker, defender, kb, dir, main_damage, info)
	# ★ v8.x：击退改变了站位，壁垒/龙威光环覆盖随之变化——
	#   发信号让战场按「被推单位」判断是否需要重绘（只有光环提供者被推才全量刷新）。
	if int(kb_res.get("moved", 0)) > 0 and SignalBus.has_signal("request_refresh_aura_ranges"):
		SignalBus.request_refresh_aura_ranges.emit(defender)
	var events: Array = kb_res.get("events", [])
	var hints: Array[String] = []
	var popup_idx : int = 0
	for ev_v in events:
		if not (ev_v is Dictionary):
			continue
		var ev: Dictionary = ev_v as Dictionary
		var victim_v: Variant = ev.get("unit", null)
		if not (victim_v is Unit):
			continue
		var victim: Unit = victim_v as Unit
		if not is_instance_valid(victim) or victim.hit_points <= 0:
			continue
		var source: Unit = attacker
		var source_v: Variant = ev.get("source", null)
		if source_v is Unit and is_instance_valid(source_v as Unit):
			source = source_v as Unit
		var dmg: int = int(ev.get("damage", 0))
		if dmg > 0:
			match str(ev.get("kind", "")):
				"wall":
					hints.append("撞墙/撞友军！%s 受 %d 伤害" % [victim.unit_stats.unit_name, dmg])
				"unit_collision":
					hints.append("连撞！%s 受 %d 伤害（%s 不再二次扣）" % [
						victim.unit_stats.unit_name, dmg, defender.unit_stats.unit_name])
				"danger":
					hints.append("推入危险地形！额外 %d 伤害" % dmg)
			# ★ 二次伤害跳字延后到主伤害跳字之后，且多个位置后果依次出现
			await apply_position_damage(victim, dmg, source, \
				POSITION_POPUP_DELAY + float(popup_idx) * POSITION_POPUP_GAP)
			popup_idx += 1
		var st: int = int(ev.get("stun", 0))
		if st > 0 and is_instance_valid(victim) and victim.hit_points > 0:
			StatusManager.apply(victim, StatusManager.STUN, {"rounds": st})
	if hints.size() > 0:
		SignalBus.request_hint_override.emit(hints[hints.size() - 1], 0.9)


## ★ v6.68：位置后果伤害统一出口（撞墙 / 连撞 / 危险地形）。
##   不触发异常、不触发异常消费，只算附加伤害；击杀归属 source，死亡清理与主伤害同口径。
##   popup_delay > 0 时跳字延后发射，确保与主伤害跳字是「先主后次」的顺序关系。
func apply_position_damage(victim: Unit, damage: int, source: Unit, popup_delay: float = 0.0) -> void:
	if not is_instance_valid(victim) or victim.hit_points <= 0 or damage <= 0:
		return
	var real_source: Unit = source
	if not is_instance_valid(real_source):
		real_source = victim
	var popup_pos : Vector2 = victim.global_position
	var defeated: bool = _apply_damage_with_effects(victim, damage, real_source, false, false, false)
	if popup_delay > 0.0:
		_emit_delayed_damage_popup(popup_pos, damage, popup_delay)
	else:
		SignalBus.request_damage_popup.emit(popup_pos, damage, false, false, false)
	if not defeated:
		return
	if _try_boss_revive(victim, real_source):
		return
	_on_kill(real_source, victim)
	await _play_death_animation(victim)
	if not is_instance_valid(victim):
		return
	UnitManager.unregister_unit(victim)
	victim.queue_free()


## 位置后果跳字延后发射（不阻塞攻击链）：用真实时间计时，避免倍速下顺序错乱。
func _emit_delayed_damage_popup(world_pos: Vector2, damage: int, delay: float) -> void:
	await get_tree().create_timer(delay, true, false, true).timeout
	SignalBus.request_damage_popup.emit(world_pos, damage, false, false, false)


# ============================================================
#  ★ v6.2 灰烬：移动留下燃烧地块
# ============================================================

# ★ v7.24：灰烬地块逻辑已抽离到 AshTileSystem；以下为兼容薄包装，外部调用不变。
func reset_ash_tiles() -> void:
	AshTileSystem.reset()


func tick_ash_tiles() -> void:
	AshTileSystem.tick()


func tick_ash_tile_damage() -> void:
	await AshTileSystem.tick_delayed_damage()


func place_ash_tile_at(cell: Vector2i, tile_owner: Unit, damage: int, duration: int = 1) -> void:
	AshTileSystem.place_at(cell, tile_owner, damage, duration)


func trigger_ash_tile(unit: Unit) -> void:
	AshTileSystem.trigger_on_step(unit)


func drop_ash_land_tile(unit: Unit) -> void:
	if not is_instance_valid(unit) or not TalentManager.has_passive(unit, "pass_ash_land"): return
	var origin : Vector2i = unit.previous_grid_cell
	if origin == unit.grid_cell or origin == Vector2i(-1, -1): return
	# 移动触发没有"本次伤害"，用面板攻击力作为统一 base
	var atk : int = maxi(1, int(get_current_attack_base(unit)))
	_place_passive_ash_tile(unit, origin, "pass_ash_land", atk)


func drop_ash_flame_tile(attacker: Unit, target: Unit, dealt_damage: int = -1) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(target): return
	if not TalentManager.has_passive(attacker, "pass_ash_flame"): return
	# 攻击触发按本次实际伤害（含技能倍率/暴击）作为 base
	var base : int = dealt_damage if dealt_damage > 0 else calculate_damage(attacker, target)
	_place_passive_ash_tile(attacker, target.grid_cell, "pass_ash_flame", base)


## ★ v7.47：灰烬之地 / 灰烬火焰共用同一套地块伤害计算与结算参数，
##   两者只在「释放位置」（起点格 vs 目标格）与「base 来源」（移动无伤害时用攻击力 vs 本次伤害）上不同。
func _place_passive_ash_tile(tile_owner: Unit, cell: Vector2i, passive_id: String, base_damage: int) -> void:
	var p : Dictionary = TalentManager.get_passive_params(tile_owner, passive_id)
	var dmg : int = maxi(1, int(float(maxi(1, base_damage)) * float(p.get("ash_damage_percent", 0.6))))
	place_ash_tile_at(cell, tile_owner, dmg, int(p.get("ash_duration", 1)))


func drop_ash_tile(_unit: Unit) -> void:
	# ★ v7.27：旧「灰烬移动留地块」觉醒机制已删除。保留空函数壳兼容 Battlefield 调用。
	pass



func _consume_first_spell_free(attacker: Unit) -> bool:
	if attacker == null: return false
	if not attacker.relic_first_spell_free_available: return false
	if attacker.relic_first_spell_free_remaining <= 0:
		attacker.relic_first_spell_free_available = false
		return false
	var wt : String = attacker.get_weapon_type()
	if wt != "spellbook" and wt != "staff": return false
	attacker.relic_first_spell_free_remaining -= 1
	if attacker.relic_first_spell_free_remaining <= 0:
		attacker.relic_first_spell_free_available = false
	return true


func _try_revive(defender: Unit) -> bool:
	if not TalentManager.is_talent_ready(defender, "revive"): return false
	defender.hit_points = defender.unit_stats.max_hp
	defender.update_hp_label()
	SignalBus.request_damage_popup.emit(defender.global_position, defender.hit_points, false, false, true)
	TalentManager.reset_talent(defender, "revive")
	return true


func _get_effective_talent_level(unit: Unit, talent_id: String) -> int:
	if unit.unit_stats.team_id != 0: return 1
	return TalentManager.get_talent_level(unit.unit_stats.unit_name, talent_id)


## ★ v8.x：三件套「壁垒」——护盾被物理攻击消耗时，对攻击者施加减速并反击（每回合 1 次）。
func _trigger_bastion(defender: Unit, attacker: Unit) -> void:
	if not is_instance_valid(defender) or not is_instance_valid(attacker): return
	if defender.unit_stats.team_id == attacker.unit_stats.team_id: return
	if not SetBonusManager.has_school_set(defender, "set_bastion"): return
	if int(defender.get_meta("bastion_used_turn", -1)) == Globals.current_battle_turn: return
	defender.set_meta("bastion_used_turn", Globals.current_battle_turn)
	var cfg : Dictionary = SetBonusManager.get_school_set("set_bastion")
	var slow_rounds : int = maxi(1, int(cfg.get("slow_rounds", 1)))
	StatusManager.apply(attacker, StatusManager.SLOW, {"rounds": slow_rounds})
	var cbase : int = calculate_damage(defender, attacker)
	# ★ v8.x：反击比例按流派主属性（力量）缩放
	var cdmg : int = maxi(1, int(float(cbase) * SetBonusManager.get_school_set_value(defender, "set_bastion", "counter_ratio", 0.5)))
	var dead : bool = attacker.apply_damage(cdmg)
	SignalBus.request_damage_popup.emit(attacker.global_position, cdmg, false, false, false)
	SignalBus.request_hint_override.emit("壁垒 · 护盾反震 %d" % cdmg, 0.9)
	if dead and is_instance_valid(attacker):
		_on_kill(defender, attacker)


func _can_counter_attack(attacker: Unit, defender: Unit) -> bool:
	if not defender.can_counter(): return false
	# ★ v6.68：被夹击（四周≥2 名攻击方单位）时无法反击
	if PositionManager.flanking_denies_counter() and PositionManager.is_flanked(defender, attacker):
		return false
	var def_weapon_type = defender.get_weapon_type()
	if def_weapon_type == "" or def_weapon_type == "staff": return false
	# ★ v4.8：武器内联 unit_stats，无武器直接不能反击
	if defender.unit_stats.weapon_name == "": return false
	var def_min_range : int = defender.get_effective_min_attack_range()
	var def_max_range : int = defender.get_effective_attack_range()
	var dist = abs(defender.grid_cell.x - attacker.grid_cell.x) + abs(defender.grid_cell.y - attacker.grid_cell.y)
	return dist >= def_min_range and dist <= def_max_range
	

func _execute_counter(attacker: Unit, defender: Unit) -> void:
	var counter_damage = calculate_damage(defender, attacker)
	if defender.relic_counter_damage_bonus > 0.0:
		counter_damage = int(counter_damage * (1.0 + defender.relic_counter_damage_bonus))
	# ★ v8.x：反击词条按敏捷缩放（词条值×敏捷÷10），与描述一致
	var counter_bonus : float = defender.get_scaled_affix_value_float("counter")
	counter_damage = int(counter_damage * (1.0 + counter_bonus))
	if TalentManager.is_talent_ready(defender, "counter_boost"):
		var level = _get_effective_talent_level(defender, "counter_boost")
		counter_damage = int(counter_damage * COUNTER_BOOST_MULT[level - 1])
		TalentManager.reset_talent(defender, "counter_boost")
	await _play_lunge_attack(defender, attacker)
	await get_tree().create_timer(PRE_DAMAGE_DELAY, true, false, true).timeout
	var attacker_dead = attacker.apply_damage(counter_damage)
	# ★ 反击按普攻表现：清掉反击方上次主动攻击残留的技能 id，避免误播技能特效
	if defender.has_meta("current_attack_skill_id"):
		defender.remove_meta("current_attack_skill_id")
	_play_hurt_effect(attacker, defender)
	SignalBus.request_damage_popup.emit(attacker.global_position, counter_damage, false, false, false)
	await get_tree().create_timer(POST_DAMAGE_DELAY, true, false, true).timeout
	if attacker_dead:
		if _try_boss_revive(attacker, defender):
			# ★ v5.0：反击把 boss 打到变形复活 → 反击方算命中
			if defender.unit_stats.team_id == 0:
				SoulFireManager.on_hit(1)
			return
		_on_kill(defender, attacker)   # 内部 on_kill(1)（team 0 时）
		await _play_death_animation(attacker)
		UnitManager.unregister_unit(attacker)
		attacker.queue_free()
	else:
		# ★ v5.0：反击命中但未击杀 → 反击方算命中
		if defender.unit_stats.team_id == 0:
			SoulFireManager.on_hit(1)
		# ★ v6.70 方案A：钩子遗物「霜铁反噬」——反击命中后给攻击者挂冻寒（遗物效果，保留）。
		if defender.relic_counter_frost > 0:
			AbnormalManager.apply_forced(attacker, AbnormalManager.TYPE_FROST, defender,
				BuildManager.get_effective_school_level(defender, "冰冻"), "epic")
			SignalBus.request_hint_override.emit("霜铁反噬 · %s 冻寒" % attacker.unit_stats.unit_name, 0.8)


## 参数故意不写 Unit 类型：execute_attack 是一长串 await，
## 期间 attacker/defender 可能被连锁击杀并 queue_free。
## 若参数是类型化的 Unit，GDScript 会在调用处就对已释放对象做类型检查并报错
## （"previously freed ... not a subclass of expected class"），
## 函数体里的 is_instance_valid 根本没机会执行。改成无类型后由函数内自己判活。
func _is_alive(u) -> bool:
	if u == null or not is_instance_valid(u):
		return false
	return u.hit_points > 0

func _wait_dialogue() -> void:
	while Globals.is_dialogue_active:
		await get_tree().process_frame
		if not is_instance_valid(self):
			return

## v5.11：等待对话结束，带超时兜底 + 信号竞态保护（对齐 Battlefield._await_dialogue_with_timeout）。
## 覆盖三种会永久挂起、进而锁死战斗输入的场景：
##  1) play_dialogue_by_id 返回 true 但 DialogueUI 未加载 → dialogue_finished 永不发出
##  2) dialogue_finished 在 await 建立前就发出 → 永远等不到该信号
##  3) 对话被其他系统中途打断/重置 → 信号丢失
func _await_dialogue_with_timeout(timeout_sec: float = 6.0) -> void:
	if not Globals.is_dialogue_active:
		return
	# GDScript lambda 按值捕获，用单元素字典做 holder 获得引用语义（避免 CONFUSABLE_CAPTURE_REASSIGNMENT）
	var holder : Dictionary = {"finished": false}
	var on_finished := func(): holder["finished"] = true
	if not DialogueManager.dialogue_finished.is_connected(on_finished):
		DialogueManager.dialogue_finished.connect(on_finished, CONNECT_ONE_SHOT)

	var start_ms : int = Time.get_ticks_msec()
	var timeout_ms : int = int(timeout_sec * 1000.0)
	while not holder["finished"] and Globals.is_dialogue_active:
		if not is_instance_valid(self):
			break
		if Time.get_ticks_msec() - start_ms > timeout_ms:
			push_warning("[CombatManager] 击杀对话等待超时(%ds)，强制关闭以避免输入锁死" % int(timeout_sec))
			DialogueManager.reset()
			Globals.is_dialogue_active = false
			break
		await get_tree().process_frame
	if DialogueManager.dialogue_finished.is_connected(on_finished):
		DialogueManager.dialogue_finished.disconnect(on_finished)

func _finish_attack(attacker: Unit, _defender: Unit, free_action: bool = false) -> void:
	if free_action:
		attacker.has_attacked = true
		attacker.has_acted = false
		attacker.movement_after_attack = true
	else:
		attacker.mark_attacked()
	_post_attack_check(attacker)


func _show_menu_after_action(unit: Unit):
	_post_attack_check(unit)


func _post_attack_check(unit: Unit):
	if TurnManager.current_turn_team != TurnManager.Team.PLAYER: return
	if unit.unit_stats.team_id != 0: return
	if unit.remaining_move < 0: unit.remaining_move = 0
	# ★ v7.34：战斗已结束（如击杀最后敌人触发胜利）时，绝不保留选中态——
	#   胜利表演期间光标会锁成紫红选中、看起来像卡在正常操作之外。
	if TurnManager.is_game_over:
		TurnManager.finish_unit_action(unit)
		InputManager.selected_unit = null
		InputManager.interaction_phase = InputManager.Phase.IDLE
		return
	if unit.has_acted or not unit.can_act_this_turn:
		TurnManager.finish_unit_action(unit)
		InputManager.selected_unit = null
		InputManager.interaction_phase = InputManager.Phase.IDLE
		return
	# ★ v7.35：攻击结束后 has_attacked 正常必为 true（mark_attacked 设置）。
	#   若此处为 false，只可能是 _try_burst_extra_action() 为了给"爆发再动"重置了它。
	#   这种情况下保持选中会让光标锁成紫红选中态、看起来卡住——改为清除选中回到正常操作。
	#   注意：只清选中，不 finish_unit_action / 不灰显，飞马仍保有这次再动能力，玩家可自行点选继续操作。
	if not unit.has_attacked:
		InputManager.selected_unit = null
		InputManager.interaction_phase = InputManager.Phase.IDLE
		SignalBus.request_clear_highlight.emit()
		return
	InputManager.selected_unit = unit
	InputManager.interaction_phase = InputManager.Phase.IDLE
	# ★ v6.72：技能释放后冷却数已变化——先清 hover info 缓存再刷新，
	#   否则鼠标停在同一单位时 _on_request_show_info 会 early-return，看不到新倒数。
	SignalBus.request_hide_info.emit()
	SignalBus.request_show_info.emit(unit)


func _face_each_other(attacker: Unit, defender: Unit):
	if not is_instance_valid(attacker) or not is_instance_valid(defender): return
	var dir = defender.grid_cell - attacker.grid_cell
	if dir.x != 0:
		attacker.set_facing_direction(Vector2(sign(dir.x), 0))
		defender.set_facing_direction(Vector2(-sign(dir.x), 0))


func _calc_staff_heal(attacker: Unit, defender: Unit) -> int:
	var s = attacker.unit_stats
	if s.weapon_name == "":
		return 0

	var base_pct : float = float(s.heal_effect.get("base_heal_percent", 0.0))
	if base_pct > 0.0:
		var faith_pct : float = float(s.heal_effect.get("faith_percent_per_point", 0.01))
		var heal_pct : float = base_pct + s.faith * faith_pct
		return maxi(1, int(defender.unit_stats.max_hp * heal_pct))

	var base_heal : int = int(s.heal_effect.get("base_heal", 0))
	var faith_bonus : float = s.faith * float(s.heal_effect.get("faith_multiplier", 1.0))
	return maxi(1, int(base_heal + faith_bonus))


## ★ v6.81：预览/菜单统一口径的预计治疗量——含燃烧治疗加成与爆发态倍率。
##   与 _execute_heal 的最终落血一致，避免"菜单写 +11、实际跳 +25"的困惑。
func get_expected_heal_preview(attacker: Unit, defender: Unit) -> int:
	if not is_instance_valid(attacker) or not is_instance_valid(defender):
		return 0
	var total : int = get_expected_heal_amount(attacker, defender)
	if SoulFireManager.is_unit_bursting(attacker):
		var bt : Dictionary = SoulFireIdentity.get_burn_trait(
			attacker.unit_stats.unit_name, attacker.unit_stats.advanced_class)
		total = int(total * (1.0 + float(bt.get("heal_bonus", 0.0))))
	var actual : int = mini(defender.hit_points + total, defender.unit_stats.max_hp) - defender.hit_points
	# ★ v7.07：爆发治疗全局倍率已删，只保留上方 burst_trait 的治疗加成与 _execute_heal 一致。
	return actual


func get_expected_heal_amount(attacker: Unit, defender: Unit) -> int:
	var total_heal : int = _calc_staff_heal(attacker, defender)

	if attacker.relic_heal_bonus > 0.0:
		total_heal = int(total_heal * (1.0 + attacker.relic_heal_bonus))

	# ★ v8.x：治疗量词条按信仰缩放（词条值×信仰÷10），与描述一致
	var heal_affix_bonus : float = attacker.get_scaled_affix_value_float("heal_boost")
	# ★ v7.64：圣疗 pass_holy_wound 提供固定治疗强化（原圣伤已改为纯数值被动）
	if TalentManager.has_passive(attacker, "pass_holy_wound"):
		heal_affix_bonus += float(TalentManager.get_passive_params(attacker, "pass_holy_wound").get("heal_boost", 0.0))
	# ★ v8.x：牧师「群体治愈」常驻治疗量 +20%
	heal_affix_bonus += TalentManager.get_initial_passive_float(attacker, "passive_heal_boost")
	total_heal = int(total_heal * (1.0 + heal_affix_bonus))

	if TalentManager.is_talent_ready(attacker, "heal_boost"):
		var level = _get_effective_talent_level(attacker, "heal_boost")
		total_heal = int(total_heal * HEAL_BOOST_MULT[level - 1])

	return total_heal


func execute_emergency_heal(attacker: Unit, target: Unit) -> bool:
	if not is_instance_valid(attacker) or not is_instance_valid(target):
		return false
	if attacker.unit_stats.team_id != 0 or target.unit_stats.team_id != 0:
		return false
	if target.hit_points >= target.unit_stats.max_hp:
		SignalBus.request_hint_override.emit("目标未受伤", 1.0)
		return false

	var cost : int = SoulFireManager.get_emergency_heal_cost()
	if not SoulFireManager.can_spend(cost):
		SignalBus.request_hint_override.emit("魂火不足（需 %d）" % cost, 1.2)
		return false

	SoulFireManager.spend(cost)
	Globals.is_performing_action = true

	var heal_amount : int = get_expected_emergency_heal(attacker, target)

	if attacker.relic_heal_bonus > 0.0:
		heal_amount = int(heal_amount * (1.0 + attacker.relic_heal_bonus))
	var heal_affix_bonus : float = attacker.get_scaled_affix_value_float("heal_boost")
	heal_amount = int(heal_amount * (1.0 + heal_affix_bonus))

	# ★ v7.26：回血表现统一走 CombatHeal（急救出音效）
	var actual : int = CombatHeal.apply(target, heal_amount, false, true, true, false)
	SignalBus.request_hint_override.emit("急救 +%d（-%d 魂火）" % [actual, cost], 1.5)

	attacker.mark_attacked()
	_finish_attack(attacker, target)

	await get_tree().create_timer(PERFORMANCE_DURATION, true, false, true).timeout
	Globals.is_performing_action = false
	return true


func get_expected_emergency_heal(attacker: Unit, target: Unit) -> int:
	if not is_instance_valid(attacker) or not is_instance_valid(target):
		return 0
	var heal_pct : float = 0.5
	var heal_amount : int = maxi(1, int(target.unit_stats.max_hp * heal_pct))
	if attacker.relic_heal_bonus > 0.0:
		heal_amount = int(heal_amount * (1.0 + attacker.relic_heal_bonus))
	var affix_bonus : float = attacker.get_scaled_affix_value_float("heal_boost")
	heal_amount = int(heal_amount * (1.0 + affix_bonus))
	return heal_amount
