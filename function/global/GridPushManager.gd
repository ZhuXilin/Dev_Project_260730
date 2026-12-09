class_name GridPushManager
extends RefCounted

## ============================================================
##  GridPushManager — 击退 / 撞墙 / 连撞 / 危险地形（v6.68）
## ============================================================
##  位置后果系统的地基：把目标沿方向逐格推开，判定边界/不可通行地形/
##  单位占位造成的撞击。三分支后果按本次主伤害的 50% 结算：
##    撞墙(山/墙壁等不可通行有碰撞地形，不含水面)/撞我方单位 → 被推者自伤+眩晕+撞退弹回动画；
##    撞敌方单位 → 对方吃 50% 主伤害、不位移，被推者不再二次扣，双方都播撞退弹回动画。
##  最终落点是灰烬地块时生成危险地形伤害事件。
##  与 v6.63 体系兼容：不改变攻击按钮；所有位置伤害只产出事件，由 CombatManager
##  统一走 _apply_damage_with_effects(..., trigger_abnormal=false) 结算。
##  配置来自 soulfire_identity.json 的 knockback / position 段。
## ============================================================

const CFG_FILE: String = "soulfire_identity.json"


static func get_config() -> Dictionary:
	var raw: Variant = GameConfigManager.get_value(CFG_FILE, "knockback", null)
	return raw as Dictionary if raw is Dictionary else {}


## 按爆发阈值取默认击退格数（快爆1/中节奏2/慢攒1）
static func get_cells_for_threshold(threshold: int) -> int:
	var cfg: Dictionary = get_config()
	var by: Dictionary = cfg.get("cells_by_threshold", {})
	var v: Variant = by.get(str(threshold), 1)
	return maxi(0, int(v))


## 世界坐标（与 Battlefield.grid_to_world 同口径，避免依赖场景实例）
static func _world_of(cell: Vector2i) -> Vector2:
	var ox: float = cell.x * MapConst.CELL_SIZE + MapConst.CELL_SIZE / 2.0
	var oy: float = cell.y * MapConst.CELL_SIZE + MapConst.CELL_SIZE / 2.0
	return Vector2(ox, oy)


static func _attacker_attack(attacker: Unit) -> int:
	if is_instance_valid(attacker) and attacker.unit_stats != null:
		return maxi(0, int(CombatManager.get_current_attack_base(attacker)))
	return 0


static func _block_at(cell: Vector2i, ignore_unit: Unit) -> Dictionary:
	var gs: Vector2i = TerrainManager.grid_size
	if gs.x <= 0 or gs.y <= 0:
		gs = MapConst.DEFAULT_MAP_SIZE
	if cell.x < 0 or cell.y < 0 or cell.x >= gs.x or cell.y >= gs.y:
		return {"blocked": true, "unit": null}
	var td: Dictionary = TerrainManager.TERRAIN_DATA.get(TerrainManager.get_terrain(cell), {})
	if not bool(td.get("passable", true)):
		return {"blocked": true, "unit": null}
	var occupant: Unit = UnitManager.get_unit_at_cell(cell)
	if occupant != null and occupant != ignore_unit:
		return {"blocked": true, "unit": occupant}
	return {"blocked": false, "unit": null}


## 格子是否可站立（在边界内 + 地形可通行 + 无单位占位）
static func _can_stand(cell: Vector2i, ignore_unit: Unit) -> bool:
	return not bool(_block_at(cell, ignore_unit).get("blocked", true))


## 【已废弃·勿用】旧版逐格探测，仅被废弃的 _push_chain 调用；新逻辑见 push()。
static func _resolve_steps(unit: Unit, cells: int, dir: Vector2i) -> Dictionary:
	var cur: Vector2i = unit.grid_cell
	var moved: int = 0
	var blocked: bool = false
	var blocker: Unit = null
	for _i in range(cells):
		var nxt: Vector2i = cur + dir
		var block: Dictionary = _block_at(nxt, unit)
		if bool(block.get("blocked", false)):
			blocked = true
			blocker = block.get("unit", null)
			break
		cur = nxt
		moved += 1
	return {"cur": cur, "moved": moved, "blocked": blocked, "blocker": blocker}


## 撞退 + 弹回动画：沿撞击方向冲出一小段再弹回原位，纯表现不改 grid_cell。
##  amplitude / duration 从 knockback 配置读取，缺省 3px / 0.18s。
static func play_bounce(unit: Unit, dir: Vector2i) -> void:
	if not is_instance_valid(unit) or dir == Vector2i.ZERO:
		return
	var cfg: Dictionary = get_config()
	var amplitude: float = maxf(1.0, float(cfg.get("bounce_amplitude", 3.0)))
	var duration: float = maxf(0.05, float(cfg.get("bounce_duration", 0.18)))
	var origin: Vector2 = unit.position
	var punch: Vector2 = origin + Vector2(dir).normalized() * amplitude
	var tw := unit.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_property(unit, "position", punch, duration * 0.35)
	tw.tween_property(unit, "position", origin, duration * 0.65)
	tw.tween_callback(func():
		if is_instance_valid(unit):
			unit.position = origin
	)


