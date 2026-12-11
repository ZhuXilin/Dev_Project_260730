extends Node
class_name UnitSpawner

const UNIT_PATH = Config.PATHS.UNIT_SCENE

## ★ 敌方强度统一由「等级成长」驱动，走与玩家一致的 attr_cap_levels 成长路径：
##   属性、HP、等级机制一起涨，不再对 max_hp 直接乘倍率。
## 敌方等级 = 基础 Lv1 + 天数档 + 强度档(intensity) + 节点类型档，钳制在 1~6。
const ENABLE_STRENGTH_SCALING : bool = true
const MAX_ENEMY_LEVEL : int = 6
const DAY_LEVEL_BONUS : Dictionary = {1: 0, 2: 1, 3: 2}
const INTENSITY_LEVEL_BONUS : Dictionary = {1: 1, 2: 2, 3: 3}


## 计算敌方单位等级：天数 + 节点强度档 + 节点类型（精英/Boss 关）叠加。
static func get_enemy_level(node_type: int, is_boss: bool, day: int, intensity: int) -> int:
	if not ENABLE_STRENGTH_SCALING:
		return 1
	var lv: int = 1
	lv += int(DAY_LEVEL_BONUS.get(day, 0))
	lv += int(INTENSITY_LEVEL_BONUS.get(clampi(intensity, 0, 3), 0))
	if not is_boss:
		match node_type:
			MapNode.NodeType.ELITE: lv += 1
			MapNode.NodeType.BOSS:  lv += 1
	return clampi(lv, 1, MAX_ENEMY_LEVEL)


## 按目标等级把成长属性加到 stats 上（与玩家 Unit.apply_level_up 同一套数据）。
##   cur_lv 参数语义：到达等级 L 的累计加成 = get_attr_cap_total_bonus(key, L-1)。
static func apply_enemy_level_growth(stats: UnitData, level: int) -> void:
	if level <= 1 or not ENABLE_STRENGTH_SCALING:
		stats.level = 1
		return
	var bonus: Dictionary = UnitDataManager.get_attr_cap_total_bonus(stats.unit_name, level - 1)
	for k in bonus:
		var amount: float = float(bonus[k])
		if amount <= 0.0:
			continue
		match k:
			"vitality", "max_hp":
				stats.max_hp += int(amount)
			# ★ v8.x：四维是 float，成长值带小数（枪兵力量 0.95/1.18 等），
			#   用 float 累加才能和玩家 apply_level_up 走出同一条曲线。
			"strength":     stats.strength += amount
			"dexterity":    stats.dexterity += amount
			"intelligence": stats.intelligence += amount
			"faith":        stats.faith += amount
			"move_range":   stats.move_range += int(amount)
	# 等级机制（射程 +1 / 移动 +1 等）：累加到目标等级前各档
	for i in range(level - 1):
		var mech: Dictionary = UnitDataManager.get_level_mechanics(stats.unit_name, i)
		for mk in mech:
			if not bool(mech[mk]):
				continue
			match mk:
				"range_plus_1": stats.attack_range_bonus += 1
				"move_plus_1":  stats.move_range += 1
	stats.level = level
	stats.hit_points = stats.max_hp


static func extract_configs_from_node(node: Node) -> Array[UnitConfig]:
	var configs: Array[UnitConfig] = []
	_find_unit_placers(node, configs)
	return configs


static func _find_unit_placers(node: Node, configs: Array[UnitConfig]):
	if node is UnitPlacerTool:
		var mode : int = node.placement_mode
		if mode == UnitPlacerTool.PlacementMode.FIXED_UNIT \
				or mode == UnitPlacerTool.PlacementMode.RANDOM_POOL:
			configs.append(node.export_config())
	for child in node.get_children():
		_find_unit_placers(child, configs)


static func parse_pool_entry(entry: String) -> Dictionary:
	var s : String = entry.strip_edges()
	if s == "":
		return {"base": "", "adv": ""}

	if s.begins_with("@"):
		var adv_id : String = s.substr(1).strip_edges()
		if adv_id == "":
			return {"base": "", "adv": ""}
		var adv = AdvancedClassManager.get_class_data(adv_id)
		if adv != null and adv.base_unit != "":
			return {"base": adv.base_unit, "adv": adv_id}
		var fallback : String = UnitDataManager.normalize_unit_key(adv_id)
		push_warning("[UnitSpawner] 未知进阶 id: @%s（回退为基础单位 %s）" % [adv_id, fallback])
		return {"base": fallback, "adv": ""}

	if s.contains(":"):
		var parts : PackedStringArray = s.split(":", false, 1)
		if parts.size() == 2:
			var base : String = UnitDataManager.normalize_unit_key(parts[0].strip_edges())
			var adv_id2 : String = parts[1].strip_edges()
			return {"base": base, "adv": adv_id2}

	return {"base": UnitDataManager.normalize_unit_key(s), "adv": ""}


