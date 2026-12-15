class_name CombatLite
extends RefCounted

## ============================================================
##  CombatLite — 竞技场 / 编辑器模拟器共用的轻量 Build 结算
## ============================================================
##  ★ v8.x：竞技场（ArenaBattle）与模拟器（BattleSimEngine）都只操作 UnitData，
##    没有战场 Unit 节点 / 格子 / 异常状态系统。这里补齐与「数值直接相关」的 Build 口径：
##      · 套装 tier1/tier2 静态效果：attack_percent / defense_flat / crit_damage /
##        damage_lifesteal / turn_regen（均从 SetBonusManager.get_unit_set_effects 出口读）
##      · 三件套「血契」：每次攻击吸血比例额外 +10%（无条件）
##      · 目标增伤：对灼烧/中毒/冻寒目标 +%（词条 frost/burn/poison_target_damage + 灼烧套 burn_target_damage）
##        —— 用轻量异常近似战场：每次命中按 abnormal_*_apply 词条累积，满 100 触发、持续 3 回合；
##           每回合开始灼烧/中毒各掉目标最大 HP 3%（合计封顶 6%）。
##    未建模（1v1 无对应系统，保持简化）：易伤、眩晕、护盾、三件套的异常消费/处刑/壁垒。
## ============================================================

## 轻量异常：触发阈值 / 持续回合 / 每回合 DOT 比例 / 合计上限
const BUILDUP_THRESHOLD : int = 100
const ABNORMAL_DURATION : int = 3
const DOT_RATIO : float = 0.03
const DOT_CAP : float = 0.06
## 异常类型 → 施加词条 type
const APPLY_AFFIX : Dictionary = {
	"burn": "abnormal_burn_apply",
	"poison": "abnormal_poison_apply",
	"frost": "abnormal_frost_apply",
}
## 异常类型 → 目标增伤词条 type
const TARGET_AFFIX : Dictionary = {
	"burn": "burn_target_damage",
	"poison": "poison_target_damage",
	"frost": "frost_target_damage",
}
## 异常类型 → 显示名
const STATUS_LABEL : Dictionary = {
	"burn": "灼烧",
	"poison": "中毒",
	"frost": "冻寒",
}


## 某单位某类套装效果值（读 SetBonusManager 统一出口，含 tier 判定）
static func set_value(unit, effect: String) -> float:
	if unit == null:
		return 0.0
	return SetBonusManager.get_unit_set_effect_value(unit, effect)


## 三件套「血契」：吸血比例额外加成（无条件，每次攻击生效；★ v8.x 按信仰缩放）
static func blood_pact_bonus(unit) -> float:
	if unit == null:
		return 0.0
	if not SetBonusManager.has_school_set(unit, "set_blood_pact"):
		return 0.0
	return SetBonusManager.get_school_set_value(unit, "set_blood_pact", "lifesteal_bonus", 0.1)


## 目标增伤合计（比例量纲，0.1 = +10%）。statuses 为防守方当前异常回合字典。
static func target_bonus(attacker, statuses: Dictionary) -> float:
	if attacker == null or statuses.is_empty():
		return 0.0
	var bonus : float = 0.0
	for t in TARGET_AFFIX:
		if int(statuses.get(t, 0)) <= 0:
			continue
		bonus += BuildManager.get_scaled_affix_total(attacker, str(TARGET_AFFIX[t])) / 100.0
		# 灼烧套 tier1/tier2 的 burn_target_damage 走套装出口（词条另有焚身）
		if t == "burn":
			bonus += set_value(attacker, "burn_target_damage")
	return bonus


## 命中后累积异常：满 BUILDUP_THRESHOLD 触发对应异常（刷新 3 回合）。
## 返回本次新触发的异常类型数组（供日志/表现）。
static func apply_on_hit(attacker, buildup: Dictionary, statuses: Dictionary) -> Array:
	var triggered : Array = []
	if attacker == null:
		return triggered
	for t in APPLY_AFFIX:
		var amount : int = int(BuildManager.get_scaled_affix_total(attacker, str(APPLY_AFFIX[t])))
		if amount <= 0:
			continue
		buildup[t] = int(buildup.get(t, 0)) + amount
		if int(buildup[t]) >= BUILDUP_THRESHOLD:
			buildup[t] = 0
			statuses[t] = ABNORMAL_DURATION
			triggered.append(t)
	return triggered


## 回合开始结算：先按当前异常算 DOT（灼烧/中毒各 3%，合计封顶 6%），再把所有异常回合数 -1。
## 返回本回合 DOT 伤害（0 = 无异常）。
static func tick_turn_start(max_hp: int, statuses: Dictionary) -> int:
	if statuses.is_empty():
		return 0
	var ratio : float = 0.0
	if int(statuses.get("burn", 0)) > 0:
		ratio += DOT_RATIO
	if int(statuses.get("poison", 0)) > 0:
		ratio += DOT_RATIO
	ratio = minf(ratio, DOT_CAP)
	for t in statuses.keys():
		statuses[t] = int(statuses[t]) - 1
		if int(statuses[t]) <= 0:
			statuses.erase(t)
	if ratio <= 0.0:
		return 0
	return maxi(1, int(float(max_hp) * ratio))


## 当前生效异常的中文串（供日志）：如 "灼烧/中毒"
static func status_text(statuses: Dictionary) -> String:
	var parts : Array = []
	for t in statuses:
		if int(statuses[t]) > 0:
			parts.append("%s%d" % [str(STATUS_LABEL.get(t, t)), int(statuses[t])])
	return "/".join(parts)
