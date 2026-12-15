extends Node
class_name StatusManager

## ============================================================
##  StatusManager — 单位状态统一入口（v7.57）
## ============================================================
##  架构分工：
##   · 触发/消除/查询/倒计时 —— 本模块（唯一入口，含状态互动与互斥抵消）
##   · 状态字段落地与刷新   —— CombatStatus（纯状态操作层）
##   · 头顶图标显示         —— UnitStatusIcons（纯显示层）
##
##  设计目标：
##   1) 所有状态施加/消除都调 apply()/remove()，不再散落直接改字段；
##   2) 状态间互动（触发判断）与互斥抵消在 INTERACTIONS / MUTEX 表里声明，
##      改规则只动这张表，不改战斗代码；
##   3) 新增状态只需在 STATUS_DEFS 登记 id + 显示规格 + 落地 handler。
##
##  兼容口径：现有字段（shell_guard/stun_rounds/abnormal_stacks 等）保持不变，
##  本模块只做收口转发，不改变任何数值或时序。
## ============================================================

# ---- 状态 id 常量（规则表与调用方统一用这些 id） ----
## ★ v8.x：CombatManager 的光环查询是 static 纯函数。本模块的推导函数也是 static，
##   在静态上下文里用 autoload 单例名（CombatManager.xxx）调用会触发
##   STATIC_CALLED_ON_INSTANCE 警告——改用脚本类静态调用（不经过实例）。
const _CombatMgrScript := preload("res://function/global/CombatManager.gd")

const SHELL : String = "shell"              # 护甲（免疫一次物理）
const STUN : String = "stun"                # 眩晕（跳过行动；技能/累积触发共用）
const HIDE : String = "hide"                # 隐藏（敌方 AI 不可见）
const STOCKPILE : String = "stockpile"      # 蓄力（上回合未攻击）
const BURN : String = "burn"                # 灼烧
const FROST : String = "frost"              # 冻寒
const POISON : String = "poison"            # 中毒
const NO_HEAL : String = "no_heal"          # 禁疗
const SLOW : String = "slow"                # 减速
const VULNERABLE : String = "vulnerable"    # 易伤（受到伤害 ×1.2 + 目标减伤 ×0.7）

## ★ v7.99：属性升降标记状态（头顶箭头图标专用，非数值来源）。
##   这些状态由「装备的技能 / 词条 / 常驻效果」激活，不参与伤害公式；
##   数值仍走各自的 effect_params / affix 结算，箭头只做可视化提示。
const STAT_ATK_UP : String = "atk_up"
const STAT_ATK_DOWN : String = "atk_down"
const STAT_MAG_UP : String = "mag_up"
const STAT_MAG_DOWN : String = "mag_down"
const STAT_PDEF_UP : String = "pdef_up"
const STAT_PDEF_DOWN : String = "pdef_down"
const STAT_MDEF_UP : String = "mdef_up"
const STAT_MDEF_DOWN : String = "mdef_down"
const STAT_FAITH_UP : String = "faith_up"
const STAT_FAITH_DOWN : String = "faith_down"
const STAT_AGI_UP : String = "agi_up"
const STAT_AGI_DOWN : String = "agi_down"
const STAT_HP_UP : String = "hp_up"
const STAT_HP_DOWN : String = "hp_down"
const STAT_STATUS_IDS : Array = [
	STAT_ATK_UP, STAT_ATK_DOWN, STAT_MAG_UP, STAT_MAG_DOWN,
	STAT_PDEF_UP, STAT_PDEF_DOWN, STAT_MDEF_UP, STAT_MDEF_DOWN,
	STAT_FAITH_UP, STAT_FAITH_DOWN, STAT_AGI_UP, STAT_AGI_DOWN,
	STAT_HP_UP, STAT_HP_DOWN,
]