static func _build_pool_map(configs: Array[UnitConfig]) -> Dictionary:
	var pool_map : Dictionary = {}
	for cfg in configs:
		if not cfg.is_random_pool: continue
		if cfg.pool_key == "": continue
		if pool_map.has(cfg.pool_key): continue
		if not cfg.enemy_pool.is_empty():
			pool_map[cfg.pool_key] = cfg.enemy_pool.duplicate()
	return pool_map


static func _get_pool_for_config(cfg: UnitConfig, pool_map: Dictionary) -> Array:
	if cfg.pool_key != "" and pool_map.has(cfg.pool_key):
		return pool_map[cfg.pool_key]
	if not cfg.enemy_pool.is_empty():
		return cfg.enemy_pool
	return []


static func _roll_enemy_for_config(cfg: UnitConfig, pool_map: Dictionary) -> Dictionary:
	var pool : Array = _get_pool_for_config(cfg, pool_map)
	if pool.is_empty():
		push_warning("[UnitSpawner] RANDOM_POOL 格子没有可用池子，pos=%s pool_key=%s" % [
			str(cfg.position), cfg.pool_key])
		return {}
	var entry : String = str(pool.pick_random())
	return parse_pool_entry(entry)


static func _apply_advanced_class(stats: UnitData, adv_id: String) -> void:
	if adv_id == "": return
	var adv = AdvancedClassManager.get_class_data(adv_id)
	if adv == null:
		push_warning("[UnitSpawner] 未知进阶职业: " + adv_id)
		return

	if adv.standalone_unit_id != "":
		var standalone : Dictionary = UnitDataManager.get_unit_data(adv.standalone_unit_id)
		if not standalone.is_empty():
			stats.max_hp = int(standalone.get("max_hp", stats.max_hp))
			stats.hit_points = stats.max_hp
			stats.strength = int(standalone.get("strength", stats.strength))
			stats.dexterity = int(standalone.get("dexterity", stats.dexterity))
			stats.intelligence = int(standalone.get("intelligence", stats.intelligence))
			stats.faith = int(standalone.get("faith", stats.faith))
			stats.move_range = int(standalone.get("move_range", stats.move_range))
			stats.core_trait = str(standalone.get("core_trait", stats.core_trait))
		else:
			push_warning("[UnitSpawner] standalone_unit_id 指向的条目不存在: " + adv.standalone_unit_id)
	else:
		for key in adv.stat_bonus:
			var val : int = int(adv.stat_bonus[key])
			match key:
				"max_hp":
					stats.max_hp += val
					stats.hit_points += val
				"strength":     stats.strength += val
				"dexterity":    stats.dexterity += val
				"intelligence": stats.intelligence += val
				"faith":        stats.faith += val
				"move_range":   stats.move_range += val

	if adv.granted_talent != "":
		# ★ v6.71：与 HeroShrineUI / 存档恢复口径统一，转职授予的主动技能降为残响被动
		stats.advanced_talent_id = TalentManager.resolve_granted_talent(adv.granted_talent)
	if adv.sprite_frames_path != "":
		stats.override_sprite_path = adv.sprite_frames_path
	stats.advanced_class = adv.id


static func spawn_units_from_configs(parent: Node, configs: Array[UnitConfig], grid_to_world_func: Callable):
	var pool_map : Dictionary = _build_pool_map(configs)

	for cfg in configs:
		var base_name : String = cfg.unit_name
		var adv_id : String = ""

		if cfg.is_random_pool:
			var picked : Dictionary = _roll_enemy_for_config(cfg, pool_map)
			if picked.is_empty(): continue
			base_name = str(picked.get("base", ""))
			adv_id = str(picked.get("adv", ""))
			if base_name == "": continue
		else:
			adv_id = cfg.advanced_class_id

		var stats = _create_unit_stats(cfg, base_name, adv_id)
		if stats == null: continue

		var unit = load(UNIT_PATH).instantiate()
		unit.setup_unit(stats, cfg.position)
		unit.set_meta("wave", cfg.wave)

		if cfg.wave > 1:
			unit.visible = false
			unit.process_mode = Node.PROCESS_MODE_DISABLED
			unit.can_act_this_turn = false
			unit.remaining_move = 0
			unit.hit_points = unit.unit_stats.max_hp
			if unit is CollisionObject2D:
				(unit as CollisionObject2D).set_collision_layer_value(1, false)

		parent.add_child(unit)
		unit.position = grid_to_world_func.call(cfg.position)
		UnitManager.register_unit(unit)


