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
const SHELL : String = "shell"              # 护甲（免疫一次物理）
const STUN : String = "stun"                # 眩晕（跳过行动）
const HOLY_WOUND : String = "holy_wound"    # 圣伤（减伤失效）
const HIDE : String = "hide"                # 隐藏（敌方 AI 不可见）
const STOCKPILE : String = "stockpile"      # 蓄力（上回合未攻击）
const BURN : String = "burn"                # 灼烧
const FROST : String = "frost"              # 冻寒
const POISON : String = "poison"            # 中毒
const NO_HEAL : String = "no_heal"          # 禁疗
const SLOW : String = "slow"                # 减速

## 状态定义：id -> {field, category, display, permanent}
##   field      : 落地字段（异常类走 abnormal_stacks 的 turns 剩余回合，字段名为空）
##   category   : buff/debuff/neutral，供互动规则判定
##   permanent  : true=无回合倒计时（靠事件消除，如护盾/隐藏）
const STATUS_DEFS : Dictionary = {
	SHELL:      {"field": "shell_guard",        "category": "buff",   "permanent": true},
	STUN:       {"field": "stun_rounds",        "category": "debuff", "permanent": false},
	HOLY_WOUND: {"field": "holy_wound_rounds",  "category": "debuff", "permanent": false},
	HIDE:       {"field": "hide_ready",         "category": "buff",   "permanent": true},
	STOCKPILE:  {"field": "stockpile_ready",    "category": "buff",   "permanent": true},
	BURN:       {"field": "",                   "category": "debuff", "permanent": false},
	FROST:      {"field": "",                   "category": "debuff", "permanent": false},
	POISON:     {"field": "",                   "category": "debuff", "permanent": false},
	NO_HEAL:    {"field": "no_heal_rounds",     "category": "debuff", "permanent": false},
	SLOW:       {"field": "abnormal_slow_rounds", "category": "debuff", "permanent": false},
}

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
##   params : {rounds:int, source:Unit, stacks:int, quality:String, show_hint:bool}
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
		HOLY_WOUND:
			if rounds <= 0: return false
			CombatStatus.apply_holy_wound(unit, rounds, show_hint)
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
			if rounds <= 0: return false
			unit.abnormal_slow_rounds = maxi(int(unit.abnormal_slow_rounds), rounds)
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
	if dec > 0 and (id == NO_HEAL or id == SLOW or id == STUN or id == HOLY_WOUND):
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
		HOLY_WOUND:
			unit.holy_wound_rounds = 0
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
		HOLY_WOUND: return CombatStatus.has_holy_wound(unit)
		HIDE:       return CombatStatus.is_hidden(unit)
		STOCKPILE:  return CombatStatus.is_stockpiled(unit)
		BURN, FROST, POISON:
			return AbnormalManager.get_turns(unit, str(ABNORMAL_ID_TO_TYPE[id])) > 0
		NO_HEAL:    return int(unit.no_heal_rounds) > 0
		SLOW:       return int(unit.abnormal_slow_rounds) > 0
		_:          return false


## 取状态的量化值（异常的剩余回合 / 其他状态的剩余回合），供 UI 或规则判定使用
static func value(unit, id: String) -> int:
	if not has(unit, id):
		return 0
	match id:
		STUN:       return int(unit.stun_rounds)
		HOLY_WOUND: return int(unit.holy_wound_rounds)
		NO_HEAL:    return int(unit.no_heal_rounds)
		SLOW:       return int(unit.abnormal_slow_rounds)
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