## 状态定义：id -> {field, category, display, permanent}
##   field      : 落地字段（异常类走 abnormal_stacks 的 turns 剩余回合，字段名为空）
##   category   : buff/debuff/neutral，供互动规则判定
##   permanent  : true=无回合倒计时（靠事件消除，如护盾/隐藏）
const STATUS_DEFS : Dictionary = {
	SHELL:      {"field": "shell_guard",        "category": "buff",   "permanent": true},
	STUN:       {"field": "stun_rounds",        "category": "debuff", "permanent": false},
	HIDE:       {"field": "hide_ready",         "category": "buff",   "permanent": true},
	STOCKPILE:  {"field": "stockpile_ready",    "category": "buff",   "permanent": true},
	BURN:       {"field": "",                   "category": "debuff", "permanent": false},
	FROST:      {"field": "",                   "category": "debuff", "permanent": false},
	POISON:     {"field": "",                   "category": "debuff", "permanent": false},
	NO_HEAL:    {"field": "no_heal_rounds",     "category": "debuff", "permanent": false},
	SLOW:       {"field": "abnormal_slow_rounds", "category": "debuff", "permanent": false},
	VULNERABLE: {"field": "vulnerable_rounds",  "category": "debuff", "permanent": false},
	# ★ v7.99：属性标记统一落在 Unit.stat_status_flags 字典里（permanent=无回合）
	STAT_ATK_UP:   {"field": "stat_status_flags", "category": "buff",   "permanent": true},
	STAT_ATK_DOWN: {"field": "stat_status_flags", "category": "debuff", "permanent": true},
	STAT_MAG_UP:   {"field": "stat_status_flags", "category": "buff",   "permanent": true},
	STAT_MAG_DOWN: {"field": "stat_status_flags", "category": "debuff", "permanent": true},
	STAT_PDEF_UP:  {"field": "stat_status_flags", "category": "buff",   "permanent": true},
	STAT_PDEF_DOWN:{"field": "stat_status_flags", "category": "debuff", "permanent": true},
	STAT_MDEF_UP:  {"field": "stat_status_flags", "category": "buff",   "permanent": true},
	STAT_MDEF_DOWN:{"field": "stat_status_flags", "category": "debuff", "permanent": true},
	STAT_FAITH_UP: {"field": "stat_status_flags", "category": "buff",   "permanent": true},
	STAT_FAITH_DOWN:{"field": "stat_status_flags", "category": "debuff", "permanent": true},
	STAT_AGI_UP:   {"field": "stat_status_flags", "category": "buff",   "permanent": true},
	STAT_AGI_DOWN: {"field": "stat_status_flags", "category": "debuff", "permanent": true},
	STAT_HP_UP:    {"field": "stat_status_flags", "category": "buff",   "permanent": true},
	STAT_HP_DOWN:  {"field": "stat_status_flags", "category": "debuff", "permanent": true},
}

## 易伤倍率：独立于异常的伤害放大，接入 CombatManager 主伤害公式。
## ★ v7.69：从 ×1.5 下调到 ×1.3，且不再清空目标减伤（改为减半），
##   避免异常 Build 覆盖暴击/守护/吸血的选择空间。
## ★ v8.x：灼烧/冻寒施加自带易伤过强，进一步降级为 ×1.2、目标减伤 ×0.7；
##   中毒不再附带易伤（改走禁疗/减速弱化路线）。
const VULNERABLE_MULT : float = 1.2
const VULNERABLE_REDUCTION_FACTOR : float = 0.7
## 独立易伤（无绑定源）默认持续 3 回合；被状态触发时则跟随该状态的剩余回合。
const VULNERABLE_DEFAULT_ROUNDS : int = 3

## 互斥表：施加 key 时若目标已有 conflicts 中的任一状态，按 mode 处理。
##   mode = "block"（拒绝本次施加，默认）| "replace"（清掉旧状态再施加）
##   ★ 规则改写入口：在这里增删即可，无需动战斗代码。
const MUTEX : Array = [
	# 隐藏/蓄力是被保护的收益状态：目标处于其中时，本次眩晕直接被拒绝（不清除旧状态）
	{"apply": STUN, "conflicts": [HIDE, STOCKPILE], "mode": "block"},
]

## 互动表：施加 apply 状态且目标带有 with 状态时，执行 reaction 反应。
##   reaction 取值见 _resolve_interaction()，只动表即可改规则。
##   ★ 注意：概率施加异常走 AbnormalManager.apply_from_attack（自带一次机制反应触发），
##     不经过本表；本表只覆盖 StatusManager.apply() 的强制施加路径（爆发/遗物/反应复制），
##     因此 steam_burst 在这里登记不会与概率施加端重复触发。
const INTERACTIONS : Array = [
	# 火遇冰 → 蒸汽爆裂（词条门槛/具体伤害仍由 MechanicReactionManager 的机制表判定）
	{"apply": BURN, "with": FROST, "reaction": "steam_burst"},
]

