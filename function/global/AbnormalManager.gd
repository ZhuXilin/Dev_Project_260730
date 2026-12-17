class_name AbnormalManager
extends RefCounted

## ============================================================
##  AbnormalManager — 异常状态（v7.61：持续回合制 + 动态绑定易伤）
## ============================================================
##  设计口径（2026-12-07 玩法调整）：
##   · 取消「层数」概念。灼烧/冻寒/中毒只有「剩余回合」，施加后持续 N 回合，
##     期间效果恒定；到期直接消失，不随回合临近递减。
##   · 强度：
##       DOT：灼烧/中毒均每回合掉目标最大 HP ×3%；两类 DOT 同回合合计封顶 ×6%；冻寒不跳伤害
##       消费：引爆 攻击×36%、融化 30%、降解 30%（随流派 Lv 每级 +2%）
##       降解回血：施加者最大 HP ×6%
##       冻寒移动：-2（封顶，不跳过行动）
##   · 易伤是独立状态 StatusManager.VULNERABLE（受到伤害 ×1.3 + 目标减伤减半）：灼烧/冻寒施加时
##     附带并动态绑定，中毒不加易伤。本模块不再提供内置易伤数值。
##   · 持续回合：灼烧/冻寒/中毒 3 回合；眩晕 1 回合。
##   · 重复施加 = 刷新满额回合，不叠加、不加速。
##   · 异常只在本场战斗有效，不写存档（挂在 Unit.abnormal_stacks）。
## ============================================================

const TYPE_BURN : String = "灼烧"
const TYPE_FROST : String = "冻寒"
const TYPE_POISON : String = "中毒"
const ALL_TYPES : Array = [TYPE_BURN, TYPE_FROST, TYPE_POISON]

## ---- 持续回合 ----
const STATUS_DURATION : int = 3              # 三种异常统一 3 回合，重复施加刷新满额
const QUALITY_ORDER : Array = ["common", "rare", "epic", "legendary"]

## ---- 易伤：已独立为 StatusManager.VULNERABLE（×1.3 + 减伤减半），异常施加时附带 ----
const FROST_MOVE_PENALTY : int = 2           # 冻寒移动 -2（满层值，不跳过行动）
const THAW_SLOW_ROUNDS : int = 2             # 融雪 epic+：融化后目标减速 2 回合

## ---- 消费：固定倍率（原每层比例 × 3 层），随流派有效 Lv 每级 +2% ----
const CONSUME_RATIO : Dictionary = {
	TYPE_BURN: 0.36,    # 引爆：攻击 ×36%
	TYPE_FROST: 0.30,   # 融化：攻击 ×30% 火焰伤害
	TYPE_POISON: 0.30,  # 降解：攻击 ×30%
}
const CONSUME_LEVEL_STEP : float = 0.02
const BURN_HEAL_BAN_ROUNDS : int = 1         # 引爆 epic+：禁疗 1 回合
const POISON_CONSUME_HEAL_RATIO : float = 0.06  # 降解回血：最大 HP ×6%（原每层 2%×3）

## ---- DOT：灼烧/中毒都按目标最大生命百分比（★ v7.69：5% → 3%，并加合计上限）----
const DOT_MAX_HP_RATIO : Dictionary = {
	TYPE_BURN: 0.03,    # 灼烧每回合掉目标最大生命 3%（并附带易伤）
	TYPE_POISON: 0.03,  # 中毒每回合掉目标最大生命 3%（不加易伤）
}
## 同一目标同回合灼烧+毒爆合计不超过最大生命 6%，防止异常 Build 直接压过其它流派。
const DOT_TOTAL_CAP_RATIO : float = 0.06
const DOT_MIN : int = 1                         # DOT 保底 1 点

## ---- 原满层系数：供曾以「层数」做倍率的机制反应复用 ----
const FULL_SCALE : int = 3

