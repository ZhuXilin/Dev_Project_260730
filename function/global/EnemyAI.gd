extends Node
class_name EnemyAI

signal ai_queue_finished

var ai_queue : Array = []
var _processing : bool = false
var _turn_manager : TurnManager = null
var first_ai_unit : Unit = null

## ★ v7.54：猎杀者【隐藏】——上回合未攻击的单位本回合对敌方不可见。
##   所有 AI 的敌情遍历统一走这里；AOE 伤害不走本过滤（仍可命中隐藏单位）。
func _visible_enemies(observer: Unit) -> Array:
	var out : Array = []
	if not is_instance_valid(observer) or observer.unit_stats == null:
		return out
	for e in UnitManager.unit_list:
		if not is_instance_valid(e) or e.unit_stats == null: continue
		if e.hit_points <= 0: continue
		if e.unit_stats.team_id == observer.unit_stats.team_id: continue
		if StatusManager.has(e, StatusManager.HIDE): continue
		out.append(e)
	return out

## ★ v6.68b：敌方队列看门狗与序列校验，防止 await 卡住 / 旧协程跨回合改状态。
const AI_WATCHDOG_MS : int = 15000
var _run_serial : int = 0
var _started_ms : int = 0

# ---- AI 随机选择参数 ----
const AI_SCORE_TOLERANCE : int = 10
const AI_WEIGHT_OFFSET : int = 20

## ★ 本回合我方 AI 已经瞄准的目标（仅在玩家 AI 期间启用）
var _focus_targets : Dictionary = {}


func initialize(turn_manager: TurnManager):
	_turn_manager = turn_manager
	if _turn_manager:
		_turn_manager.move_completed.connect(_on_move_completed)


func _process(_delta: float) -> void:
	if not _processing:
		return
	if _turn_manager == null or _turn_manager.is_game_over:
		clear_state()
		ai_queue_finished.emit()
		return
	if Time.get_ticks_msec() - _started_ms > AI_WATCHDOG_MS:
		push_warning("[AI] 队列执行超时，强制收尾以避免回合锁死")
		clear_state()
		ai_queue_finished.emit()


# ============================================================
#  集火机制
# ============================================================
func begin_ally_turn_focus() -> void:
	_focus_targets.clear()


func record_focus_target(target: Unit) -> void:
	if not is_instance_valid(target): return
	if target.hit_points <= 0: return
	var key : String = _make_target_key(target)
	_focus_targets[key] = int(_focus_targets.get(key, 0)) + 1


func _make_target_key(u: Unit) -> String:
	return "%s|%d|%d" % [u.unit_stats.unit_name, u.grid_cell.x, u.grid_cell.y]


# ============================================================
#  地形与危险度评分
# ============================================================
func _terrain_score(cell: Vector2i) -> int:
	var t : int = TerrainManager.get_terrain(cell)
	var td : Dictionary = TerrainManager.TERRAIN_DATA.get(t, {})
	var phys : float = float(td.get("physical_reduction", 0.0))
	var mag : float = float(td.get("magic_reduction", 0.0))
	return int((phys + mag) * 300.0)

func _get_cell_danger_score(cell: Vector2i, unit: Unit) -> int:
	var danger := 0
	# ★ v6.68：危险地形（敌方灰烬地块）按潜在伤害计入落点风险
	if PositionManager.is_danger_cell(cell):
		danger += PositionManager.danger_damage(cell) * 4
	for enemy in _visible_enemies(unit):
		if not is_instance_valid(enemy) or enemy.unit_stats.team_id == unit.unit_stats.team_id:
			continue
		if enemy.hit_points <= 0: continue
		
		var max_range : int = enemy.get_effective_attack_range()
		var min_range : int = enemy.get_effective_min_attack_range()
		var dist = abs(cell.x - enemy.grid_cell.x) + abs(cell.y - enemy.grid_cell.y)
		if dist >= min_range and dist <= max_range:
			danger += int(CombatManager.get_current_attack_base(enemy) * 8.0)
	return danger

# ============================================================
#  修女专用辅助
# ============================================================
func _evaluate_self_danger(unit: Unit) -> int:
	var danger := 0
	for enemy in _visible_enemies(unit):
		if not is_instance_valid(enemy): continue
		if enemy.unit_stats.team_id == unit.unit_stats.team_id: continue
		if enemy.hit_points <= 0: continue
		
		var max_range : int = enemy.get_effective_attack_range()
		var min_range : int = enemy.get_effective_min_attack_range()
		var dist : int = abs(unit.grid_cell.x - enemy.grid_cell.x) \
						+ abs(unit.grid_cell.y - enemy.grid_cell.y)
		if dist >= min_range and dist <= max_range:
			danger += 1
	return danger

func _get_heal_priority(u: Unit) -> float:
	var priority := 1.0
	var s = u.unit_stats
	if s:
		# ★ v7.80：品质倍率已并入 modifier，直接用实时派生攻击。
		priority += s.compute_attack() * 0.08
	if u.get_weapon_type() == "staff":
		priority += 1.5
	if u.unit_stats.max_hp >= 40:
		priority += 0.8
	for inst in u.talent_slots:
		if inst and inst.is_active:
			var td = TalentManager.get_talent_data(inst.talent_id)
			if td and td.is_active_skill:
				priority += 0.5
				break
	return priority


# ============================================================
#  绝望机制：判断当前是否已无胜算，应放弃逃跑直接冲锋
# ============================================================
func _is_desperate(unit: Unit) -> bool:
	if not is_instance_valid(unit) or unit.hit_points <= 0:
		return false

	var ally_count := 0
	var enemy_count := 0
	for u in UnitManager.unit_list:
		if not is_instance_valid(u) or u.hit_points <= 0: continue
		if u.unit_stats.team_id == unit.unit_stats.team_id:
			ally_count += 1
		elif not bool(u.get("hide_ready")):
			enemy_count += 1

	if ally_count > 1:
		return ally_count == 2 and enemy_count >= 5

	if enemy_count >= 3:
		return true
	if enemy_count == 2:
		var hp_ratio := float(unit.hit_points) / float(max(1, unit.unit_stats.max_hp))
		return hp_ratio < 0.4

	return false