static func _add_event(ctx: Dictionary, victim: Unit, source: Unit, kind: String, \
		damage: int, stun: int, cell: Vector2i) -> void:
	var events: Array = ctx.get("events", [])
	events.append({
		"unit": victim,
		"source": source,
		"kind": kind,
		"damage": damage,
		"stun": stun,
		"cell": cell,
	})
	ctx["events"] = events


## 【已废弃·勿用】旧版递归连撞链，push() 已改三分支不再调用。
## 保留仅为历史参考；新逻辑见 push()。
static func _push_chain(attacker: Unit, unit: Unit, cells: int, dir: Vector2i, \
		depth: int, ctx: Dictionary) -> Dictionary:
	var res: Dictionary = {"moved": 0, "final_cell": unit.grid_cell if is_instance_valid(unit) else Vector2i.ZERO, \
		"hit_wall": false, "wall_damage": 0, "stun": 0, "chained": 0}
	if not is_instance_valid(unit) or unit.hit_points <= 0 or cells <= 0 or dir == Vector2i.ZERO:
		return res
	var uid: int = unit.get_instance_id()
	var visited: Dictionary = ctx.get("visited", {})
	if visited.has(uid):
		return res
	visited[uid] = true
	ctx["visited"] = visited

	var cfg: Dictionary = get_config()
	var atk: int = _attacker_attack(attacker)
	var step_info: Dictionary = _resolve_steps(unit, cells, dir)
	var blocker_v: Variant = step_info.get("blocker", null)
	var blocker: Unit = null
	if blocker_v is Unit:
		blocker = blocker_v as Unit
	var max_depth: int = clampi(int(cfg.get("max_chain_depth", 3)), 1, 8)

	# 1) 撞到单位：先推前面那个（深度优先），它让开后本单位可能继续前进。
	if blocker != null and depth < max_depth and not visited.has(blocker.get_instance_id()):
		var remain: int = cells - int(step_info.get("moved", 0))
		var chain_cells: int = maxi(maxi(1, int(cfg.get("min_chain_cells", 1))), remain)
		await _push_chain(attacker, blocker, chain_cells, dir, depth + 1, ctx)
		var falloff: float = pow(maxf(0.0, float(cfg.get("chain_damage_falloff", 0.6))), float(depth))
		var collide_dmg: int = maxi(1, int(float(atk) * float(cfg.get("push_damage", 0.15)) * falloff))
		_add_event(ctx, blocker, attacker, "unit_collision", collide_dmg, 0, blocker.grid_cell)
		ctx["chain_depth"] = maxi(int(ctx.get("chain_depth", 0)), depth + 1)
		var chained_units: Array = ctx.get("chain_units", [])
		chained_units.append(blocker.get_instance_id())
		ctx["chain_units"] = chained_units
		res["chained"] = depth + 1
		# 前单位已经移动，重算本单位路径（可能被完全让开）
		step_info = _resolve_steps(unit, cells, dir)
		blocker_v = step_info.get("blocker", null)
		blocker = null
		if blocker_v is Unit:
			blocker = blocker_v as Unit

	# 2) 仍被阻挡（墙/边界/不可通行/无法再推的单位）→ 撞墙结算
	if bool(step_info.get("blocked", false)):
		var remain: int = cells - int(step_info.get("moved", 0))
		if remain > 0:
			var wall_dmg: int = maxi(1, int(float(atk) * float(cfg.get("wall_damage_per_cell", 0.2)) * float(remain)))
			var wall_stun: int = maxi(0, int(cfg.get("wall_stun_rounds", 1)))
			var final_cell: Vector2i = step_info.get("cur", unit.grid_cell)
			_add_event(ctx, unit, attacker, "wall", wall_dmg, wall_stun, final_cell)
			res["hit_wall"] = true
			res["wall_damage"] = wall_dmg
			res["stun"] = wall_stun
			unit.play_hit_effect(Vector2(dir), true)

	# 3) 逐格位移动画（最后移动，保证连撞的视觉顺序是"前面先走、后面跟上"）
	var cur: Vector2i = step_info.get("cur", unit.grid_cell)
	var moved: int = int(step_info.get("moved", 0))
	if moved > 0:
		var step_frames: int = maxi(1, int(cfg.get("step_frames", 3)))
		var step_dur: float = 0.12 / float(step_frames) * 2.0
		var tw := unit.create_tween()
		tw.set_ignore_time_scale(true)
		tw.tween_property(unit, "position", _world_of(cur), step_dur * float(moved))
		unit.update_position(cur)
		await tw.finished

	res["moved"] = moved
	res["final_cell"] = cur

	# 4) 危险地形：落入敌方灰烬地块 → 一次性伤害事件（地块消费掉）。
	#    己方地块不伤自己，保留给敌人踩。
	if PositionManager.is_danger_cell(cur) and PositionManager.danger_enabled():
		var tile_v: Variant = CombatManager.ash_tiles.get(cur, null)
		if tile_v is Dictionary:
			var tile: Dictionary = tile_v as Dictionary
			if unit.unit_stats == null or int(tile.get("team", -1)) != unit.unit_stats.team_id:
				var danger_dmg: int = PositionManager.danger_damage(cur)
				if danger_dmg > 0:
					var source: Unit = PositionManager.danger_owner(cur)
					if source == null or not is_instance_valid(source):
						source = attacker
					CombatManager.ash_tiles.erase(cur)
					_add_event(ctx, unit, source, "danger", danger_dmg, 0, cur)
					unit.play_hit_effect(Vector2(dir), true)
	return res


