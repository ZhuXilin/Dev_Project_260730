extends Node

# ============================================================
#  SoulFireManager — 魂火（局内唯一核心战斗资源）
#  v5.0：
#    - 获得：命中 +N，击杀 +M，一击多杀额外 +K（全部来自战斗）
#    - 消耗：技能 / 急救 / 局内购买光环
#    - 兑现：删除（不再 1:1 换魂）
#    - 状态（v6.62z 两态）：BURNING（燃烧）/ NORMAL（正常无增益）。
#      归零并入 NORMAL，仅通过 HUD「熄」标记提示，不是负面状态、也不给额外增益。
#      余烬「魂火耗尽下击必暴」是该流派机制，不是通用低魂火收益。
# ============================================================

## ★ v6.62z：两态——燃烧 / 正常。归零并入 NORMAL（无增益、无惩罚）。
enum State { NORMAL, BURNING }

const MAX_CARRIED_LEVELS : Array[int] = [8, 12, 16, 22, 30, 40, 50]
const UPGRADE_COSTS      : Array[int] = [0, 30, 80, 180, 350, 600, 1000]
const INITIAL_LEVELS     : Array[int] = [0, 1, 2, 3]
const INITIAL_COSTS      : Array[int] = [0, 50, 200, 800]

# ★ 主动技能魂火消耗兜底常量（CombatManager._get_active_skill_cost 使用）
# 技能在 talents.json 里显式配 soul_fire_cost（2 或 3）时走显式值；
# 未配置时按效果类型兜底：普通攻击类 2、治疗类 3。
const COST_SKILL_MIN : int = 2
const COST_SKILL_MAX : int = 3

# ★ v5.0：从 combat_config.json 读取，下列是默认值
var HIT_GAIN : int = 1
var KILL_GAIN : int = 3
var MULTI_KILL_BONUS : int = 2

var current : int = 0
var altar_level : int = 0
var _boss_penalty : int = 0

# ★ 我方单位阵亡时的魂火补偿
var ALLY_DEATH_GAIN : int = 5

signal soul_fire_changed(current: int, max_carried: int)
signal state_changed(new_state: State)


func _ready():
	altar_level = GameState.soul_fire_altar_level
	current = clampi(GameState.soul_fire_current, 0, get_max_carried())
	_load_config()


func _load_config():
	var cfg : Dictionary = GameConfigManager.get_value("combat_config.json", "soul_fire_gain", {})
	if cfg.is_empty():
		return
	HIT_GAIN = int(cfg.get("hit", HIT_GAIN))
	KILL_GAIN = int(cfg.get("kill", KILL_GAIN))
	MULTI_KILL_BONUS = int(cfg.get("multi_kill_bonus", MULTI_KILL_BONUS))
	ALLY_DEATH_GAIN = int(cfg.get("ally_death", ALLY_DEATH_GAIN))
	print("[SoulFire] 获得配置: hit=%d, kill=%d, multi_kill_bonus=%d, ally_death=%d" % [
		HIT_GAIN, KILL_GAIN, MULTI_KILL_BONUS, ALLY_DEATH_GAIN])


func get_max_carried() -> int:
	var base : int = MAX_CARRIED_LEVELS[clampi(altar_level, 0, MAX_CARRIED_LEVELS.size() - 1)]
	# ★ v6.72：每日祝福已删除，不再有 soul_fire_max 加成

	var flame_bonus : int = 0
	if _has_eternal_flame():
		flame_bonus = 5
	# ★ v7.28：魂火上限套装已随流派重构迁到「灼烧」（旧「余烬」标签已不存在）
	var set_bonus : int = int(SetBonusManager.get_team_tag_effect_value("灼烧", "soul_fire_max"))
	base += maxi(flame_bonus, set_bonus)

	if StoryManager.get_affinity("soul_keeper") >= 10:
		base += 1
	return maxi(0, base - _boss_penalty)


func get_initial_soul_fire() -> int:
	var base : int = INITIAL_LEVELS[clampi(GameState.soul_fire_initial_level, 0, INITIAL_LEVELS.size() - 1)]
	# ★ v6.72：每日祝福已删除，不再有 soul_fire_initial 加成
	if StoryManager.get_affinity("soul_keeper") >= 15:
		base += 1
	return base


func get_ratio() -> float:
	var m : int = get_max_carried()
	return float(current) / float(m) if m > 0 else 0.0


