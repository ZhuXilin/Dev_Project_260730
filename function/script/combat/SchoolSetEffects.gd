class_name SchoolSetEffects
extends RefCounted

## ============================================================
##  SchoolSetEffects — 三件套行为型词条（school_sets）战斗层接线
## ============================================================
##  ★ v8.x：补齐 P0 断链——set_bonuses.json 的 6 条三件套此前只有数据与查询接口，
##    战斗层无任何调用。这里统一承接「事件触发型」的三件套：
##      · set_frost_chain  霜链：碎冰消费冻寒后 → 相邻 1 格敌人减速（每目标每 2 回合 1 次）
##      · set_burn_spread  燎原：引爆消费灼烧后 → 相邻 1 格敌人灼烧累积（每目标每 2 回合 1 次）
##      · set_poison_core  疫核：中毒目标死亡 → 周围 2 格敌人中毒累积 + 禁疗（每场 2 次）
##    另外三条在对应事件点直接接线：
##      · set_blood_pact  血契 → CombatManager 吸血结算（每次攻击吸血比例额外 +10%，无条件）
##      · set_execution   处刑 → CombatManager 暴击分支（暴伤 +15% / 无视 20% 防御）
##      · set_bastion     壁垒 → CombatManager 护盾消耗分支（减速 + 反击 50%）
##  所有效果都只属于触发者单位本身，不做任何队伍级数值增益。
## ============================================================

const _DIRS : Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## 每目标触发间隔（回合数）
const TURN_WINDOW : int = 2
## 三件套描述里的「层」换算为当前累积条点数（与词条施加量同一量纲）
const BUILDUP_PER_STACK : int = 20


## 霜链：碎冰消费冻寒后，对目标相邻 1 格敌人施加减速
static func on_frost_consumed(attacker: Unit, defender: Unit) -> void:
	if not _valid_pair(attacker, defender):
		return
	if not SetBonusManager.has_school_set(attacker, "set_frost_chain"):
		return
	if not _turn_window_ok(attacker, "frost_chain_last", defender):
		return
	var cfg : Dictionary = SetBonusManager.get_school_set("set_frost_chain")
	var rounds : int = maxi(1, int(cfg.get("value", 1)))
	var affected : int = 0
	for d in _DIRS:
		var near : Unit = UnitManager.get_unit_at_cell(defender.grid_cell + d)
		if not _is_enemy(near, attacker):
			continue
		StatusManager.apply(near, StatusManager.SLOW, {"rounds": rounds})
		affected += 1
	if affected > 0:
		_hint("霜链 · 相邻 %d 个敌人减速 %d 回合" % [affected, rounds])


## 燎原：引爆灼烧后，对目标相邻 1 格敌人施加灼烧累积
static func on_burn_consumed(attacker: Unit, defender: Unit) -> void:
	if not _valid_pair(attacker, defender):
		return
	if not SetBonusManager.has_school_set(attacker, "set_burn_spread"):
		return
	if not _turn_window_ok(attacker, "burn_spread_last", defender):
		return
	var cfg : Dictionary = SetBonusManager.get_school_set("set_burn_spread")
	var amount : int = maxi(1, int(cfg.get("value", 2))) * BUILDUP_PER_STACK
	var affected : int = 0
	for d in _DIRS:
		var near : Unit = UnitManager.get_unit_at_cell(defender.grid_cell + d)
		if not _is_enemy(near, attacker):
			continue
		StatusBuildupManager.add_buildup(near, StatusBuildupManager.TYPE_BURN, amount, attacker)
		affected += 1
	if affected > 0:
		_hint("燎原 · 相邻 %d 个敌人灼烧累积 +%d" % [affected, amount])


## 疫核：中毒目标死亡时，对周围 2 格敌人施加中毒累积并禁疗
static func on_poison_target_death(attacker: Unit, victim: Unit) -> void:
	if not is_instance_valid(attacker) or attacker.hit_points <= 0:
		return
	if not is_instance_valid(victim):
		return
	if not SetBonusManager.has_school_set(attacker, "set_poison_core"):
		return
	var used : int = int(attacker.get_meta("poison_core_used", 0))
	var max_use : int = 2
	if used >= max_use:
		return
	attacker.set_meta("poison_core_used", used + 1)
	var cfg : Dictionary = SetBonusManager.get_school_set("set_poison_core")
	var radius : int = maxi(1, int(cfg.get("radius", 2)))
	var amount : int = maxi(1, int(cfg.get("value", 3))) * BUILDUP_PER_STACK
	var no_heal_rounds : int = maxi(1, int(cfg.get("no_heal_rounds", 1)))
	var center : Vector2i = victim.grid_cell
	var affected : int = 0
	for dx in range(-radius, radius + 1):
		for dy in range(-radius, radius + 1):
			if dx == 0 and dy == 0:
				continue
			if absi(dx) + absi(dy) > radius:
				continue
			var near : Unit = UnitManager.get_unit_at_cell(center + Vector2i(dx, dy))
			if not _is_enemy(near, attacker):
				continue
			StatusBuildupManager.add_buildup(near, StatusBuildupManager.TYPE_POISON, amount, attacker)
			StatusManager.apply(near, StatusManager.NO_HEAL, {"rounds": no_heal_rounds})
			affected += 1
	if affected > 0:
		_hint("疫核 · 毒雾扩散至 %d 个敌人（禁疗 %d 回合）" % [affected, no_heal_rounds])


# ============================================================
#  内部工具
# ============================================================
static func _valid_pair(a: Unit, b: Unit) -> bool:
	return is_instance_valid(a) and is_instance_valid(b) \
		and a.hit_points > 0 and b.hit_points > 0 \
		and a.unit_stats.team_id != b.unit_stats.team_id


static func _is_enemy(u, attacker: Unit) -> bool:
	if u == null or not is_instance_valid(u):
		return false
	if not (u is Unit):
		return false
	if (u as Unit).hit_points <= 0:
		return false
	return (u as Unit).unit_stats.team_id != attacker.unit_stats.team_id


## 同一攻击者对同一目标每 TURN_WINDOW 回合最多触发一次
static func _turn_window_ok(attacker: Unit, key: String, defender: Unit) -> bool:
	var cur : int = Globals.current_battle_turn
	var id : int = defender.get_instance_id()
	var marks_v : Variant = attacker.get_meta(key) if attacker.has_meta(key) else null
	var marks : Dictionary = marks_v if marks_v is Dictionary else {}
	var last : int = int(marks.get(id, -9999))
	if cur - last < TURN_WINDOW:
		return false
	marks[id] = cur
	attacker.set_meta(key, marks)
	return true


static func _hint(text: String) -> void:
	if SignalBus.has_signal("request_hint_override"):
		SignalBus.request_hint_override.emit("【三件套】" + text, 1.0)