func _decide_desperate_action(unit: Unit) -> Dictionary:
	var max_range : int = unit.get_effective_attack_range()
	var min_range : int = unit.get_effective_min_attack_range()

	var best_target : Unit = null
	var best_dist : int = 9999
	for enemy in _visible_enemies(unit):
		if not is_instance_valid(enemy) or enemy.hit_points <= 0: continue
		if enemy.unit_stats.team_id == unit.unit_stats.team_id: continue
		var dist : int = abs(unit.grid_cell.x - enemy.grid_cell.x) \
						+ abs(unit.grid_cell.y - enemy.grid_cell.y)
		if dist >= min_range and dist <= max_range and dist < best_dist:
			best_dist = dist
			best_target = enemy

	if best_target:
		return {"type": "attack", "unit": unit, "target": best_target,
				"weapon_id": unit.get_equipped_weapon_id()}

	var nearest_enemy : Unit = null
	var nearest_dist : int = 9999
	for enemy in _visible_enemies(unit):
		if not is_instance_valid(enemy) or enemy.hit_points <= 0: continue
		if enemy.unit_stats.team_id == unit.unit_stats.team_id: continue
		var dist : int = abs(unit.grid_cell.x - enemy.grid_cell.x) \
						+ abs(unit.grid_cell.y - enemy.grid_cell.y)
		if dist < nearest_dist:
			nearest_dist = dist
			nearest_enemy = enemy

	if nearest_enemy and unit.remaining_move > 0:
		var path := _greedy_move_towards(unit, nearest_enemy.grid_cell)
		if path.size() > 0:
			return {"type": "move", "unit": unit, "path": path}
		return _try_force_advance(unit)

	return {"type": "wait", "unit": unit}

# ============================================================
#  公共入口
# ============================================================
func decide_action_for(unit: Unit) -> Dictionary:
	if unit == null or not is_instance_valid(unit) or unit.hit_points <= 0:
		return {"type": "wait", "unit": unit}
	var act = _decide_action(unit)
	if act == null or act.is_empty():
		return {"type": "wait", "unit": unit}
	if str(act.get("type", "")) == "attack":
		var target = act.get("target", null)
		if target == unit and unit.get_weapon_type() != "staff":
			return {"type": "wait", "unit": unit}
	return act


# ============================================================
#  敌方 AI 主循环
# ============================================================
func run_enemy_ai():
	if _turn_manager == null:
		return
	if _turn_manager.is_game_over or _turn_manager.is_moving:
		return
	if _processing:
		return
	_processing = true
	_run_serial += 1
	_started_ms = Time.get_ticks_msec()
	var serial: int = _run_serial

	_focus_targets.clear()

	var enemies = []
	for unit in UnitManager.unit_list:
		if unit.unit_stats.team_id == 1 and unit.hit_points > 0 and unit.visible:
			enemies.append(unit)

	first_ai_unit = enemies[0] if enemies.size() > 0 else null

	ai_queue.clear()

	var cached_actions : Array = []
	var can_act : bool = false
	for enemy in enemies:
		var action = _decide_action(enemy)
		if action:
			action["phase_version"] = int(enemy.get_meta("boss_phase_version", 0))
		cached_actions.append(action)
		if action and action["type"] != "wait":
			can_act = true

	if not can_act:
		_processing = false
		ai_queue_finished.emit()
		return

	for action in cached_actions:
		if action: ai_queue.append(action)

	_process_ai_queue(serial)


# ============================================================
#  决策统一入口
# ============================================================
func _decide_action(unit: Unit):
	# ★ v7.53：眩晕单位整回合跳过——此前 AI 决策没读 can_act_this_turn/stun_rounds，
	#   导致 reset_turn 虽然灰显了单位，AI 队列仍让它攻击/移动。
	if not is_instance_valid(unit) or unit.hit_points <= 0:
		return null
	if StatusManager.has(unit, StatusManager.STUN) or not unit.can_act_this_turn:
		return {"type": "wait", "unit": unit}

	# ★ 新增：血量不满时，优先去捡血瓶
	var hp_ratio = float(unit.hit_points) / float(unit.unit_stats.max_hp)
	if hp_ratio < 0.9:
		var orb_cell = _find_reachable_orb(unit)
		if orb_cell != Vector2i(-1, -1):
			var path = UnitManager.calculate_path(unit.grid_cell, orb_cell, unit)
			if path.size() > 0:
				return {"type": "move", "unit": unit, "path": path}

	# 0. 嘲讽
	if unit.taunt_by != null and is_instance_valid(unit.taunt_by) \
			and unit.taunt_rounds_left > 0 and unit.taunt_by.hit_points > 0:
		var taunt_action = _evaluate_taunt_attack(unit, unit.taunt_by)
		if taunt_action:
			return taunt_action

	# ★ 绝望机制
	if _is_desperate(unit):
		return _decide_desperate_action(unit)

	# 1. 治疗者
	if unit.get_weapon_type() == "staff":
		if hp_ratio < 0.3:
			var survive_move = _evaluate_survival_move(unit)
			if survive_move:
				return survive_move

		var heal_action = _decide_healer_action(unit)
		if heal_action:
			return heal_action

		if hp_ratio < 0.45:
			var self_danger = _evaluate_self_danger(unit)
			if self_danger >= 2:
				var healer_survive = _evaluate_survival_move(unit)
				if healer_survive:
					return healer_survive

		var healer_attack = _evaluate_attack(unit, true)
		if healer_attack:
			return healer_attack

		var healer_move = _evaluate_move(unit)
		if healer_move:
			return healer_move

		return _try_force_advance(unit)

	var attack_action = _evaluate_attack(unit)

	# 2. 低血量特殊战术
	if hp_ratio < 0.4:
		var should_flee = true

		if attack_action:
			var target = attack_action["target"]
			var damage = CombatManager.calculate_damage(unit, target)
			var target_hp_ratio = float(target.hit_points) / float(max(1, target.unit_stats.max_hp))

			if damage >= target.hit_points or target_hp_ratio < 0.3:
				return attack_action

			var enemies_around = 0
			for p in _visible_enemies(unit):
				if p.unit_stats.team_id != unit.unit_stats.team_id and p.hit_points > 0:
					var d = abs(unit.grid_cell.x - p.grid_cell.x) + abs(unit.grid_cell.y - p.grid_cell.y)
					if d <= 2:
						enemies_around += 1

			if enemies_around <= 1 and damage > target.unit_stats.max_hp * 0.2:
				should_flee = false

		if should_flee:
			var survival_move = _evaluate_survival_move(unit)
			if survival_move:
				return survival_move

	# 3. 正常攻击
	if attack_action:
		return attack_action

	# 4. 普通移动
	var move_action = _evaluate_move(unit)
	if move_action:
		return move_action

	# 5. 保底强制推进
	return _try_force_advance(unit)


# ============================================================
#  保底强制推进（增加随机破局机制，防止隔河互视死锁）
# ============================================================
func _try_force_advance(unit: Unit) -> Dictionary:
	if unit.remaining_move <= 0:
		return {"type": "wait", "unit": unit}

	var best_path := _retry_find_path(unit)
	if best_path.size() > 0:
		return {"type": "move", "unit": unit, "path": best_path}

	# ★ 破局机制：如果找不到缩短距离的路径（如地图中间有深水隔断），
	# 随机往任何一个可达格子移动，打破僵局，避免满地图挂机。
	var reachable = UnitManager.get_reachable_cells(unit.grid_cell, unit.remaining_move, unit)
	if not reachable.is_empty():
		var keys = reachable.keys()
		var random_cell = keys[randi() % keys.size()]
		if random_cell != unit.grid_cell:
			var path = UnitManager.calculate_path(unit.grid_cell, random_cell, unit)
			if path.size() > 0:
				return {"type": "move", "unit": unit, "path": path}

	return {"type": "wait", "unit": unit}