## 击退主入口（async）。
##   attacker: 施加击退者（伤害与击杀归属来源；敌我阵营判定也以它为准）
##   target: 被推单位（如我方撞中的敌方 A）
##   cells: 最多推几格
##   dir: 推动方向（主轴单位向量，从攻击者指向目标）
##   main_damage: 本次主伤害；位置后果伤害按其 50% 结算，<=0 时回退用攻击者攻击力
##
## ★ 三分支后果（碰到阻挡时只结算一次并停止）：
##   1) 墙 / 边界 / 不可通行        → 被推者 A 吃 50% 主伤害 + 眩晕（按 A 数据结算）
##   2) 敌方单位 B（≠ attacker 阵营）→ B 吃 50% 主伤害（按 B 数据结算、来源 attacker），
##                                     B 不位移，A 不再二次扣
##   3) 我方单位 C（= attacker 阵营）→ 等同撞墙：被推者 A 吃 50% 主伤害 + 眩晕
##   空地 → A 正常位移，无二次伤害；成功落到敌方灰烬地块仍触发危险地形伤害。
## 返回：{moved, hit_wall, wall_damage, stun, final_cell, chained, events, chain_depth, chain_units}
##   events 内每条：{unit, source, kind, damage, stun, cell}
## 纯计算：沿 dir 推 target 最多 cells 格，得到落点与撞击分支（不播动画、不产事件、不改位置）。
##   返回 {moved, final_cell, hit: ""|"wall"|"ally"|"enemy", blocker: Unit|null, blocker_cell}
##   表现层（play_travel / play_impact）与结算层（push）共用这份结果，保证动画与逻辑同一落点。
static func resolve(attacker: Unit, target: Unit, cells: int, dir: Vector2i, allow_dead: bool = false) -> Dictionary:
	var info: Dictionary = {"moved": 0, "final_cell": target.grid_cell if is_instance_valid(target) else Vector2i.ZERO, \
		"hit": "", "blocker": null, "blocker_cell": Vector2i.ZERO}
	if not is_instance_valid(target) or (target.hit_points <= 0 and not allow_dead) or cells <= 0 or dir == Vector2i.ZERO:
		return info
	var atk_team: int = -99
	if is_instance_valid(attacker) and attacker.unit_stats != null:
		atk_team = attacker.unit_stats.team_id
	var cur: Vector2i = target.grid_cell
	var moved: int = 0
	for _i in range(cells):
		var nxt: Vector2i = cur + dir
		var block: Dictionary = _block_at(nxt, target)
		if not bool(block.get("blocked", false)):
			cur = nxt
			moved += 1
			continue
		var blocker_v: Variant = block.get("unit", null)
		if blocker_v is Unit and is_instance_valid(blocker_v as Unit):
			var blocker: Unit = blocker_v as Unit
			var blocker_team: int = -99
			if blocker.unit_stats != null:
				blocker_team = blocker.unit_stats.team_id
			info["hit"] = "ally" if (atk_team >= 0 and blocker_team == atk_team) else "enemy"
			info["blocker"] = blocker
			info["blocker_cell"] = blocker.grid_cell
		else:
			info["hit"] = "wall"
		break
	info["moved"] = moved
	info["final_cell"] = cur
	return info