static func _create_unit_stats(cfg: UnitConfig, base_name: String, adv_id: String) -> UnitData:
	var name_key : String = base_name if base_name != "" else cfg.unit_name
	# 从 UnitDataManager 拿基础数据，此时武器数值已经在 get_default_stats 内部被直接读取并赋值
	var stats = UnitDataManager.get_default_stats(name_key)
	stats.unit_name = name_key

	if cfg.is_random_pool:
		stats.display_name = name_key
	elif cfg.display_name != "":
		stats.display_name = cfg.display_name

	if cfg.faction != "":
		stats.faction = cfg.faction

	# 应用地图编辑器里配置的覆盖属性（如自定义 HP、移动力等）
	cfg.apply_override(stats)
	
	stats.team_id = cfg.team_id
	stats.is_boss = cfg.is_boss
	if cfg.immobile and cfg.team_id == 1:
		stats.move_range = 0

	# ★ 核心清理：彻底移除 weapon_slot 赋值和多余的查表逻辑
	# 武器的 attack, range, modifier 等已经内联在 stats 里了

	if adv_id != "":
		_apply_advanced_class(stats, adv_id)
		if cfg.is_random_pool or cfg.display_name == "":
			var adv = AdvancedClassManager.get_class_data(adv_id)
			if adv != null and adv.name != "":
				stats.display_name = adv.name

	if cfg.avatar_override != "":
		stats.avatar_override = cfg.avatar_override

	# ★ 敌方强度：按等级成长（属性/HP/等级机制一起涨），不再直接乘 HP 倍率。
	#   等级由天数 + 节点强度档 + 节点类型折算；Boss 用自身数据 + 等级成长。
	if cfg.team_id == 1 and GameState.current_map_data != null:
		var node_type : int = GameState.current_map_data.node_type
		var intensity : int = int(GameState.current_map_data.intensity)
		var level : int = get_enemy_level(node_type, cfg.is_boss, GameState.current_day, intensity)
		apply_enemy_level_growth(stats, level)

	return stats


static func spawn_test_units(parent: Node, grid_to_world_func: Callable):
	var configs: Array[UnitConfig] = []
	var p1 = UnitConfig.new(); p1.unit_name = "剑士"; p1.team_id = 0; p1.position = Vector2i(15, 10); configs.append(p1)
	var p2 = UnitConfig.new(); p2.unit_name = "枪兵"; p2.team_id = 0; p2.position = Vector2i(15, 11); configs.append(p2)
	var e1 = UnitConfig.new(); e1.unit_name = "枪兵"; e1.team_id = 1; e1.position = Vector2i(3, 3); configs.append(e1)
	var e2 = UnitConfig.new(); e2.unit_name = "斧兵"; e2.team_id = 1; e2.position = Vector2i(3, 4); configs.append(e2)
	spawn_units_from_configs(parent, configs, grid_to_world_func)


static func spawn_party_from_gamestate(parent: Node, grid_to_world_func: Callable,
		spawn_points: Array[Vector2i]):
	var party = GameState.get_party_units()
	var alive : Array = []
	for u in party:
		if not u.is_dead: alive.append(u)
	var count = min(alive.size(), spawn_points.size())
	if alive.is_empty():
		print("[UnitSpawner] 警告：全队阵亡，无法生成单位")
		return

	for i in range(count):
		var unit_data = alive[i]
		var spawn_cell = spawn_points[i]

		if UnitManager.is_cell_occupied_including_hidden(spawn_cell):
			var new_cell : Vector2i = UnitManager.find_nearest_empty_cell(spawn_cell, 10)
			if new_cell == Vector2i(-1, -1):
				push_warning("[UnitSpawner] %s 找不到空位出生，跳过" % unit_data.unit_name)
				continue
			print("[UnitSpawner] %s 的出生点 %s 被占，推到 %s" % [
				unit_data.unit_name, str(spawn_cell), str(new_cell)])
			spawn_cell = new_cell

		unit_data.hit_points = unit_data.max_hp
		var unit = load(UNIT_PATH).instantiate()
		unit.restore_from_unit_data(unit_data, spawn_cell)
		parent.add_child(unit)
		unit.position = grid_to_world_func.call(spawn_cell)
		UnitManager.register_unit(unit)