## 扫描单位所有防具词条，聚合出该单位的异常能力。
## 返回 {type: {
##   apply_chance, apply_quality,
##   consume_value, consume_quality, consume_school, level, school
## }}
static func get_profile(unit: Unit) -> Dictionary:
	var out : Dictionary = {}
	if unit == null or unit.unit_stats == null:
		return out
	var slots : Array = unit.unit_stats.armor_slots
	for slot in slots:
		if slot == null:
			continue
		var inst : ItemInstance = slot as ItemInstance
		if inst == null:
			continue
		for a in inst.affixes:
			if not (a is Dictionary):
				continue
			var aid : String = str((a as Dictionary).get("id", ""))
			var d : Dictionary = AffixManager.get_affix(aid)
			if d.is_empty():
				continue
			var abv : Variant = d.get("abnormal", null)
			if not (abv is Dictionary):
				continue
			var ab : Dictionary = abv as Dictionary
			var t : String = str(ab.get("type", ""))
			if not ALL_TYPES.has(t):
				continue
			var school : String = str(ab.get("school", ""))
			var role : String = str(ab.get("role", ""))
			var lvl : int = BuildManager.get_effective_school_level(unit, school)
			var val : int = int((a as Dictionary).get("value", 0))
			# ★ v7.27：异常词条按挂靠属性缩放（词条值 × 属性 ÷ 10）。
			# ★ v8.x（第20条）：再乘该词条自己的独立倍率（普通×1.0/精良×1.25/卓越×1.5/完美×2.0），
			#   流派激活不再提供固定倍率。
			var scaled_val : int = val
			var mult : float = BuildManager.get_affix_mult(a)
			if bool(d.get("scale_by_attr", false)):
				var attr : String = str(d.get("attr", "intelligence"))
				scaled_val = maxi(1, int(float(val) * float(unit.unit_stats.get_effective_attr(attr)) / 10.0 * mult))
			else:
				scaled_val = maxi(1, int(float(val) * mult))
			var quality : String = str((a as Dictionary).get("quality", ""))
			if quality == "" or not QUALITY_ORDER.has(quality):
				quality = _quality_from_value(d, val)
			if not out.has(t):
				out[t] = {
					"apply_chance": 0, "apply_quality": "common",
					"consume_value": 0, "consume_quality": "common", "consume_school": "",
					"level": 0, "school": school,
				}
			var e : Dictionary = out[t]
			if role == "apply":
				# 施加累积量 = 词条属性缩放值 × 流派激活倍率
				var chance : int = scaled_val
				if chance > int(e["apply_chance"]):
					e["apply_chance"] = chance
					e["apply_quality"] = quality
			elif role == "consume":
				# 消费强度 = 词条属性缩放值（引爆/融雪/降解伤害加成%）
				if scaled_val > int(e["consume_value"]):
					e["consume_value"] = scaled_val
					e["consume_quality"] = quality
					e["consume_school"] = school
			e["level"] = maxi(int(e["level"]), lvl)
			out[t] = e
	return out


## 旧存档/旧词条实例没有 quality 字段时，按 quality_values 反推档位。
static func _quality_from_value(d: Dictionary, value: int) -> String:
	var qv : Variant = d.get("quality_values", null)
	if not (qv is Dictionary):
		return "common"
	var best : String = "common"
	for q in QUALITY_ORDER:
		if (qv as Dictionary).has(q) and value >= int((qv as Dictionary)[q]):
			best = str(q)
	return best


## 攻击命中后，按累积条给目标挂异常（v7.62：取消概率掷骰）。
##   apply_chance 字段现作「每次命中的累积量」，满目标阈值才触发。
static func apply_from_attack(attacker: Unit, defender: Unit) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(defender):
		return
	if attacker.unit_stats.team_id == defender.unit_stats.team_id:
		return
	var profile : Dictionary = get_profile(attacker)
	for t in ALL_TYPES:
		var e : Dictionary = profile.get(t, {})
		var amount : int = int(e.get("apply_chance", 0))
		if amount <= 0:
			continue
		var buid : String = _type_to_buildup_id(str(t))
		if not StatusBuildupManager.add_buildup(defender, buid, amount, attacker):
			continue
		# 触发成功才走施加与机制反应
		_apply_status(defender, t, attacker, int(e.get("level", 0)),
				str(e.get("apply_quality", "common")))
		if t == TYPE_BURN and defender.hit_points > 0:
			MechanicReactionManager.trigger("burn_applied", attacker, defender)
		# legendary 灼热之刃：触发时立即跳一次易伤（即时小额伤害）
		if t == TYPE_BURN and str(e.get("apply_quality", "common")) == "legendary" \
				and defender.hit_points > 0:
			var pop : int = maxi(1, int(CombatManager.get_current_attack_base(attacker) * 0.15))
			SignalBus.request_damage_popup.emit(defender.global_position, pop, false, false, false)
			if defender.apply_damage(pop):
				CombatManager._on_kill(attacker, defender)