## ★ v7.62：净化白名单——只有这些状态/累积可被「净化」清除。
##   灼烧/中毒/冻寒造成的持续掉血与减速属于「烙印型」效果，净化不清除。
const PURGEABLE_STATUSES : Array = [STUN, VULNERABLE, NO_HEAL]
const PURGEABLE_BUILDUPS : Array = [
	StatusBuildupManager.TYPE_BLEED, StatusBuildupManager.TYPE_STUN,
	StatusBuildupManager.TYPE_DEATH_BLIGHT, StatusBuildupManager.TYPE_VULNERABLE,
	StatusBuildupManager.TYPE_NO_HEAL,
]

## 统一净化入口：只清白名单状态与累积，不碰 DOT/减速。
static func purge(unit) -> int:
	if not _valid(unit):
		return 0
	var n : int = 0
	for sid in PURGEABLE_STATUSES:
		if has(unit, str(sid)):
			remove(unit, str(sid), {"all": true})
			n += 1
	for bid in PURGEABLE_BUILDUPS:
		if StatusBuildupManager.get_buildup(unit, str(bid)) > 0:
			StatusBuildupManager.clear_buildup(unit, str(bid))
			n += 1
	return n


## 异常 id 与 AbnormalManager 类型名的映射
const ABNORMAL_ID_TO_TYPE : Dictionary = {
	BURN: "灼烧",
	FROST: "冻寒",
	POISON: "中毒",
}


# ============================================================
#  统一触发入口
# ============================================================

## 施加状态。
##   unit   : 目标
##   id     : STATUS_DEFS 中的状态 id
##   params : {rounds:int, source:Unit, source_status:String, quality:String, show_hint:bool}
##            source_status 仅易伤用：绑定到该状态 id，易伤随其生效/消失，多源取最长。
## 返回：是否实际施加成功
static func apply(unit, id: String, params: Dictionary = {}) -> bool:
	if not STATUS_DEFS.has(id) or not _valid(unit):
		return false
	var rounds : int = int(params.get("rounds", 0))
	var source = params.get("source", null)
	var show_hint : bool = bool(params.get("show_hint", false))
	# 状态互动：先解析互斥（block 模式会拒绝本次施加），再触发咬合反应
	if not _resolve_mutex(unit, id):
		return false
	_resolve_interaction(unit, id, source, params)

	match id:
		SHELL:
			CombatStatus.grant_shield(unit, show_hint)
		STUN:
			if rounds <= 0: return false
			CombatStatus.apply_stun(unit, rounds, show_hint)
		HIDE, STOCKPILE:
			# 隐藏/蓄力由 CombatStatus.refresh_idle_states 按“本回合未攻击”统一刷新，
			# 不接受外部直接施加，避免两套写入路径。
			return false
		BURN, FROST, POISON:
			# 持续回合制：取消层数，强制施加刷新为满额持续回合（强度按满层固定）
			var quality : String = str(params.get("quality", "common"))
			_apply_abnormal(unit, id, source, quality)
		NO_HEAL:
			if rounds <= 0: return false
			unit.no_heal_rounds = maxi(int(unit.no_heal_rounds), rounds)
			_refresh(unit)
		SLOW:
			# v7.61 动态绑定：同易伤——给了 source_status 就挂源上（自身不倒数），
			# 否则独立减速，默认走传入回合（融化 epic+ 传 2）。
			var slow_bind : String = str(params.get("source_status", ""))
			if slow_bind != "" and slow_bind != SLOW and STATUS_DEFS.has(slow_bind):
				if not unit.slow_sources.has(slow_bind):
					unit.slow_sources.append(slow_bind)
			else:
				if rounds <= 0: return false
				unit.abnormal_slow_rounds = maxi(int(unit.abnormal_slow_rounds), rounds)
			_refresh(unit)
		VULNERABLE:
			# v7.69：合并圣伤后的易伤承担「受伤 ×1.3」与「目标减伤减半」。
			# v7.60 动态绑定：给了 source_status 就挂到该源上（不设独立回合），
			# 否则是独立易伤，走自己的默认 3 回合倒计时（圣者被动传入的 rounds 优先）。
			var bind_id : String = str(params.get("source_status", ""))
			if bind_id != "" and bind_id != VULNERABLE and STATUS_DEFS.has(bind_id):
				if not unit.vulnerable_sources.has(bind_id):
					unit.vulnerable_sources.append(bind_id)
			else:
				var vr : int = rounds if rounds > 0 else VULNERABLE_DEFAULT_ROUNDS
				unit.vulnerable_rounds = maxi(int(unit.vulnerable_rounds), vr)
			_refresh(unit)
		# ★ v7.99：属性升降标记——由外部「技能/词条扫描」显式施加，无回合
		STAT_ATK_UP, STAT_ATK_DOWN, STAT_MAG_UP, STAT_MAG_DOWN, \
		STAT_PDEF_UP, STAT_PDEF_DOWN, STAT_MDEF_UP, STAT_MDEF_DOWN, \
		STAT_FAITH_UP, STAT_FAITH_DOWN, STAT_AGI_UP, STAT_AGI_DOWN, \
		STAT_HP_UP, STAT_HP_DOWN:
			var manual_v : Variant = unit.get("stat_status_manual")
			if not (manual_v is Dictionary):
				return false
			(manual_v as Dictionary)[id] = true
			_refresh(unit)
		_:
			return false
	return true


