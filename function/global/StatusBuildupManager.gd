class_name StatusBuildupManager
extends RefCounted

## ============================================================
##  StatusBuildupManager — 异常累积条（v7.62）
## ============================================================
##  设计口径（参考法环 buildup，2026-12-07）：
##   · 取消「概率掷骰」——每次命中按词条/属性给目标累加 buildup 值，
##     累积满目标阈值（threshold）才触发状态，触发后清零重新累积。
##   · 六种累积：灼烧/冻寒/中毒（触发现有异常）+ 出血/睡眠/死亡枯萎（新状态）。
##   · 阈值 = 基础值 + 敌方属性派生 + 敌方抗性装备加成。
##       属性映射：出血←力量，睡眠/冻寒←智力(魔力)，灼烧/中毒/死亡枯萎←信仰。
##     ★ 只有单位「作为敌人」(team_id != 0) 时才吃属性与抗性装备加成；
##       我方单位(team_id==0)走纯基础阈值，玩家的构筑不会因自身抗性变弱。
##   · 累积条战斗内有效，不写存档（挂在 Unit.status_buildup）。
##   · ★ v8.x：按回合消退——本回合内没被「同类机制」重新累加的类型，回合开始扣掉阈值的 25%
##     （至少 5 点）。语义：持续被同类攻击打会一路涨到触发；一旦停手就逐回合退干净。
##     由 TurnManager.start_turn 与 AbnormalManager.tick_dot 同处调用 tick_decay()。
## ============================================================

const TYPE_BURN : String = "burn"
const TYPE_FROST : String = "frost"
const TYPE_POISON : String = "poison"
const TYPE_BLEED : String = "bleed"
## 睡眠已并入眩晕：累积满直接施加眩晕（不再有独立 sleep 状态）。
const TYPE_STUN : String = "stun"
const TYPE_DEATH_BLIGHT : String = "death_blight"
## ★ v7.64：被赋予状态改由防具 build 触发——新增易伤/禁疗/减速三种累积。
const TYPE_VULNERABLE : String = "vulnerable"
const TYPE_NO_HEAL : String = "no_heal"
const TYPE_SLOW : String = "slow"
const ALL_TYPES : Array = [TYPE_BURN, TYPE_FROST, TYPE_POISON, TYPE_BLEED, TYPE_STUN,
	TYPE_DEATH_BLIGHT, TYPE_VULNERABLE, TYPE_NO_HEAL, TYPE_SLOW]

## 基础阈值（无属性/装备加成时，需累积多少触发）
const BASE_THRESHOLD : Dictionary = {
	TYPE_BURN: 100, TYPE_FROST: 100, TYPE_POISON: 100,
	TYPE_BLEED: 100, TYPE_STUN: 100, TYPE_DEATH_BLIGHT: 120,
	TYPE_VULNERABLE: 100, TYPE_NO_HEAL: 100, TYPE_SLOW: 100,
}
## 敌方属性→阈值加成：每点属性提升的阈值（越高越难触发）
const ATTR_PER_POINT : Dictionary = {
	TYPE_BURN: 4,        # 信仰
	TYPE_FROST: 4,       # 智力
	TYPE_POISON: 4,      # 信仰
	TYPE_BLEED: 5,       # 力量
	TYPE_STUN: 4,        # 智力
	TYPE_DEATH_BLIGHT: 5,# 信仰
	TYPE_VULNERABLE: 4,  # 信仰
	TYPE_NO_HEAL: 4,     # 信仰
	TYPE_SLOW: 4,        # 智力
}
## 属性来源映射（敌人配置字段名）
const ATTR_SOURCE : Dictionary = {
	TYPE_BURN: "faith", TYPE_FROST: "intelligence", TYPE_POISON: "faith",
	TYPE_BLEED: "strength", TYPE_STUN: "intelligence", TYPE_DEATH_BLIGHT: "faith",
	TYPE_VULNERABLE: "faith", TYPE_NO_HEAL: "faith", TYPE_SLOW: "intelligence",
}
## 抗性装备每件提供的阈值加成（在 enemy_resist_armors 里配X件则 ×件数）
const RESIST_ARMOR_BONUS : int = 30

## ★ v8.x：按回合消退——若本回合没有被「同类机制」重新累加，则每回合扣掉阈值的这个比例。
##   0.25 = 满条状态下停手 4 回合退干净；同时保证「每回合都被同类攻击」时不会被退掉。
const DECAY_THRESHOLD_RATIO : float = 0.25
## 消退下限：至少扣这么多，避免低阈值类型永远退不完
const DECAY_MIN_AMOUNT : int = 5