# ============================================================
#  辅助：远程 / 距离
# ============================================================
func _is_ranged_unit(unit: Unit) -> bool:
	var wt = unit.get_weapon_type()
	return wt in ["bow", "crossbow", "spellbook", "staff"]

func _nearest_enemy_dist(unit: Unit, cell: Vector2i) -> int:
	var best : int = 999
	for p in _visible_enemies(unit):
		if p == unit: continue
		if p.hit_points <= 0: continue
		if p.unit_stats.team_id != unit.unit_stats.team_id:
			var d = abs(cell.x - p.grid_cell.x) + abs(cell.y - p.grid_cell.y)
			if d < best:
				best = d
	return best

func _nearest_ally_dist(unit: Unit, cell: Vector2i) -> int:
	var best : int = 999
	for a in UnitManager.unit_list:
		if a == unit: continue
		if a.unit_stats.team_id != unit.unit_stats.team_id: continue
		if a.hit_points <= 0: continue
		var d = abs(cell.x - a.grid_cell.x) + abs(cell.y - a.grid_cell.y)
		if d < best:
			best = d
	return best


# ============================================================
#  治疗者决策
# ============================================================
func _decide_healer_action(unit: Unit):
	var heal_range : int = unit.get_effective_attack_range()
	var min_heal_range : int = unit.get_effective_min_attack_range()

	var self_hp_ratio : float = float(unit.hit_points) / float(max(1, unit.unit_stats.max_hp))
	var self_loss : int = unit.unit_stats.max_hp - unit.hit_points
	var self_danger : int = _evaluate_self_danger(unit)

	# ★ v7.33：魂火是我方专属资源，敌方 AI 不吃燃烧/爆发增益。
	var is_burning : bool = SoulFireManager.is_unit_bursting(unit)
	# ★ v6.62z：删除枯竭态——归零只是无燃烧增益，不给 AI 额外的"低魂火更保守"行为。
	var danger_tolerance : int = 0

	var best_ally : Unit = null
	var best_ally_score : float = 0.0
	var best_ally_loss : int = 0
	var best_ally_ratio : float = 1.0
	for ally in UnitManager.unit_list:
		if not is_instance_valid(ally): continue
		if ally.unit_stats.team_id != unit.unit_stats.team_id: continue
		if ally.hit_points <= 0: continue
		if ally == unit: continue
		var dist : int = abs(unit.grid_cell.x - ally.grid_cell.x) \
						+ abs(unit.grid_cell.y - ally.grid_cell.y)
		if dist < min_heal_range or dist > heal_range: continue
		var loss : int = ally.unit_stats.max_hp - ally.hit_points
		if loss <= 0: continue
		var score : float = _get_heal_priority(ally) * float(loss)
		if score > best_ally_score:
			best_ally_score = score
			best_ally = ally
			best_ally_loss = loss
			best_ally_ratio = float(ally.hit_points) / float(max(1, ally.unit_stats.max_hp))

	if self_hp_ratio < 0.25:
		return {"type": "attack", "unit": unit, "target": unit}

	if self_hp_ratio < 0.5 and self_danger > danger_tolerance:
		if best_ally and best_ally_ratio < 0.25 \
				and self_danger <= danger_tolerance + 1 \
				and self_hp_ratio > best_ally_ratio \
				and best_ally.get_weapon_type() != "staff":
			return {"type": "attack", "unit": unit, "target": best_ally}
		return {"type": "attack", "unit": unit, "target": unit}

	if best_ally:
		if best_ally_ratio < 0.3:
			return {"type": "attack", "unit": unit, "target": best_ally}
		if best_ally_loss > self_loss and self_hp_ratio > 0.7:
			return {"type": "attack", "unit": unit, "target": best_ally}
		if is_burning and best_ally_loss > best_ally.unit_stats.max_hp * 0.4:
			return {"type": "attack", "unit": unit, "target": best_ally}

	if self_hp_ratio < 1.0:
		if self_danger > 0:
			return {"type": "attack", "unit": unit, "target": unit}
		if best_ally and best_ally_loss > self_loss:
			return {"type": "attack", "unit": unit, "target": best_ally}
		return {"type": "attack", "unit": unit, "target": unit}

	var wounded_ally : Unit = null
	var max_hp_loss : int = 0
	for ally in UnitManager.unit_list:
		if not is_instance_valid(ally): continue
		if ally.unit_stats.team_id != unit.unit_stats.team_id: continue
		if ally.hit_points <= 0: continue
		if ally == unit: continue
		var loss : int = ally.unit_stats.max_hp - ally.hit_points
		if loss > max_hp_loss:
			max_hp_loss = loss
			wounded_ally = ally

	if wounded_ally and max_hp_loss > wounded_ally.unit_stats.max_hp * 0.3:
		var path_to_heal := _find_best_move_to_target(
			unit, wounded_ally.grid_cell, min_heal_range, heal_range)
		if path_to_heal.size() > 0:
			return {"type": "move", "unit": unit, "path": path_to_heal}
		var greedy := _greedy_move_towards(unit, wounded_ally.grid_cell)
		if greedy.size() > 0:
			return {"type": "move", "unit": unit, "path": greedy}

	return null