## 表现层：主伤害命中后立刻调用，让位移动画与受击/震屏同时启动。
##   - 有位移：快速滑到目标格，到位后 flush 受击 shader；返回 Tween 供调用方 await。
##   - 撞击（无位移）：撞退弹回 + flush 受击 shader 同时启动，返回 null。
##   只改视觉 position，不改 grid_cell；逻辑落点由 push 在结算时统一 update_position。
##   allow_dead=true 用于「击退致死」：目标 HP 已归零时仍播位移，实现"先推到格子再表演死亡"。
static func play_travel(target: Unit, dir: Vector2i, info: Dictionary, allow_dead: bool = false) -> Tween:
	if not is_instance_valid(target): return null
	if target.hit_points <= 0 and not allow_dead: return null
	var moved: int = int(info.get("moved", 0))
	if moved > 0:
		var cfg: Dictionary = get_config()
		var travel_dur: float = maxf(0.02, float(cfg.get("push_travel_duration", 0.05)))
		var tw := target.create_tween()
		tw.set_ignore_time_scale(true)
		tw.tween_property(target, "position", _world_of(info.get("final_cell", target.grid_cell)), travel_dur * float(moved))
		tw.tween_callback(func():
			if is_instance_valid(target) and target.hit_points > 0:
				target.flush_pending_hurt(Vector2(dir))
		)
		return tw
	elif str(info.get("hit", "")) != "":
		# 撞击（无位移）：撞退弹回与 shader 受击动画同时启动
		var blocker_v: Variant = info.get("blocker", null)
		if str(info.get("hit", "")) == "enemy" and blocker_v is Unit and is_instance_valid(blocker_v as Unit):
			play_bounce(blocker_v as Unit, dir)
		play_bounce(target, dir)
		target.flush_pending_hurt(Vector2(dir))
	return null


static func push(attacker: Unit, target: Unit, cells: int, dir: Vector2i, main_damage: int = 0, resolved: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {"moved": 0, "hit_wall": false, "wall_damage": 0, "stun": 0, \
		"final_cell": target.grid_cell if is_instance_valid(target) else Vector2i.ZERO, \
		"chained": 0, "events": [], "chain_depth": 0, "chain_units": []}
	if not is_instance_valid(target) or target.hit_points <= 0 or cells <= 0 or dir == Vector2i.ZERO:
		return result

	var cfg: Dictionary = get_config()
	var base_dmg: int = main_damage if main_damage > 0 else _attacker_attack(attacker)
	var half: int = maxi(1, int(float(base_dmg) * 0.5))
	var wall_stun: int = maxi(0, int(cfg.get("wall_stun_rounds", 1)))

	# 落点与撞击分支：外部已提前算好则复用，保证与表现层同一致
	var info: Dictionary = resolved if not resolved.is_empty() else resolve(attacker, target, cells, dir)
	var cur: Vector2i = info.get("final_cell", target.grid_cell)
	var moved: int = int(info.get("moved", 0))
	var hit: String = str(info.get("hit", ""))

	var ctx: Dictionary = {"events": []}
	if hit == "wall" or hit == "ally":
		# 撞墙 / 撞我方单位 → 被推者 A 吃 50% + 眩晕（撞我方时 C 不受伤）
		_add_event(ctx, target, attacker, "wall", half, wall_stun, cur)
		result["hit_wall"] = true
		result["wall_damage"] = half
		result["stun"] = wall_stun
	elif hit == "enemy":
		# 撞敌方单位 B → B 吃 50%（按 B 数据、来源 attacker），B 不位移，A 不再二次扣
		var blocker_v: Variant = info.get("blocker", null)
		if blocker_v is Unit and is_instance_valid(blocker_v as Unit):
			_add_event(ctx, blocker_v as Unit, attacker, "unit_collision", half, 0, info.get("blocker_cell", (blocker_v as Unit).grid_cell))
			result["chained"] = 1

	# 逻辑落点统一在结算时更新（表现层只改过 position）
	if moved > 0:
		target.update_position(cur)

	result["moved"] = moved
	result["final_cell"] = cur

	# 危险地形：成功落到敌方灰烬地块 → 一次性伤害事件（地块消费）
	if moved > 0 and PositionManager.is_danger_cell(cur) and PositionManager.danger_enabled():
		var tile_v: Variant = CombatManager.ash_tiles.get(cur, null)
		if tile_v is Dictionary:
			var tile: Dictionary = tile_v as Dictionary
			if target.unit_stats == null or int(tile.get("team", -1)) != target.unit_stats.team_id:
				var danger_dmg: int = PositionManager.danger_damage(cur)
				if danger_dmg > 0:
					var source: Unit = PositionManager.danger_owner(cur)
					if source == null or not is_instance_valid(source):
						source = attacker
					CombatManager.ash_tiles.erase(cur)
					_add_event(ctx, target, source, "danger", danger_dmg, 0, cur)

	result["events"] = ctx.get("events", [])
	return result