## 出血触发：瞬间掉目标最大生命 15%
const BLEED_MAX_HP_RATIO : float = 0.15
## 眩晕（原「睡眠」语义并入）触发：跳过行动回合数
const STUN_ROUNDS : int = 2
## 死亡枯萎触发：即死（法环口径）；可通过配置关闭，走大伤害
const DEATH_BLIGHT_INSTANT_KILL : bool = true
const DEATH_BLIGHT_DAMAGE_RATIO : float = 0.99


## 取某单位对某类型的累积阈值。
static func get_threshold(unit: Unit, type: String) -> int:
	var base : int = int(BASE_THRESHOLD.get(type, 100))
	if not is_instance_valid(unit) or unit.unit_stats == null:
		return base
	# ★ 我方单位不吃抗性机制：只作为敌人时才加成
	if unit.unit_stats.team_id == 0:
		return base
	var threshold : int = base
	var attr_name : String = str(ATTR_SOURCE.get(type, "faith"))
	var attr_val : int = int(unit.unit_stats.get_effective_attr(attr_name))
	threshold += attr_val * int(ATTR_PER_POINT.get(type, 4))
	# 抗性装备（仅敌方配置生效）
	var resist_map : Dictionary = _enemy_resist_map(unit)
	threshold += int(resist_map.get(type, 0)) * RESIST_ARMOR_BONUS
	return maxi(1, threshold)


## 从单位配置读取敌方抗性装备映射（数据里是 {type: count}）。
static func _enemy_resist_map(unit: Unit) -> Dictionary:
	if unit == null or unit.unit_stats == null:
		return {}
	var raw : Variant = unit.unit_stats.get("enemy_resist_armors")
	if raw is Dictionary:
		return raw as Dictionary
	return {}


## 取当前累积值。
static func get_buildup(unit: Unit, type: String) -> int:
	if not is_instance_valid(unit):
		return 0
	return int(unit.status_buildup.get(type, 0))


## 累积条中文名（粗粒度进度提示用）
const TYPE_LABELS : Dictionary = {
	TYPE_BURN: "灼烧", TYPE_FROST: "冻寒", TYPE_POISON: "中毒",
	TYPE_BLEED: "出血", TYPE_STUN: "眩晕", TYPE_DEATH_BLIGHT: "死亡枯萎",
	TYPE_VULNERABLE: "易伤", TYPE_NO_HEAL: "禁疗", TYPE_SLOW: "减速",
}

## 累加累积值；满阈值则触发并清零。
##   amount   : 本次累积量（由攻击方词条/属性换算）
##   source   : 施加者 Unit
## 返回是否触发。
static func add_buildup(unit: Unit, type: String, amount: int, source: Unit) -> bool:
	if not is_instance_valid(unit) or amount <= 0 or not ALL_TYPES.has(type):
		return false
	if unit.hit_points <= 0:
		return false
	var prev : int = get_buildup(unit, type)
	var cur : int = prev + amount
	unit.status_buildup[type] = cur
	# ★ v8.x：标记本回合被同类机制刷新过，回合开始时不消退
	unit.status_buildup_fresh[type] = true
	var threshold : int = get_threshold(unit, type)
	if cur < threshold:
		# ★ v8.x：粗粒度进度反馈——玩家施加方首次把敌方累积推过一半时给一条提示
		if unit.unit_stats.team_id != 0 and is_instance_valid(source) \
				and source.unit_stats.team_id == 0 \
				and prev * 2 < threshold and cur * 2 >= threshold:
			var dn : String = unit.unit_stats.display_name
			if dn == "": dn = unit.unit_stats.unit_name
			if SignalBus.has_signal("request_hint_override"):
				SignalBus.request_hint_override.emit(
					"%s 的%s累积过半" % [dn, str(TYPE_LABELS.get(type, type))], 0.7)
		return false
	# 触发：清零累积，结算状态效果
	unit.status_buildup.erase(type)
	unit.status_buildup_fresh.erase(type)
	_trigger(unit, type, source)
	return true


## ★ v8.x：按回合消退。
##   在「单位所属队伍回合开始」调用一次（与 AbnormalManager.tick_dot 同一处），即每回合一次。
##   规则：本回合内被同类机制刷新过（status_buildup_fresh 有标记）→ 保留原值；
##        否则扣掉阈值的 DECAY_THRESHOLD_RATIO（至少 DECAY_MIN_AMOUNT），扣到 0 就清掉。
##   语义：持续被同类攻击打会一直往上涨；一旦停手就逐回合退掉，玩家不需要记数值，
##        只需要看头顶图标还在不在。
static func tick_decay(unit: Unit) -> void:
	if not is_instance_valid(unit):
		return
	if unit.status_buildup.is_empty():
		if not unit.status_buildup_fresh.is_empty():
			unit.status_buildup_fresh.clear()
		return
	for type in unit.status_buildup.keys():
		var t : String = str(type)
		if unit.status_buildup_fresh.has(t):
			continue
		var threshold : int = get_threshold(unit, t)
		var drop : int = maxi(DECAY_MIN_AMOUNT, int(float(threshold) * DECAY_THRESHOLD_RATIO))
		var left : int = int(unit.status_buildup[t]) - drop
		if left <= 0:
			unit.status_buildup.erase(t)
		else:
			unit.status_buildup[t] = left
	# 本回合的「刷新」标记全部消费掉，下一回合重新计
	unit.status_buildup_fresh.clear()