# ============================================================
#  攻击评估
# ============================================================
func _evaluate_attack(unit: Unit, allow_healer: bool = false):
	var is_healer = (unit.get_weapon_type() == "staff")
	if is_healer and not allow_healer:
		return null

	if unit.unit_stats.weapon_name == "":
		return null

	var max_range : int = unit.get_effective_attack_range()
	var min_range : int = unit.get_effective_min_attack_range()

	var candidates : Array = []

	for enemy in _visible_enemies(unit):
		if enemy.unit_stats.team_id == unit.unit_stats.team_id or enemy.hit_points <= 0:
			continue

		var dist = abs(unit.grid_cell.x - enemy.grid_cell.x) + abs(unit.grid_cell.y - enemy.grid_cell.y)
		if dist < min_range or dist > max_range:
			continue

		var damage = CombatManager.calculate_damage(unit, enemy)
		if damage <= 0:
			continue

		var is_kill = damage >= enemy.hit_points
		var score = damage * 2

		# ★ v7.58：异常链路——本单位有消费词条且目标带该异常时优先攻击，
		#   否则托管下三条「施加→消费」短链路都不会被触发。
		var abn_profile : Dictionary = AbnormalManager.get_profile(unit)
		for abn_type : String in AbnormalManager.ALL_TYPES:
			var can_consume : bool = int(abn_profile.get(abn_type, {}).get("consume_value", 0)) > 0
			if can_consume and AbnormalManager.get_turns(enemy, abn_type) > 0:
				score += 120
				break

		# ★ v6.67：击退落点评分——有击退能力时，预判把目标推入墙/危险地块的收益。
		score += _knockback_position_bonus(unit, enemy)
		# ★ v6.68：夹击评分——目标四周已有足够我方单位时优先打，贴身可凑成夹击时次优。
		score += _flanking_position_bonus(unit, enemy)
		if is_kill:
			score += 1000
		else:
			var target_hp_ratio = float(enemy.hit_points) / float(max(1, enemy.unit_stats.max_hp))
			score += int((1.0 - target_hp_ratio) * 150)
			
			var hp_after = enemy.hit_points - damage
			if hp_after > 0 and hp_after < enemy.unit_stats.max_hp * 0.3:
				score += 100

		var is_threatening_backline = false
		for ally in UnitManager.unit_list:
			if ally.unit_stats.team_id != unit.unit_stats.team_id: continue
			if ally.hit_points <= 0: continue
			if ally.get_weapon_type() in ["bow", "crossbow", "spellbook", "staff"]:
				var d = abs(ally.grid_cell.x - enemy.grid_cell.x) + abs(ally.grid_cell.y - enemy.grid_cell.y)
				if d <= 2:
					is_threatening_backline = true
					break
		if is_threatening_backline:
			score += 150

		var enemy_wt = enemy.get_weapon_type()

		if is_kill:
			if enemy_wt == "staff" or enemy_wt == "spellbook":
				score += 200
		else:
			if enemy_wt == "staff":
				score += 60
			elif enemy_wt == "spellbook":
				score += 30

		var tkey : String = _make_target_key(enemy)
		if _focus_targets.has(tkey):
			score += 40 * int(_focus_targets[tkey])

		var can_counter = false
		if enemy_wt != "" and enemy_wt != "staff":
			var enemy_min = enemy.get_effective_min_attack_range()
			var enemy_max = enemy.get_effective_attack_range()
			var dist_to_attacker = abs(enemy.grid_cell.x - unit.grid_cell.x) + abs(enemy.grid_cell.y - unit.grid_cell.y)
			if dist_to_attacker >= enemy_min and dist_to_attacker <= enemy_max:
				can_counter = true

		if not can_counter:
			score += 30

		if can_counter and unit.hit_points < unit.unit_stats.max_hp * 0.4:
			var counter_dmg = CombatManager.calculate_damage(enemy, unit)
			if enemy.relic_first_attack_crit_remaining > 0:
				counter_dmg = int(counter_dmg * 1.5)
			if counter_dmg >= unit.hit_points and damage < enemy.hit_points:
				score -= 100

		candidates.append({"target": enemy, "score": score, "is_kill": is_kill})

	if candidates.is_empty():
		return null

	var kill_candidates : Array = []
	for c in candidates:
		if c["is_kill"]:
			kill_candidates.append(c)
			
	if not kill_candidates.is_empty():
		var picked = _pick_target_by_weight(kill_candidates)
		return {"type": "attack", "unit": unit, "target": picked["target"], "weapon_id": unit.get_equipped_weapon_id()}

	var picked_normal : Dictionary = _pick_target_by_weight(candidates)
	var best_target : Unit = picked_normal["target"]
	return {"type": "attack", "unit": unit, "target": best_target, "weapon_id": unit.get_equipped_weapon_id()}


## ★ 击退落点评分——撞墙 / 撞敌方单位 / 撞友军 / 危险地形四类收益的静态预判。
##   与 GridPushManager.push 的三分支一致，只沿主轴静态预判，不依赖动画。
##   撞墙/撞友军：被推者吃 50% 主伤害+眩晕；撞敌方单位：对方吃 50% 主伤害。
func _knockback_position_bonus(unit: Unit, target: Unit) -> int:
	# ★ v7.31：击退只在「爆发态普攻」触发（爆发增益只作用于普攻），AI 预判同步该口径。
	if not SoulFireManager.is_unit_bursting(unit):
		return 0
	var trait_d: Dictionary = SoulFireIdentity.get_burst_trait(unit.unit_stats.unit_name, unit.unit_stats.advanced_class)
	var kb: int = int(trait_d.get("knockback", 0))
	if kb <= 0:
		return 0
	var diff: Vector2i = target.grid_cell - unit.grid_cell
	# ★ 斜向攻击沿斜向格子推，与 CombatManager.apply_knockback 一致
	var dir: Vector2i = Vector2i(signi(diff.x), signi(diff.y))
	if dir == Vector2i.ZERO:
		return 0
	var cfg: Dictionary = GridPushManager.get_config()
	var my_team: int = unit.unit_stats.team_id if unit.unit_stats != null else -99
	var cur: Vector2i = target.grid_cell
	for _i in range(kb):
		var nxt: Vector2i = cur + dir
		var gs: Vector2i = TerrainManager.grid_size
		var out: bool = nxt.x < 0 or nxt.y < 0 or nxt.x >= gs.x or nxt.y >= gs.y
		var terrain_block: bool = false
		if not out:
			var td: Dictionary = TerrainManager.TERRAIN_DATA.get(TerrainManager.get_terrain(nxt), {})
			terrain_block = not bool(td.get("passable", true))
		if out or terrain_block:
			return 90 + 30 * int(cfg.get("wall_stun_rounds", 1))
		var occupant: Unit = UnitManager.get_unit_at_cell(nxt)
		if occupant != null and is_instance_valid(occupant):
			var occ_team: int = occupant.unit_stats.team_id if occupant.unit_stats != null else -99
			if my_team >= 0 and occ_team == my_team:
				# 撞友军 → 等同撞墙（被推者自伤+眩晕）
				return 90 + 30 * int(cfg.get("wall_stun_rounds", 1))
			# 撞敌方单位 → 对方吃 50% 主伤害，收益略低于撞墙
			return 60 + 20 * clampi(int(cfg.get("max_chain_depth", 3)), 1, 8)
		if PositionManager.is_danger_cell(nxt):
			return 70
		cur = nxt
	return 0


## ★ v6.68：夹击攻击评分——已经夹住优先打；贴身能凑成夹击次之。
func _flanking_position_bonus(unit: Unit, target: Unit) -> int:
	if not PositionManager.flanking_enabled():
		return 0
	var need: int = maxi(1, int(PositionManager.flanking_config().get("min_allies", 2)))
	var count: int = PositionManager.allies_adjacent_to(target, unit)
	if count >= need:
		return 60
	var dist: int = absi(unit.grid_cell.x - target.grid_cell.x) \
			+ absi(unit.grid_cell.y - target.grid_cell.y)
	return 20 if dist == 1 else 0