## ★ v7.03：燃烧态与爆发态合并为【单一状态】。
##   两态判定统一走 get_burst_threshold_ratio()（默认 0.5，可被商店道具降低）。
##   BURNING 与 is_bursting() 完全等价——燃烧 burn_trait 与爆发 burst_trait 同时生效。
##   保留 State 枚举仅为兼容现有消费点，不再有独立的燃烧阈值口径。
func get_state() -> State:
	return State.BURNING if is_bursting() else State.NORMAL


## 归零标记（不占状态枚举）：当前魂火为 0
func is_exhausted() -> bool:
	return current <= 0

## ★ v7.03：全队统一状态阈值比例（默认 0.5；商店道具 soul_fire_threshold_override 可降低）。
func get_burst_threshold_ratio() -> float:
	var base : Dictionary = SoulFireIdentity.get_common_base()
	var threshold : float = float(base.get("burning_threshold", 0.5))
	var override : float = GameState.soul_fire_threshold_override
	if override > 0.0 and override < threshold:
		threshold = override
	return threshold


## ★ v7.03：爆发态【全队统一】——魂火≥阈值比例（默认半池）即全队进入。
##   燃烧态已并入：is_bursting() 与 get_state()==BURNING 完全等价，两套 trait 同时生效。
##   不再有"单位爆发态"：unit_name/advanced_class 参数仅为兼容旧调用保留，已忽略。
func is_bursting(_unit_name: String = "", _advanced_class: String = "") -> bool:
	return get_ratio() >= get_burst_threshold_ratio()


## ★ v7.33：魂火是【我方专属】资源——敌方单位不持有魂火，任何爆发增益都不得作用于敌方。
##   全队爆发状态仍由 is_bursting() 表达，但增益消费必须走本入口：强制 team_id == 0。
##   obj 可传 Unit / UnitData / UnitStats（鸭子类型读 unit_stats.team_id 或 team_id）；
##   team_id 缺失或非 0 一律按未爆发处理。HUD / 日志等全局展示仍直接读 is_bursting()。
func is_unit_bursting(obj) -> bool:
	if obj == null:
		return false
	var team_val = null
	var us = obj.get("unit_stats")
	if us != null:
		team_val = us.get("team_id")
	else:
		team_val = obj.get("team_id")
	if team_val == null or int(team_val) != 0:
		return false
	return is_bursting()


## ★ v7.02：距离全队爆发（阈值）还差多少魂火——供头顶 ↯N 标记显示。
func get_burst_lack() -> int:
	var need : int = int(ceilf(float(maxi(1, get_max_carried())) * get_burst_threshold_ratio()))
	return maxi(0, need - current)


## ★ v7.13：距离"能释放魂火技能"还差多少魂火——供头顶 ↯N 标记显示。
##   取该单位所有主动魂火技能中最小差额（已有够用的技能返回0）；无技能返回 -1（表示无技能，走爆发差额）。
func get_skill_lack(unit) -> int:
	if unit == null or unit.talent_slots == null:
		return -1
	var min_lack : int = -1
	var slots : Array = []
	for inst in unit.talent_slots:
		if inst and inst.is_active:
			slots.append(inst)
	if unit.advanced_talent_inst and unit.advanced_talent_inst.is_active:
		slots.append(unit.advanced_talent_inst)
	for inst in slots:
		var tdata = TalentManager.get_talent_data(inst.talent_id)
		if tdata == null or not tdata.is_active_skill:
			continue
		var cost : int = CombatManager._get_active_skill_cost(tdata)
		var lack : int = maxi(0, cost - current)
		if lack == 0:
			return 0  # 有一个能放了就算够
		if min_lack < 0 or lack < min_lack:
			min_lack = lack
	return min_lack


## ★ v6.74 废弃：燃烧通用移动 +1 已移除，移动改为单位 burn_trait.move_bonus_override。
##   保留 API 返回 0 兼容旧调用；实际移动加成在 Unit.get_total_move_range() 里读 burn_trait。
func get_move_bonus() -> int:
	return 0

## ★ v6.74 废弃：燃烧通用溅射 50% 已移除（理解成本高），改为单位 burn_trait 差异化强化。
##   保留 API 返回 0 兼容旧调用。
func get_splash_percent() -> float:
	return 0.0

## ★ v6.62z：删除枯竭暴伤——低魂火/归零不提供任何额外增益。
##   保留 API 返回 0 供旧调用点兼容；余烬「耗尽必暴」走 CombatManager 的独立机制。
func get_crit_damage_bonus() -> float:
	return 0.0