## 消除状态。
##   params : {all:bool, decrement:int, source:Unit, show_hint:bool}
##   decrement > 0 时按回合数递减而非全清（净化“每次清一层”用）。
## 返回：是否实际消除了东西
static func remove(unit, id: String, params: Dictionary = {}) -> bool:
	if not STATUS_DEFS.has(id) or not _valid(unit):
		return false
	var before : bool = has(unit, id)
	var dec : int = maxi(0, int(params.get("decrement", 0)))
	if dec > 0 and (id == NO_HEAL or id == SLOW or id == STUN or id == VULNERABLE):
		var field : String = str(STATUS_DEFS[id].get("field", ""))
		var cur : int = int(unit.get(field))
		var next_v : int = maxi(0, cur - dec)
		unit.set(field, next_v)
		_refresh(unit)
		return cur > 0
	match id:
		SHELL:
			return CombatStatus.consume_shield(unit)
		STUN:
			unit.stun_rounds = 0
			unit.can_act_this_turn = true
			unit.set_gray(false)
		HIDE:
			unit.hide_ready = false
		STOCKPILE:
			unit.stockpile_ready = false
		BURN, FROST, POISON:
			# 持续回合制：净化一律整种清除（不再有「清 1 层」概念）
			AbnormalManager.clear_type(unit, ABNORMAL_ID_TO_TYPE[id])
			return before
		NO_HEAL:
			unit.no_heal_rounds = 0
		SLOW:
			unit.abnormal_slow_rounds = 0
			unit.slow_sources.clear()
		VULNERABLE:
			unit.vulnerable_rounds = 0
			unit.vulnerable_sources.clear()
		STAT_ATK_UP, STAT_ATK_DOWN, STAT_MAG_UP, STAT_MAG_DOWN, \
		STAT_PDEF_UP, STAT_PDEF_DOWN, STAT_MDEF_UP, STAT_MDEF_DOWN, \
		STAT_FAITH_UP, STAT_FAITH_DOWN, STAT_AGI_UP, STAT_AGI_DOWN, \
		STAT_HP_UP, STAT_HP_DOWN:
			var manual_v : Variant = unit.get("stat_status_manual")
			if not (manual_v is Dictionary):
				return false
			(manual_v as Dictionary).erase(id)
		_:
			return false
	_refresh(unit)
	return before


## 统一查询：状态是否生效（AI / 显示 / 战斗判定共用此出口）
static func has(unit, id: String) -> bool:
	if not STATUS_DEFS.has(id) or not _valid(unit):
		return false
	match id:
		SHELL:      return CombatStatus.has_shield(unit)
		STUN:       return CombatStatus.is_stunned(unit)
		HIDE:       return CombatStatus.is_hidden(unit)
		STOCKPILE:  return CombatStatus.is_stockpiled(unit)
		BURN, FROST, POISON:
			return AbnormalManager.get_turns(unit, str(ABNORMAL_ID_TO_TYPE[id])) > 0
		NO_HEAL:    return int(unit.no_heal_rounds) > 0
		SLOW:
			if int(unit.abnormal_slow_rounds) > 0:
				return true
			for src in unit.slow_sources:
				if has(unit, str(src)):
					return true
			return false
		VULNERABLE:
			if int(unit.vulnerable_rounds) > 0:
				return true
			# 任一绑定源仍生效 → 易伤生效；源消失则自动失效（无需主动清理）
			for src in unit.vulnerable_sources:
				if has(unit, str(src)):
					return true
			return false
		STAT_ATK_UP, STAT_ATK_DOWN, STAT_MAG_UP, STAT_MAG_DOWN, \
		STAT_PDEF_UP, STAT_PDEF_DOWN, STAT_MDEF_UP, STAT_MDEF_DOWN, \
		STAT_FAITH_UP, STAT_FAITH_DOWN, STAT_AGI_UP, STAT_AGI_DOWN, \
		STAT_HP_UP, STAT_HP_DOWN:
			var flags_v : Variant = unit.get("stat_status_flags")
			if flags_v is Dictionary and bool((flags_v as Dictionary).get(id, false)):
				return true
			var manual_v : Variant = unit.get("stat_status_manual")
			return manual_v is Dictionary and bool((manual_v as Dictionary).get(id, false))
		_:          return false


