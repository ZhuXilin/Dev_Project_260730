extends Node

## ★ v7.24：灰烬地块系统（独立模块）。
##   从 CombatManager 抽离地块数据 + 生成/结算/触发逻辑，集中管理。
##   作为 autoload 单例 AshTileSystem 使用。
##
##   两种地块：
##   · 旧灰烬流派（move）：移动后起点留地块，敌方踩上去立即受伤并清除。
##   · 龙裔转职（delayed）：占据/攻击过的格子留地块，下回合开始结算站在上面的敌方。
##
##   兼容性：CombatManager.ash_tiles 仍指向本模块的 tiles（同一 Dictionary 实例），
##   外部模块（GridPushManager/PositionManager/Battlefield）直接访问不受影响。

const ASH_TILE_MAX : int = 12

signal tile_kill_requested(owner, victim)   # 地块伤害击杀 → 交给 CombatManager 统一结算

var tiles : Dictionary = {}        # cell -> {damage, team, owner, expire_clock, delayed}
var turn_clock : int = 0


func reset() -> void:
	tiles.clear()
	turn_clock = 0


## 回合推进：过期地块清除（旧口径，每次我方回合 tick）
func tick() -> void:
	turn_clock += 1
	var expired : Array = []
	for cell in tiles:
		var t : Dictionary = tiles[cell]
		if int(t.get("expire_clock", 0)) <= turn_clock:
			expired.append(cell)
	for cell in expired:
		tiles.erase(cell)
	if not expired.is_empty():
		SignalBus.request_ash_tiles_changed.emit()


## 通用投放：延迟型地块（龙裔转职被动用）
func place_at(cell: Vector2i, tile_owner: Unit, damage: int, duration: int = 1) -> void:
	if tile_owner == null or not is_instance_valid(tile_owner): return
	tiles[cell] = {
		"damage": damage,
		"team": tile_owner.unit_stats.team_id,
		"owner": tile_owner,
		# ★ v7.43：duration=1 表示"活到下一次我方回合开始"——tick_delayed_damage 先结算伤害，
		#   随后 tick() 推进时钟并过期。expire=turn_clock+duration 让它在那一回合的 tick 后清除，
		#   不再多存活一回合（旧 +1 导致地块跟爆发状态一起消失的错觉）。
		"expire_clock": turn_clock + duration,
		"delayed": true,
	}
	_trim()
	SignalBus.request_ash_tiles_changed.emit()


## 旧灰烬流派：移动后起点留地块（踩上去触发型）
func drop_from_move(unit: Unit, damage: int, duration: int = 2) -> void:
	if unit == null or not is_instance_valid(unit): return
	var origin : Vector2i = unit.previous_grid_cell
	if origin == unit.grid_cell or origin == Vector2i(-1, -1): return
	tiles[origin] = {
		"damage": damage,
		"team": unit.unit_stats.team_id,
		"owner": unit,
		"expire_clock": turn_clock + duration,
	}
	_trim()
	SignalBus.request_ash_tiles_changed.emit()


## 回合开始：结算站在"延迟型"地块上的敌方（龙裔转职）
## ★ v7.43：改为协程，逐个地块扣血+跳字并留 0.28s 间隔，
##   与地图功能格(EventManager)的 0.3s 节奏一致，避免多个地块伤害"同时发生"。
func tick_delayed_damage() -> void:
	var to_erase : Array = []
	for cell in tiles.keys():
		var t : Dictionary = tiles[cell]
		if not bool(t.get("delayed", false)): continue
		var victim = UnitManager.get_unit_at_cell(cell)
		if victim == null or victim.hit_points <= 0: continue
		if not is_instance_valid(victim): continue
		if int(t.get("team", -1)) == victim.unit_stats.team_id: continue
		var dmg : int = int(t.get("damage", 0))
		if dmg <= 0: continue
		# ★ v7.44：先把镜头+光标移到该格并锁操作，再结算伤害，让玩家看清哪里发生了什么
		await InputManager.begin_map_effect_focus(cell)
		var victim_name : String = victim.unit_stats.display_name
		var victim_pos : Vector2 = victim.global_position
		var dead : bool = victim.apply_damage(dmg)
		SignalBus.request_damage_popup.emit(victim_pos, dmg, false, false, false)
		SignalBus.request_hint_override.emit("灰烬 · %s 受 %d 伤害" % [victim_name, dmg], 0.9)
		SoundManager.play_hit_sound()
		# 逐个展示：与地图 HP 格、其他回合开始伤害同节奏
		await get_tree().create_timer(0.28).timeout
		InputManager.end_map_effect_focus()
		if dead:
			tile_kill_requested.emit(t.get("owner"), victim)
		to_erase.append(cell)
	for cell in to_erase:
		tiles.erase(cell)
	if not to_erase.is_empty():
		SignalBus.request_ash_tiles_changed.emit()


## 踩中地块触发（旧灰烬流派）：友方踩回1魂火，敌方受伤；一次性消耗
func trigger_on_step(unit: Unit) -> void:
	if unit == null or not is_instance_valid(unit) or unit.hit_points <= 0: return
	var cell : Vector2i = unit.grid_cell
	if not tiles.has(cell): return
	var t : Dictionary = tiles[cell]
	tiles.erase(cell)
	SignalBus.request_ash_tiles_changed.emit()
	if int(t.get("team", -1)) == unit.unit_stats.team_id:
		if unit.unit_stats.team_id == 0:
			SoulFireManager.add(1)
			SignalBus.request_hint_override.emit("灰烬 · 队友借火回 1 魂火", 0.8)
		return
	var dmg : int = int(t.get("damage", 0))
	if dmg <= 0: return
	var dead : bool = unit.apply_damage(dmg)
	SignalBus.request_damage_popup.emit(unit.global_position, dmg, false, false, false)
	if dead:
		tile_kill_requested.emit(t.get("owner"), unit)


func _trim() -> void:
	while tiles.size() > ASH_TILE_MAX:
		tiles.erase(tiles.keys()[0])