## 清除某类型累积（净化用）；type 为空则全清。
static func clear_buildup(unit: Unit, type: String = "") -> void:
	if not is_instance_valid(unit):
		return
	if type == "":
		unit.status_buildup.clear()
		unit.status_buildup_fresh.clear()
	else:
		unit.status_buildup.erase(type)
		unit.status_buildup_fresh.erase(type)


## 触发状态效果。
static func _trigger(unit: Unit, type: String, source: Unit) -> void:
	match type:
		TYPE_BURN:
			AbnormalManager.apply_forced(unit, AbnormalManager.TYPE_BURN, source,
				BuildManager.get_effective_school_level(source, "灼烧"), "epic")
		TYPE_FROST:
			AbnormalManager.apply_forced(unit, AbnormalManager.TYPE_FROST, source,
				BuildManager.get_effective_school_level(source, "冰冻"), "epic")
		TYPE_POISON:
			AbnormalManager.apply_forced(unit, AbnormalManager.TYPE_POISON, source,
				BuildManager.get_effective_school_level(source, "中毒"), "epic")
		TYPE_BLEED:
			_apply_bleed(unit, source)
		TYPE_STUN:
			# 眩晕（含原「睡眠」语义）：统一走 StatusManager.STUN
			StatusManager.apply(unit, StatusManager.STUN, {"rounds": STUN_ROUNDS, "show_hint": true})
		TYPE_DEATH_BLIGHT:
			_apply_death_blight(unit, source)
		TYPE_VULNERABLE:
			StatusManager.apply(unit, StatusManager.VULNERABLE, {"rounds": 3, "show_hint": true})
		TYPE_NO_HEAL:
			StatusManager.apply(unit, StatusManager.NO_HEAL, {"rounds": 2, "show_hint": true})
		TYPE_SLOW:
			StatusManager.apply(unit, StatusManager.SLOW, {"rounds": 3, "show_hint": true})


## 出血：瞬间掉最大生命 15%，跳红字，击杀归施加者。
static func _apply_bleed(unit: Unit, source: Unit) -> void:
	var dmg : int = maxi(1, int(float(unit.unit_stats.max_hp) * BLEED_MAX_HP_RATIO))
	SignalBus.request_damage_popup.emit(unit.global_position, dmg, false, false, false)
	var dead : bool = unit.apply_damage(dmg)
	if dead and is_instance_valid(source) and source.unit_stats.team_id != unit.unit_stats.team_id:
		CombatManager._on_kill(source, unit)


## 死亡枯萎：即死（法环口径），击杀归施加者。
static func _apply_death_blight(unit: Unit, source: Unit) -> void:
	if DEATH_BLIGHT_INSTANT_KILL:
		# ★ v8.x：改成走 apply_damage，不再直接写 hit_points = 0。
		#   直写 0 有三个副作用：血条/血字不刷新、不排队判胜、单位会以 0 血留在场上。
		#   v7.62 时这个分支从来走不到（没有施加来源），现在 Boss「枯萎之息」真的能触发了，
		#   必须走标准致死路径。伤害取「当前血量」——跳字即为致死量，玩家一眼看懂是这一下带走的。
		var lethal : int = maxi(1, unit.hit_points)
		SignalBus.request_damage_popup.emit(unit.global_position, lethal, false, false, false)
		unit.apply_damage(lethal)
		if is_instance_valid(source) and source.unit_stats != null \
				and unit.unit_stats != null \
				and source.unit_stats.team_id != unit.unit_stats.team_id:
			CombatManager._on_kill(source, unit)
	else:
		var dmg : int = maxi(1, int(float(unit.unit_stats.max_hp) * DEATH_BLIGHT_DAMAGE_RATIO))
		SignalBus.request_damage_popup.emit(unit.global_position, dmg, false, false, false)
		var dead : bool = unit.apply_damage(dmg)
		if dead and is_instance_valid(source) and source.unit_stats.team_id != unit.unit_stats.team_id:
			CombatManager._on_kill(source, unit)