## ★ v6.68：夹击站位评分——移动到敌人相邻格，且已有友军贴住同一目标。
func _flanking_setup_score(unit: Unit, cell: Vector2i) -> int:
	if not PositionManager.flanking_enabled():
		return 0
	if unit.unit_stats == null:
		return 0
	var need: int = maxi(1, int(PositionManager.flanking_config().get("min_allies", 2)))
	var weight: int = maxi(1, int(200.0 * float(PositionManager.flanking_config().get("damage_bonus", 0.15))))
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for enemy in _visible_enemies(unit):
		if not is_instance_valid(enemy) or enemy.hit_points <= 0 or enemy.unit_stats == null:
			continue
		if enemy.unit_stats.team_id == unit.unit_stats.team_id:
			continue
		var dist: int = absi(cell.x - enemy.grid_cell.x) + absi(cell.y - enemy.grid_cell.y)
		if dist != 1:
			continue
		var allies: int = 0
		for d in dirs:
			var u: Unit = UnitManager.get_unit_at_cell(enemy.grid_cell + d)
			if u == null or not is_instance_valid(u) or u.hit_points <= 0 or u.unit_stats == null:
				continue
			if u == unit:
				continue
			if u.unit_stats.team_id == unit.unit_stats.team_id:
				allies += 1
		if allies + 1 >= need:
			return weight
	return 0

# ============================================================
#  移动评估（修复远程无限后退问题）
# ============================================================
func _evaluate_move(unit: Unit):
	var move_mv : int = unit.remaining_move
	if move_mv <= 0:
		return null
	var reachable = UnitManager.get_reachable_cells(unit.grid_cell, move_mv, unit)
	if reachable.is_empty():
		return null

	var best_cell = unit.grid_cell
	var best_score = -999

	var hp_ratio = float(unit.hit_points) / float(unit.unit_stats.max_hp)

	# ★ v4.8 修复：删除 "HP<70% 无条件跑去回血点" 的分支。
	#   回血点只在 _evaluate_survival_move（HP<40% 或特定濒死条件）中生效，
	#   避免 AI 为了占回血点 / buff 地形放弃战斗。

	if hp_ratio < 0.4:
		var healers = []
		for ally in UnitManager.unit_list:
			if ally.unit_stats.team_id == unit.unit_stats.team_id and ally != unit and ally.hit_points > 0:
				if ally.get_weapon_type() == "staff":
					healers.append(ally)
		if healers.size() > 0:
			var nearest_healer = healers[0]
			var min_dist = 999
			for h in healers:
				var d = abs(h.grid_cell.x - unit.grid_cell.x) + abs(h.grid_cell.y - unit.grid_cell.y)
				if d < min_dist:
					min_dist = d
					nearest_healer = h
			var dirs = [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]
			var target_cell = unit.grid_cell
			for d in dirs:
				var neighbor = nearest_healer.grid_cell + d
				if neighbor.x < 0 or neighbor.x >= TerrainManager.grid_size.x or neighbor.y < 0 or neighbor.y >= TerrainManager.grid_size.y:
					continue
				if not UnitManager.is_cell_occupied(neighbor) and reachable.has(neighbor):
					target_cell = neighbor
					break
			if target_cell != unit.grid_cell:
				var path = UnitManager.calculate_path(unit.grid_cell, target_cell, unit)
				if path.size() > 0:
					return {"type": "move", "unit": unit, "path": path}
			else:
				best_cell = unit.grid_cell
				var best_dist = 999
				for cell in reachable.keys():
					var d = abs(cell.x - nearest_healer.grid_cell.x) + abs(cell.y - nearest_healer.grid_cell.y)
					if d < best_dist and not UnitManager.is_cell_occupied(cell):
						best_dist = d
						best_cell = cell
				if best_cell != unit.grid_cell:
					var path = UnitManager.calculate_path(unit.grid_cell, best_cell, unit)
					if path.size() > 0:
						return {"type": "move", "unit": unit, "path": path}

		best_cell = unit.grid_cell
		best_score = -999
		for cell in reachable.keys():
			var score : int = _terrain_score(cell)
			var dist_to_enemy = 999
			for p in _visible_enemies(unit):
				if p.unit_stats.team_id != unit.unit_stats.team_id and p.hit_points > 0:
					var d = abs(cell.x - p.grid_cell.x) + abs(cell.y - p.grid_cell.y)
					if d < dist_to_enemy:
						dist_to_enemy = d
			score += dist_to_enemy * 10
			var ally_near = false
			for dir in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
				var neighbor = cell + dir
				var neighbor_unit = UnitManager.get_unit_at_cell(neighbor)
				if neighbor_unit and neighbor_unit.unit_stats.team_id == unit.unit_stats.team_id:
					ally_near = true
					break
			if ally_near:
				score += 5
			score -= _get_cell_danger_score(cell, unit)

			if hp_ratio < 0.9 and ItemBattlefieldManager.get_active_orbs().has(cell):
				score += 200

			if score > best_score:
				best_score = score
				best_cell = cell

		if best_cell != unit.grid_cell:
			var path = UnitManager.calculate_path(unit.grid_cell, best_cell, unit)
			if path.size() > 0:
				return {"type": "move", "unit": unit, "path": path}
		return null

	best_cell = unit.grid_cell
	best_score = -999
	var is_ranged := _is_ranged_unit(unit)

	var protected_ally : Unit = null
	if not is_ranged:
		protected_ally = _find_threatened_backliner(unit)

	# ★ 新增：判断全队是否都处于“无法攻击”状态，如果是，远程也必须主动推进
	var all_ally_cannot_attack = true
	for ally in UnitManager.unit_list:
		if ally.unit_stats.team_id == unit.unit_stats.team_id and ally.hit_points > 0:
			if _can_attack_from_cell(ally, ally.grid_cell):
				all_ally_cannot_attack = false
				break

	for cell in reachable.keys():
		var terrain_score : int = _terrain_score(cell)
		var score : int = 0

		var ally_near = false
		for dir in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var neighbor = cell + dir
			var neighbor_unit = UnitManager.get_unit_at_cell(neighbor)
			if neighbor_unit and neighbor_unit.unit_stats.team_id == unit.unit_stats.team_id:
				ally_near = true
				break

		if is_ranged:
			var can_attack := _can_attack_from_cell(unit, cell)
			if can_attack:
				# ★ v4.8：能攻击到敌人的格，基础分从 100 提到 300，确保攻击位优先于地形
				score = 300 + int(terrain_score / 2.0)
				var nd := _nearest_enemy_dist(unit, cell)
				if nd < 999:
					score += nd * 25
			else:
				if all_ally_cannot_attack:
					var nd := _nearest_enemy_dist(unit, cell)
					if nd < 999:
						score = -nd * 10 + int(terrain_score / 2.0)
					else:
						score = -80 + int(terrain_score / 2.0)
				else:
					score = -80 + int(terrain_score / 2.0)

			var ally_dist := _nearest_ally_dist(unit, cell)
			if ally_dist < 999:
				score += maxi(-15, 10 - ally_dist * 3)
		else:
			# ★ v4.8：近战地形分减半，避免 AI 为 10% 减伤放弃进攻位
			score = int(terrain_score * 0.5)
			# ★ v6.68：优先站到能与友军夹住同一敌人的格子
			score += _flanking_setup_score(unit, cell)

			var dist_to_enemy = 999
			for p in _visible_enemies(unit):
				if p.unit_stats.team_id != unit.unit_stats.team_id and p.hit_points > 0:
					var d = abs(cell.x - p.grid_cell.x) + abs(cell.y - p.grid_cell.y)
					if d < dist_to_enemy:
						dist_to_enemy = d

			# ★ v4.8：能从该格攻击到敌人 → +250（原 +120），确保贴脸优先于地形
			if dist_to_enemy <= 1:
				score += 250
			elif dist_to_enemy == 2:
				score += 100
			elif dist_to_enemy == 3:
				score += 30
			else:
				score -= (dist_to_enemy - 3) * 20   # 远离惩罚加重

			var ally_dist := _nearest_ally_dist(unit, cell)
			if ally_dist < 999:
				score += maxi(0, 10 - ally_dist) * 10

			var enemies_around = 0
			var allies_around = 0
			for dir in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
				var n = UnitManager.get_unit_at_cell(cell + dir)
				if n:
					if n.unit_stats.team_id == unit.unit_stats.team_id:
						allies_around += 1
					else:
						enemies_around += 1

			if enemies_around > allies_around:
				score -= 40 * (enemies_around - allies_around)

			if _can_attack_from_cell(unit, cell):
				score += 50

			if protected_ally != null and is_instance_valid(protected_ally):
				var pa_dist : int = abs(cell.x - protected_ally.grid_cell.x) \
								  + abs(cell.y - protected_ally.grid_cell.y)
				if pa_dist <= 1:
					score += 60
				elif pa_dist == 2:
					score += 25

		if ally_near:
			score += 5

		if is_ranged:
			score -= _get_cell_danger_score(cell, unit)
		else:
			score -= int(_get_cell_danger_score(cell, unit) * 0.3)

		if score > best_score:
			best_score = score
			best_cell = cell

	if best_cell != unit.grid_cell:
		var path = UnitManager.calculate_path(unit.grid_cell, best_cell, unit)
		if path.size() > 0:
			return {"type": "move", "unit": unit, "path": path}

	return null