# ★ v5.0：删除 DEPLETED 的受伤放大，始终 1.0
func get_damage_taken_mult() -> float:
	return 1.0


func can_spend(amount: int) -> bool:
	return current >= amount


func get_upgrade_cost() -> int:
	if altar_level >= MAX_CARRIED_LEVELS.size() - 1:
		return -1
	return UPGRADE_COSTS[altar_level + 1]


func get_initial_upgrade_cost() -> int:
	var lv : int = GameState.soul_fire_initial_level
	if lv >= INITIAL_LEVELS.size() - 1:
		return -1
	return INITIAL_COSTS[lv + 1]


func get_emergency_heal_cost() -> int:
	var cap : int = get_max_carried()
	return maxi(2, int(ceil(float(cap) * 0.15)))


func add(amount: int) -> int:
	if amount <= 0: return 0
	var before : int = current
	current = mini(current + amount, get_max_carried())
	var actual : int = current - before
	if actual > 0:
		_emit_changes()
	return actual


func spend(amount: int) -> bool:
	if amount <= 0: return true
	if current < amount: return false
	current -= amount
	_emit_changes()
	return true


# ★ v5.0：settle() 不再把魂火兑换成魂，仅清空
# 保留 API 以兼容 GameState.finish_day / abandon_and_return_to_camp
func settle() -> int:
	current = 0
	GameState.soul_fire_current = 0
	_emit_changes()
	return 0


func reset_for_new_run():
	current = get_initial_soul_fire()
	_boss_penalty = 0
	GameState.soul_fire_current = current
	_emit_changes()


func upgrade_altar() -> bool:
	var cost : int = get_upgrade_cost()
	if cost < 0 or GameState.soul < cost: return false
	GameState.soul -= cost
	altar_level += 1
	_emit_changes()
	SaveManager.auto_save()
	return true


func upgrade_initial() -> bool:
	var cost : int = get_initial_upgrade_cost()
	if cost < 0 or GameState.soul < cost: return false
	GameState.soul -= cost
	GameState.soul_fire_initial_level += 1
	SaveManager.auto_save()
	return true


# ============================================================
#  ★ v5.0：战斗中获得魂火
# ============================================================
## 攻击命中敌人（未击杀）。由 CombatManager 在每次命中结算完成后调用。
## hit_count：本次攻击命中多少个敌人（AOE 时 > 1）
## 返回实际获得的魂火
func on_hit(hit_count: int = 1) -> int:
	if hit_count <= 0:
		return 0
	return add(HIT_GAIN * hit_count)


## 攻击击杀敌人。由 CombatManager 在击杀结算完成后调用。
## kill_count：本次攻击击杀多少个敌人（AOE 时 > 1）
## 返回实际获得的魂火
func on_kill(kill_count: int = 1) -> int:
	if kill_count <= 0:
		return 0
	var base : int = KILL_GAIN * kill_count
	if kill_count > 1:
		base += (kill_count - 1) * MULTI_KILL_BONUS

	var mult : float = 1.0
	if GameState.current_map_data != null:
		mult = maxf(1.0, GameState.current_map_data.reward_multiplier)
	var gain : int = maxi(1, int(round(float(base) * mult)))
	# ★ v5.17：原 ZERO 态击杀 +1 的「触底反弹」补偿保留，改用 is_exhausted() 判定
	if is_exhausted():
		gain += 1
	return add(gain)


# ============================================================
#  回合开始钩子（保留空实现以兼容 TurnManager 调用）
# ============================================================
func tick_turn_start(_units: Array) -> void:
	pass


func _has_eternal_flame() -> bool:
	for u in GameState.party:
		if u.is_dead: continue
		for slot in u.armor_slots:
			if slot and slot.item_id == "eternal_flame":
				return true
	return false


# ============================================================
#  Boss 三形态：临时上限惩罚
# ============================================================
func add_boss_penalty(amount: int) -> void:
	_boss_penalty += amount
	current = mini(current, get_max_carried())
	_emit_changes()
	print("[SoulFire] Boss 惩罚 +%d，本场上限 → %d" % [amount, get_max_carried()])


func reset_boss_penalty() -> void:
	if _boss_penalty != 0:
		print("[SoulFire] 清除 Boss 上限惩罚（-%d）" % _boss_penalty)
	_boss_penalty = 0
	_emit_changes()


func get_boss_penalty() -> int:
	return _boss_penalty


func _emit_changes():
	soul_fire_changed.emit(current, get_max_carried())
	state_changed.emit(get_state())