## 取状态的量化值（异常的剩余回合 / 其他状态的剩余回合），供 UI 或规则判定使用
static func value(unit, id: String) -> int:
	if not has(unit, id):
		return 0
	match id:
		STUN:       return int(unit.stun_rounds)
		NO_HEAL:    return int(unit.no_heal_rounds)
		SLOW:
			var slow_best : int = int(unit.abnormal_slow_rounds)
			for src in unit.slow_sources:
				slow_best = maxi(slow_best, value(unit, str(src)))
			return slow_best
		VULNERABLE:
			var best : int = int(unit.vulnerable_rounds)
			for src in unit.vulnerable_sources:
				best = maxi(best, value(unit, str(src)))
			return best
		BURN, FROST, POISON:
			return AbnormalManager.get_turns(unit, str(ABNORMAL_ID_TO_TYPE[id]))
		SHELL, HIDE, STOCKPILE:
			return 1
		_:          return 0


# ============================================================
#  状态互动 / 互斥（规则表驱动）
# ============================================================

## 返回 false 表示互斥规则拒绝本次施加。
static func _resolve_mutex(unit, id: String) -> bool:
	for entry in MUTEX:
		if str(entry.get("apply", "")) != id:
			continue
		var conflicts : Array = entry.get("conflicts", [])
		var mode : String = str(entry.get("mode", "block"))
		for c in conflicts:
			if not has(unit, str(c)):
				continue
			if mode == "block":
				return false
			# replace：清掉旧状态再施加
			remove(unit, str(c), {"all": true})
	return true


static func _resolve_interaction(unit, id: String, source, _params: Dictionary) -> void:
	for entry in INTERACTIONS:
		if str(entry.get("apply", "")) != id:
			continue
		var with_id : String = str(entry.get("with", ""))
		if not has(unit, with_id):
			continue
		var reaction : String = str(entry.get("reaction", ""))
		match reaction:
			"steam_burst":
				MechanicReactionManager.trigger("burn_applied", source, unit)
			"frost_seal":
				MechanicReactionManager.trigger("frost_consumed", source, unit)
			"clear_with":
				remove(unit, with_id, {"all": true})
			_:
				pass


# ============================================================
#  内部工具
# ============================================================

static func _apply_abnormal(unit, id: String, source, quality: String) -> void:
	if source == null or not is_instance_valid(source):
		return
	var t : String = str(ABNORMAL_ID_TO_TYPE[id])
	var lvl : int = BuildManager.get_effective_school_level(source, t)
	AbnormalManager.apply_forced(unit, t, source, lvl, quality)


static func _valid(unit) -> bool:
	return unit != null and is_instance_valid(unit)


static func _refresh(unit) -> void:
	if unit.has_method("refresh_burst_ready_icon"):
		unit.refresh_burst_ready_icon()