func _find_threatened_backliner(unit: Unit) -> Unit:
	var wt = unit.get_weapon_type()
	if wt in ["bow", "crossbow", "staff", "spellbook"]:
		return null

	var best : Unit = null
	var best_score := 0.0
	for ally in UnitManager.unit_list:
		if not is_instance_valid(ally): continue
		if ally == unit: continue
		if ally.unit_stats.team_id != unit.unit_stats.team_id: continue
		if ally.hit_points <= 0: continue
		var awt = ally.get_weapon_type()
		if not (awt in ["bow", "crossbow", "staff", "spellbook"]):
			continue
		var hp_ratio := float(ally.hit_points) / float(max(1, ally.unit_stats.max_hp))
		if hp_ratio > 0.6: continue

		var covered := 0
		for enemy in _visible_enemies(unit):
			if not is_instance_valid(enemy): continue
			if enemy.unit_stats.team_id == unit.unit_stats.team_id: continue
			if enemy.hit_points <= 0: continue
			var mr : int = enemy.get_effective_attack_range()
			var minr : int = enemy.get_effective_min_attack_range()
			var d : int = abs(ally.grid_cell.x - enemy.grid_cell.x) \
						+ abs(ally.grid_cell.y - enemy.grid_cell.y)
			if d >= minr and d <= mr:
				covered += 1
		if covered >= 2:
			var score := (1.0 - hp_ratio) * covered
			if score > best_score:
				best_score = score
				best = ally
	return best

func _can_attack_from_cell(unit: Unit, cell: Vector2i) -> bool:
	var max_range : int = unit.get_effective_attack_range()
	var min_range : int = unit.get_effective_min_attack_range()
	
	for enemy in _visible_enemies(unit):
		if enemy.unit_stats.team_id == unit.unit_stats.team_id: continue
		if enemy.hit_points <= 0: continue
		var dist = abs(cell.x - enemy.grid_cell.x) + abs(cell.y - enemy.grid_cell.y)
		if dist >= min_range and dist <= max_range:
			return true
	return false