## 受击时按防守方「寒霜」累积条给攻击方上冻寒（挨打累积）。
static func apply_frost_on_hit(defender: Unit, attacker: Unit) -> void:
	if not is_instance_valid(defender) or not is_instance_valid(attacker):
		return
	if defender.unit_stats.team_id == attacker.unit_stats.team_id:
		return
	var e : Dictionary = get_profile(defender).get(TYPE_FROST, {})
	var amount : int = int(e.get("apply_chance", 0))
	if amount <= 0:
		return
	if not StatusBuildupManager.add_buildup(attacker, StatusBuildupManager.TYPE_FROST, amount, defender):
		return
	_apply_status(attacker, TYPE_FROST, defender, int(e.get("level", 0)),
			str(e.get("apply_quality", "common")))


## 异常中文类型 → 累积条 id
static func _type_to_buildup_id(t: String) -> String:
	match t:
		TYPE_BURN:  return StatusBuildupManager.TYPE_BURN
		TYPE_FROST: return StatusBuildupManager.TYPE_FROST
		TYPE_POISON: return StatusBuildupManager.TYPE_POISON
	return ""


## 统一强制施加入口：不掷概率，刷新满额持续回合。
static func apply_forced(target: Unit, type: String, source: Unit,
		level: int = 0, quality: String = "common") -> void:
	if not is_instance_valid(target) or not ALL_TYPES.has(type):
		return
	_apply_status(target, type, source, level, quality)


## 爆发附加 / 遗物 / 反应专用：强制挂灼烧。
static func apply_burn_forced(source: Unit, target: Unit) -> void:
	apply_forced(target, TYPE_BURN, source,
		BuildManager.get_effective_school_level(source, "灼烧"), "epic")


## 反应专用：强制挂中毒（剧毒增殖）。
static func apply_poison_forced(source: Unit, target: Unit) -> void:
	apply_forced(target, TYPE_POISON, source,
		BuildManager.get_effective_school_level(source, "中毒"), "epic")


## 写入/刷新异常状态。重复施加只重置倒计时，不叠加、不增强。
static func _apply_status(unit: Unit, type: String, source: Unit,
		level: int, quality: String) -> void:
	if not is_instance_valid(unit) or not ALL_TYPES.has(type):
		return
	# ★ v8.x：中毒套（3件/质变）——施加中毒时附带弱化状态（禁疗/减速）并延长持续回合
	var turns : int = STATUS_DURATION
	if type == TYPE_POISON and is_instance_valid(source):
		var no_heal_rounds : int = int(SetBonusManager.get_unit_set_effect_value(source, "poison_debuff_rounds"))
		var slow_rounds : int = int(SetBonusManager.get_unit_set_effect_value(source, "poison_slow_rounds"))
		var extra_turns : int = int(SetBonusManager.get_unit_set_effect_value(source, "poison_duration_bonus"))
		turns += maxi(0, extra_turns)
		if no_heal_rounds > 0:
			StatusManager.apply(unit, StatusManager.NO_HEAL, {"rounds": no_heal_rounds})
		if slow_rounds > 0:
			StatusManager.apply(unit, StatusManager.SLOW, {"rounds": slow_rounds})
	unit.abnormal_stacks[type] = {
		"turns": turns,
		"source": source,
		"level": maxi(0, level),
		"quality": quality,
	}
	# ★ v7.61：灼烧/冻寒施加成功附带易伤，动态绑定到该异常；
	#   中毒不附带易伤（中毒套改为「禁疗/减速弱化 + 多回合掉血」的专属路线）。
	var bind_id : String = ""
	match type:
		TYPE_BURN:  bind_id = StatusManager.BURN
		TYPE_FROST: bind_id = StatusManager.FROST
		_:          bind_id = ""
	if bind_id != "":
		StatusManager.apply(unit, StatusManager.VULNERABLE, {"source_status": bind_id})
	unit.refresh_abnormal_icons()