# ============================================================
#  ★ v7.99：属性升降标记的推导（技能/词条 → 状态）
# ============================================================
## 从单位已装备技能(effect_params) + 防具词条(affix type) 推导属性升降状态，
## 写入 stat_status_flags。只写字典、不调 apply/remove，避免与 _refresh 形成递归。
## 这是「可视化标记」，不产生任何数值效果；数值仍由各自的 effect_params / affix 结算。
static func refresh_stat_statuses(unit) -> void:
	if not _valid(unit):
		return
	var flags_v : Variant = unit.get("stat_status_flags")
	if not (flags_v is Dictionary):
		return
	var flags : Dictionary = flags_v as Dictionary
	flags.clear()

	var up_atk : bool = false
	var up_mag : bool = false
	var up_pdef : bool = false
	var up_mdef : bool = false
	var up_faith : bool = false
	var up_hp : bool = false

	# --- 1) 已装备技能：读 effect_params 里的「常驻增益」字段 ---
	var slots_v : Variant = unit.get("talent_slots")
	if slots_v is Array:
		for inst in (slots_v as Array):
			if inst == null or not bool(inst.is_active):
				continue
			var td : Dictionary = TalentManager.get_effect_params(str(inst.talent_id))
			if td.is_empty():
				continue
			if float(td.get("passive_physical_reduction", 0.0)) > 0.0 \
				or float(td.get("physical_reduction", 0.0)) > 0.0:
				up_pdef = true
			if float(td.get("passive_magic_reduction", 0.0)) > 0.0 \
				or float(td.get("magic_reduction", 0.0)) > 0.0:
				up_mdef = true
			if float(td.get("attack_flat", 0.0)) > 0.0:
				up_atk = true
			if float(td.get("magic_attack_flat", 0.0)) > 0.0:
				up_mag = true
			if float(td.get("heal_boost", 0.0)) > 0.0 \
				or float(td.get("passive_heal_boost", 0.0)) > 0.0:
				up_faith = true
			if float(td.get("lifesteal_percent", 0.0)) > 0.0:
				up_hp = true

	# --- 2) 防具词条：按 affix type 判定（值与数值结算同源）---
	var armor_v : Variant = unit.get("armor_slots")
	if armor_v is Array:
		for slot in (armor_v as Array):
			if slot == null:
				continue
			if (slot as ItemInstance).has_affix("damage_reduction") \
				or (slot as ItemInstance).has_affix("start_shield"):
				up_pdef = true
			if (slot as ItemInstance).has_affix("attack_percent"):
				up_atk = true
			if (slot as ItemInstance).has_affix("kill_heal_percent"):
				up_hp = true
			if (slot as ItemInstance).has_affix("heal_boost"):
				up_faith = true

	# --- 3) 已生效的负面状态 → 下降标记 ---
	var down_agi : bool = has(unit, SLOW)
	var shred_v : Variant = unit.get("buff_defense_shred")
	var down_def : bool = has(unit, VULNERABLE) or (shred_v != null and float(shred_v) > 0.0)

	# --- 3.5) 核心特性光环（实时按站位查询，与数值口径同源）→ 属性升降标记 ---
	#   ★ v8.x：壁垒光环给相邻友军通用减伤（calculate_reduction 里实时算），
	#     以前只改数值、不写单位字段，导致法师吃了物减却头顶没有物防↑箭头。
	#     这里同样实时查询补上标记；离开范围 get_core_aura_damage_reduction 自动归零，
	#     标记随下一次 refresh 消失，与数值表现完全一致。
	#   ★ 龙威光环削减相邻敌方的攻击（get_current_attack_base 里实时算），补攻击↓标记。
	var aura_reduction : float = _CombatMgrScript.get_core_aura_damage_reduction(unit)
	if aura_reduction > 0.0:
		up_pdef = true
	var aura_atk_penalty : float = _CombatMgrScript.get_core_aura_attack_penalty(unit)
	var down_atk_aura : bool = aura_atk_penalty < 0.0

	# 法系/治疗单位的攻击增益归到「魔力」蓝箭头，物理单位归红箭头
	var us : UnitData = unit.get("unit_stats") as UnitData
	var magic_user : bool = us != null and (CombatManager._is_magic_attack(us) or us.attack_style == "heal")

	# --- 写回：上升/下降同时存在时，只显示下降（负面优先提示）---
	flags[STAT_ATK_UP] = up_atk and not down_def and not magic_user and not down_atk_aura
	flags[STAT_MAG_UP] = up_atk and not down_def and magic_user or up_mag
	flags[STAT_PDEF_UP] = up_pdef and not down_def
	flags[STAT_MDEF_UP] = up_mdef and not down_def
	flags[STAT_FAITH_UP] = up_faith
	flags[STAT_HP_UP] = up_hp
	flags[STAT_ATK_DOWN] = (down_def or down_atk_aura) and not magic_user
	# 龙威攻击削减对敌方法系走魔力↓，与攻击↑的法系分流口径一致
	flags[STAT_MAG_DOWN] = down_atk_aura and magic_user
	flags[STAT_PDEF_DOWN] = down_def
	flags[STAT_MDEF_DOWN] = down_def
	flags[STAT_FAITH_DOWN] = false
	flags[STAT_AGI_DOWN] = down_agi
	flags[STAT_AGI_UP] = false
	flags[STAT_HP_DOWN] = false