# ---- 低血量生存移动 ----
func _evaluate_survival_move(unit: Unit):
	var move_mv : int = unit.remaining_move
	if move_mv <= 0:
		return null
	var reachable = UnitManager.get_reachable_cells(unit.grid_cell, move_mv, unit)
	if reachable.is_empty():
		return null

	var best_cell = unit.grid_cell
	var best_score = -999

	var orbs = ItemBattlefieldManager.get_active_orbs()
	if not orbs.is_empty():
		for cell in reachable.keys():
			if cell in orbs:
				var path = UnitManager.calculate_path(unit.grid_cell, cell, unit)
				if path.size() > 0:
					return {"type": "move", "unit": unit, "path": path}

	if _turn_manager != null:
		for cell in reachable.keys():
			if cell == unit.grid_cell: continue
			if _turn_manager.map_functions.has(cell):
				var cfg = _turn_manager.map_functions[cell]
				if cfg.has("event_id"):
					var event_id = cfg["event_id"]
					if EventManager.is_event_completed(event_id): continue
					var event_def = EventManager.get_event(event_id)
					if event_def.is_empty(): continue
					var actions = event_def.get("actions", [])
					for action in actions:
						if action.get("type") == "heal" and action.get("amount", 0) > 0:
							var path = UnitManager.calculate_path(unit.grid_cell, cell, unit)
							if path.size() > 0:
								return {"type": "move", "unit": unit, "path": path}

	var healers = []
	for ally in UnitManager.unit_list:
		if ally.unit_stats.team_id == unit.unit_stats.team_id and ally != unit and ally.hit_points > 0:
			if ally.get_weapon_type() == "staff":
				healers.append(ally)
	if healers.size() > 0:
		var nearest_healer = healers[0]
		var min_dist = 999
		for h in healers:
			var d = abs(h.grid_cell.x - unit.grid_cell.x) + abs(h.grid_cell.y - unit.grid_cell.y)
			if d < min_dist:
				min_dist = d
				nearest_healer = h
		var dirs = [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]
		var target_cell = unit.grid_cell
		for d in dirs:
			var neighbor = nearest_healer.grid_cell + d
			if neighbor.x < 0 or neighbor.x >= TerrainManager.grid_size.x or neighbor.y < 0 or neighbor.y >= TerrainManager.grid_size.y:
				continue
			if not UnitManager.is_cell_occupied(neighbor) and reachable.has(neighbor):
				target_cell = neighbor
				break
		if target_cell != unit.grid_cell:
			var path = UnitManager.calculate_path(unit.grid_cell, target_cell, unit)
			if path.size() > 0:
				return {"type": "move", "unit": unit, "path": path}
		else:
			best_cell = unit.grid_cell
			var best_dist = 999
			for cell in reachable.keys():
				var d = abs(cell.x - nearest_healer.grid_cell.x) + abs(cell.y - nearest_healer.grid_cell.y)
				if d < best_dist and not UnitManager.is_cell_occupied(cell):
					best_dist = d
					best_cell = cell
			if best_cell != unit.grid_cell:
				var path = UnitManager.calculate_path(unit.grid_cell, best_cell, unit)
				if path.size() > 0:
					return {"type": "move", "unit": unit, "path": path}

	best_cell = unit.grid_cell
	best_score = -999
	for cell in reachable.keys():
		var terrain = TerrainManager.get_terrain(cell)
		var td : Dictionary = TerrainManager.TERRAIN_DATA.get(terrain, {})
		var phys_red : float = float(td.get("physical_reduction", 0.0))
		var mag_red : float = float(td.get("magic_reduction", 0.0))
		var score : int = int((phys_red + mag_red) * 100.0)
		var dist_to_enemy = 999
		for p in _visible_enemies(unit):
			if p.unit_stats.team_id != unit.unit_stats.team_id and p.hit_points > 0:
				var d = abs(cell.x - p.grid_cell.x) + abs(cell.y - p.grid_cell.y)
				if d < dist_to_enemy:
					dist_to_enemy = d
		score += dist_to_enemy * 20
		var ally_near = false
		for dir in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var neighbor = cell + dir
			var neighbor_unit = UnitManager.get_unit_at_cell(neighbor)
			if neighbor_unit and neighbor_unit.unit_stats.team_id == unit.unit_stats.team_id:
				ally_near = true
				break
		if ally_near:
			score += 5
		score -= _get_cell_danger_score(cell, unit)

		if score > best_score:
			best_score = score
			best_cell = cell

	if best_cell != unit.grid_cell:
		var path = UnitManager.calculate_path(unit.grid_cell, best_cell, unit)
		if path.size() > 0:
			return {"type": "move", "unit": unit, "path": path}

	return null


# ---- 辅助移动函数 ----
func _find_best_move_to_target(unit: Unit, target_cell: Vector2i, min_range: int, max_range: int) -> Array:
	var move_mv : int = unit.remaining_move
	if move_mv <= 0:
		return []
	var reachable = UnitManager.get_reachable_cells(unit.grid_cell, move_mv, unit)
	var best_cell = unit.grid_cell
	var best_dist = -1
	var found = false
	for cell in reachable.keys():
		var dist = abs(cell.x - target_cell.x) + abs(cell.y - target_cell.y)
		if dist >= min_range and dist <= max_range:
			if not found or dist < best_dist:
				best_dist = dist
				best_cell = cell
				found = true
	if found and best_cell != unit.grid_cell:
		return UnitManager.calculate_path(unit.grid_cell, best_cell, unit)
	return []

func _greedy_move_towards(unit: Unit, target_cell: Vector2i) -> Array:
	var move_mv : int = unit.remaining_move
	if move_mv <= 0:
		return []
	var reachable = UnitManager.get_reachable_cells(unit.grid_cell, move_mv, unit)
	if reachable.is_empty():
		return []
	var best_cell = unit.grid_cell
	var best_dist = INF
	for cell in reachable.keys():
		if UnitManager.is_cell_occupied(cell):
			continue
		var dist = abs(cell.x - target_cell.x) + abs(cell.y - target_cell.y)
		if dist < best_dist:
			best_dist = dist
			best_cell = cell
	if best_cell == unit.grid_cell:
		return []
	return UnitManager.calculate_path(unit.grid_cell, best_cell, unit)


func _retry_find_path(unit: Unit) -> Array:
	var move_mv : int = unit.remaining_move
	if move_mv <= 0:
		return []
	var reachable = UnitManager.get_reachable_cells(unit.grid_cell, move_mv, unit)
	if reachable.is_empty():
		return []

	var best_cell = unit.grid_cell
	var best_score = -999999
	var has_candidate = false
	var is_ranged := _is_ranged_unit(unit)

	for cell in reachable.keys():
		if cell == unit.grid_cell:
			continue
		if UnitManager.is_cell_occupied(cell):
			continue

		var nearest_enemy_dist : int = 9999
		for enemy in _visible_enemies(unit):
			if enemy.unit_stats.team_id == unit.unit_stats.team_id:
				continue
			if enemy.hit_points <= 0:
				continue
			var d = abs(cell.x - enemy.grid_cell.x) + abs(cell.y - enemy.grid_cell.y)
			if d < nearest_enemy_dist:
				nearest_enemy_dist = d

		var score : int = 0
		if is_ranged:
			if _can_attack_from_cell(unit, cell):
				score = 1000 + nearest_enemy_dist * 15
			else:
				score = -nearest_enemy_dist * 5
		else:
			score = -nearest_enemy_dist * 10

		score += _terrain_score(cell) * 3

		for dir in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var neighbor_unit = UnitManager.get_unit_at_cell(cell + dir)
			if neighbor_unit and neighbor_unit.unit_stats.team_id == unit.unit_stats.team_id:
				score += 5
				break

		if score > best_score:
			best_score = score
			best_cell = cell
			has_candidate = true

	if not has_candidate or best_cell == unit.grid_cell:
		return []

	return UnitManager.calculate_path(unit.grid_cell, best_cell, unit)