## 剩余回合（>0 即生效）。
static func get_turns(unit: Unit, type: String) -> int:
	if not is_instance_valid(unit):
		return 0
	var e : Dictionary = unit.abnormal_stacks.get(type, {})
	return int(e.get("turns", 0))


## 是否带任意异常。
static func has_any(unit: Unit) -> bool:
	if not is_instance_valid(unit):
		return false
	for t in ALL_TYPES:
		if get_turns(unit, t) > 0:
			return true
	return false


## 清除异常（type 为空则全清）。
static func clear_type(unit: Unit, type: String = "") -> void:
	if not is_instance_valid(unit):
		return
	if type == "":
		unit.abnormal_stacks.clear()
	else:
		unit.abnormal_stacks.erase(type)
	unit.refresh_abnormal_icons()


## 回合开始结算：DOT（灼烧/中毒，冻寒不跳伤害）+ 持续回合倒计时。
## 效果在持续期间恒定，不随回合临近递减；到期直接清除。
## DOT 击杀归施加者：复用 CombatManager._on_kill(source, victim)。
static func tick_dot(unit: Unit) -> void:
	if not is_instance_valid(unit) or unit.hit_points <= 0:
		return
	var events : Array = []
	var raw_sum : float = 0.0
	for t in ALL_TYPES:
		var e : Dictionary = unit.abnormal_stacks.get(t, {})
		if e.is_empty():
			continue
		var dmg : float = 0.0
		# ★ v7.87：灼烧/中毒都按目标最大生命 3% 结算；毒爆加成后仍受合计上限约束。
		#   先累加各 DOT 的原始比例值，不再逐项保底——否则小 HP 单位每种 DOT 都吃 1 点保底，
		#   而 Boss 按比例扣几十点，出现"异常反而克 Boss"的反直觉结果。
		if DOT_MAX_HP_RATIO.has(t):
			var src : Unit = e.get("source", null) as Unit
			var ratio : float = float(DOT_MAX_HP_RATIO[t])
			if t == TYPE_POISON and is_instance_valid(src):
				ratio *= (1.0 + src.get_scaled_affix_value_float("poison_damage")
					+ SetBonusManager.get_unit_set_effect_value(src, "poison_dot_bonus"))
			# ★ v8.x：灼烧套（质变）——灼烧持续伤害 +30%
			if t == TYPE_BURN and is_instance_valid(src):
				ratio *= (1.0 + SetBonusManager.get_unit_set_effect_value(src, "burn_damage"))
			dmg = float(unit.unit_stats.max_hp) * ratio
			raw_sum += dmg
		events.append({"type": t, "entry": e, "damage": dmg, "source": e.get("source", null)})

	if events.is_empty():
		return

	# 合计后统一保底 1 点 + 封顶 6% maxHP，避免叠异常秒人，也让小 HP 单位按真实比例受伤。
	var cap : int = maxi(DOT_MIN, int(float(unit.unit_stats.max_hp) * DOT_TOTAL_CAP_RATIO))
	var applied : int = clampi(int(raw_sum), DOT_MIN, cap)
	if applied > 0:
		var killer : Unit = null
		for ev in events:
			if int(ev.get("damage", 0)) > 0:
				killer = ev.get("source", null) as Unit
				break
		SignalBus.request_damage_popup.emit(unit.global_position, applied, false, false, false)
		var dead : bool = unit.apply_damage(applied)
		if dead:
			if killer != null and is_instance_valid(killer) and killer.unit_stats.team_id != unit.unit_stats.team_id:
				CombatManager._on_kill(killer, unit)
			return

	# 持续回合 -1，到期直接消失（不清层、不递减效果）
	for ev in events:
		var t : String = str(ev.get("type", ""))
		var e : Dictionary = ev.get("entry", {})
		var turns : int = int(e.get("turns", 0)) - 1
		if turns <= 0:
			unit.abnormal_stacks.erase(t)
		else:
			e["turns"] = turns
			unit.abnormal_stacks[t] = e
	unit.refresh_abnormal_icons()
	# 禁疗/减速倒计时由 TurnManager 在「目标所属队伍回合结束」时统一递减（见 start_turn）。