# ============================================================
#  AI 队列执行
# ============================================================
func _process_ai_queue(serial: int):
	while ai_queue.size() > 0:
		await get_tree().create_timer(0.25).timeout
		if serial != _run_serial:
			return

		# 有界等待对话；标志残留时不无限挂起（看门狗也会兜底）。
		var dialogue_wait: float = 0.0
		while Globals.is_dialogue_active and dialogue_wait < 5.0:
			await get_tree().process_frame
			dialogue_wait += get_process_delta_time()
			if serial != _run_serial:
				return
			if not is_instance_valid(self):
				return
			if _turn_manager == null or _turn_manager.is_game_over:
				_processing = false
				return

		if _turn_manager.is_game_over:
			_processing = false
			print("[AI] 游戏结束，终止")
			return
		if ai_queue.size() == 0:
			break

		var task = ai_queue.pop_front()
		var unit = task["unit"]
		if not is_instance_valid(unit) or unit.hit_points <= 0:
			continue

		if task.has("phase_version") \
				and int(task["phase_version"]) != int(unit.get_meta("boss_phase_version", 0)):
			var new_action = _decide_action(unit)
			if new_action and new_action["type"] != "wait":
				new_action["phase_version"] = int(unit.get_meta("boss_phase_version", 0))
				ai_queue.push_front(new_action)
			continue

		match task["type"]:
			"attack":
				var target = task["target"]
				if not is_instance_valid(target) or target.hit_points <= 0:
					var new_action = _decide_action(unit)
					if new_action and new_action["type"] != "wait":
						new_action["phase_version"] = int(unit.get_meta("boss_phase_version", 0))
						ai_queue.push_front(new_action)
					continue

				if target == unit:
					print("[AI] %s 自愈" % unit.unit_stats.unit_name)
				else:
					print("[AI] %s 攻击 %s" % [
						unit.unit_stats.unit_name, target.unit_stats.unit_name])
				SignalBus.request_highlight_unit.emit(target)
				await get_tree().create_timer(0.3).timeout
				if serial != _run_serial:
					return
				await CombatManager.execute_attack(unit, target, _pick_enemy_active_skill(unit))
				if serial != _run_serial:
					return
				if is_instance_valid(unit):
					unit.can_act_this_turn = false
					unit.has_attacked = true
					unit.set_gray(true)
				SignalBus.request_clear_highlight_unit.emit()
			"move":
				var path = task["path"]
				if path.size() == 0 or UnitManager.is_cell_occupied(path[-1]):
					path = _retry_find_path(unit)
					if path.size() == 0 or UnitManager.is_cell_occupied(path[-1]):
						continue
				print("[AI] %s 移动 %d 格" % [unit.unit_stats.unit_name, path.size()])
				_turn_manager.start_ai_movement(unit, path)
				await _turn_manager.move_completed
				if serial != _run_serial:
					return
			"wait":
				unit.can_act_this_turn = false
				unit.set_gray(true)

	if serial != _run_serial:
		return
	# 队列结束：残留可行动单位统一置灰，避免敌方回合结束后仍显示为可操作。
	for u in UnitManager.unit_list:
		if not is_instance_valid(u) or u.unit_stats == null:
			continue
		if u.unit_stats.team_id == 1:
			u.can_act_this_turn = false
			u.taunt_rounds_left = 0
			u.taunt_by = null
			if u.hit_points > 0:
				u.set_gray(true)

	_processing = false
	print("[AI] 队列处理完毕")
	ai_queue_finished.emit()


## ★ v8.x：敌方主动技能选择——目前只放开「Boss + 带 status_apply_on_hit 的专属攻击」。
##   为什么要收这么窄：敌方 AI 原本只普攻（设计口径见 GameplayDesignDoc 4.4），
##   一旦普遍放开会让所有敌人开始放技能，平衡全变。这里只给「Boss 的机制型攻击」开口，
##   当前唯一命中的是深渊龙主·终焉的「枯萎之息」（死亡枯萎累积）。
##   返回 "" 表示本次按普攻结算，execute_attack 会自动回退。
func _pick_enemy_active_skill(unit: Unit) -> String:
	if not is_instance_valid(unit) or unit.unit_stats == null:
		return ""
	if not unit.unit_stats.is_boss:
		return ""
	for tid in TalentManager.get_ready_active_skills(unit):
		var d = TalentManager.get_talent_data(tid)
		if d == null or not d.is_active_skill:
			continue
		# 治疗/增益类不给敌方用（敌方没有需要治疗的队友，也会打乱 AI 目标选择）
		if str(d.effect_type) != "attack":
			continue
		var soh : Variant = d.effect_params.get("status_apply_on_hit", {})
		if soh is Dictionary and not (soh as Dictionary).is_empty():
			return str(tid)
	return ""


func _on_move_completed():
	pass

func clear_state():
	_run_serial += 1
	ai_queue.clear()
	_processing = false
	first_ai_unit = null


# ============================================================
#  加权随机选目标
# ============================================================
func _pick_target_by_weight(candidates: Array) -> Dictionary:
	var top_score : int = -999999
	for c in candidates:
		if c["score"] > top_score:
			top_score = c["score"]

	var finalists : Array = []
	for c in candidates:
		if c["score"] >= top_score - AI_SCORE_TOLERANCE:
			finalists.append(c)

	if finalists.size() == 1:
		return finalists[0]

	var total_weight : int = 0
	for f in finalists:
		total_weight += maxi(1, f["score"] + AI_WEIGHT_OFFSET)

	var roll : int = randi() % total_weight
	var acc : int = 0
	for f in finalists:
		acc += maxi(1, f["score"] + AI_WEIGHT_OFFSET)
		if acc > roll:
			return f

	return finalists[0]


func _evaluate_taunt_attack(unit: Unit, taunter: Unit) -> Dictionary:
	if not is_instance_valid(taunter) or bool(taunter.get("hide_ready")):
		return {}
	var min_range = unit.get_effective_min_attack_range()
	var max_range = unit.get_effective_attack_range()

	var dist = abs(unit.grid_cell.x - taunter.grid_cell.x) \
			+ abs(unit.grid_cell.y - taunter.grid_cell.y)

	if dist >= min_range and dist <= max_range:
		return {"type": "attack", "unit": unit, "target": taunter,
				"weapon_id": unit.get_equipped_weapon_id()}

	var path = _find_best_move_to_target(unit, taunter.grid_cell, min_range, max_range)
	if path.size() > 0:
		return {"type": "move", "unit": unit, "path": path}

	var greedy = _greedy_move_towards(unit, taunter.grid_cell)
	if greedy.size() > 0:
		return {"type": "move", "unit": unit, "path": greedy}

	return {}

# 寻找移动范围内可达的最近血瓶
func _find_reachable_orb(unit: Unit) -> Vector2i:
	# 满血不找血瓶
	if unit.hit_points >= unit.unit_stats.max_hp:
		return Vector2i(-1, -1)
		
	var orbs = ItemBattlefieldManager.get_active_orbs()
	if orbs.is_empty():
		return Vector2i(-1, -1)
		
	var move_mv = unit.remaining_move
	if move_mv <= 0:
		return Vector2i(-1, -1)
		
	var reachable = UnitManager.get_reachable_cells(unit.grid_cell, move_mv, unit)
	
	var best_cell = Vector2i(-1, -1)
	var min_dist = 9999
	for cell in orbs:
		if reachable.has(cell):
			if UnitManager.is_cell_occupied(cell):
				continue
			var d = abs(cell.x - unit.grid_cell.x) + abs(cell.y - unit.grid_cell.y)
			if d < min_dist:
				min_dist = d
				best_cell = cell
				
	return best_cell