## 消费端：攻击时对目标身上的异常做引爆/融化/降解。
## 伤害 = 施加者攻击 × 固定倍率（含流派 Lv 加成 + 消费词条加成），消费后清状态。
static func consume_on_attack(attacker: Unit, defender: Unit) -> int:
	if not is_instance_valid(attacker) or not is_instance_valid(defender):
		return 0
	if attacker.unit_stats.team_id == defender.unit_stats.team_id:
		return 0
	var profile : Dictionary = get_profile(attacker)
	var total : int = 0
	for t in ALL_TYPES:
		var pd : Dictionary = profile.get(t, {})
		var consume_value : int = int(pd.get("consume_value", 0))
		if consume_value <= 0:
			continue
		if get_turns(defender, t) <= 0:
			continue
		var q : String = str(pd.get("consume_quality", "common"))
		var lvl : int = int(pd.get("level", 0))
		var skip_consume : bool = false
		if t == TYPE_BURN or t == TYPE_FROST or t == TYPE_POISON:
			# ★ v8.x（第20条）：旧「Lv×2%」加成已并入词条自身独立倍率（consume_value 已在 get_profile 乘词条 mult）
			var base_ratio : float = float(CONSUME_RATIO.get(t, 0.30))
			var quality_bonus : float = float(consume_value) / 100.0
			var atk : float = CombatManager.get_current_attack_base(attacker)
			var dmg : int = maxi(1, int(atk * base_ratio * (1.0 + quality_bonus)))
			# 用专用反应跳字（白色带机制名），暴击红字只留给真正的暴击。
			var rx_label : String = "引爆" if t == TYPE_BURN else ("融化" if t == TYPE_FROST else "降解")
			SignalBus.request_reaction_popup.emit(defender.global_position, dmg, rx_label)
			var dead : bool = defender.apply_damage(dmg)
			if dead:
				CombatManager._on_kill(attacker, defender)
			total += dmg
			# 中毒「降解」——消费后按固定比例回血
			if t == TYPE_POISON:
				var heal : int = maxi(1, int(float(attacker.unit_stats.max_hp) * POISON_CONSUME_HEAL_RATIO))
				CombatHeal.apply(attacker, heal)
			# epic+ 特殊效果
			if q in ["epic", "legendary"]:
				if t == TYPE_BURN:
					StatusManager.apply(defender, StatusManager.NO_HEAL, {"rounds": BURN_HEAL_BAN_ROUNDS})
				elif t == TYPE_FROST:
					StatusManager.apply(defender, StatusManager.SLOW, {"rounds": THAW_SLOW_ROUNDS})
				elif t == TYPE_POISON:
					_apply_status(defender, TYPE_BURN, attacker, lvl, "legendary")
			# 碎冰封印条件由机制反应表判定
			if t == TYPE_FROST and defender.hit_points > 0:
				MechanicReactionManager.trigger("frost_consumed", attacker, defender)
				# ★ v8.x：三件套「霜链」——消费冻寒后相邻敌人减速
				SchoolSetEffects.on_frost_consumed(attacker, defender)
			# 传说特质「余烬霜燃」——引爆灼烧时借冻寒追加火伤
			if t == TYPE_BURN and defender.hit_points > 0:
				MechanicReactionManager.trigger("burn_detonate", attacker, defender)
				# ★ v8.x：三件套「燎原」——引爆灼烧后相邻敌人灼烧累积
				SchoolSetEffects.on_burn_consumed(attacker, defender)
			# legendary 融雪：融化后刷新灼烧
			if t == TYPE_FROST and q == "legendary":
				_apply_status(defender, TYPE_BURN, attacker, lvl, "legendary")
			# legendary 引爆：每场首次不消耗状态
			if t == TYPE_BURN and q == "legendary" and not attacker.abnormal_free_detonate_used:
				attacker.abnormal_free_detonate_used = true
				skip_consume = true
		if not skip_consume:
			defender.abnormal_stacks.erase(t)
			defender.refresh_abnormal_icons()
	return total


## 治疗（走禁疗检查）：禁疗期间不生效。
static func _heal_unit(unit: Unit, amount: int) -> void:
	CombatHeal.apply(unit, amount, true)
