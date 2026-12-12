class_name MapGenerator
extends Node

const NON_COMBAT_TYPES : Array = [
	MapNode.NodeType.TREASURE,
	MapNode.NodeType.FORGE,
	MapNode.NodeType.CHAPEL,
]

const COMBAT_TYPES : Array = [
	MapNode.NodeType.NORMAL,
	MapNode.NodeType.ELITE,
	MapNode.NodeType.BOSS,
]


# ============================================================
#  入口：布局驱动
# ============================================================
static func generate_day(
	day: int,
	_level_list: Array[MapData] = [],
	gen_config: MapGenConfig = null,
	run_seed: int = 0
) -> MapLevelData:
	# 全局 RNG 仍按原行为初始化，供非地图系统使用；地图本身只用局部 rng。
	randomize()
	var rng := RandomNumberGenerator.new()
	var seed_provider: MapSeedProvider = gen_config.seed_provider if gen_config != null else null
	if seed_provider == null:
		seed_provider = MapSeedProvider.new()
	rng.seed = seed_provider.get_day_seed(run_seed, day)

	var rules: MapGenRules = gen_config.rules if gen_config != null else null
	var policy: MapTopologyPolicy = gen_config.topology_policy if gen_config != null else null

	# ★ L3：拓扑由策略按天自动生成，不再读手工变体。
	if policy != null and policy.has_rule(day):
		var rule: MapTopologyDayRule = policy.get_rule(day)
		var topology_gen := MapTopologyGenerator.new()
		var day_layout: MapLayoutDay = topology_gen.generate_for_day(day, rule, rng, rules)
		return _generate_from_layout(day, day_layout, gen_config, rng, rule)

	push_error("[MapGenerator] day=%d 没有拓扑策略（topology_policy）" % day)
	return null


# ============================================================
#  布局驱动
# ============================================================
static func _generate_from_layout(
	day: int,
	day_layout: MapLayoutDay,
	gen_config: MapGenConfig,
	rng: RandomNumberGenerator,
	day_rule: MapTopologyDayRule = null
) -> MapLevelData:
	var data = MapLevelData.new()
	data.day = day

	var nodes: Array[MapNode] = []

	# ---- ★ L1：类型解析交给可插拔的 node_resolver ----
	#   默认 MapDedupResolver 保持 v6.57 的"整天去重"语义，只是把等权 randi
	#   换成权重插槽 + 局部 rng，因此节点树与去重约束都不变。
	var resolver: MapNodeResolver = gen_config.node_resolver if gen_config != null else null
	if resolver == null:
		resolver = MapDedupResolver.new()
	var weight_provider: MapWeightProvider = gen_config.weight_provider if gen_config != null else null
	if weight_provider == null:
		weight_provider = MapStaticWeightProvider.new()
	var rules: MapGenRules = gen_config.rules if gen_config != null else null
	var resolved_types: Array = resolver.resolve_types(
		day_layout, rng, weight_provider, {"day": day, "rules": rules}
	)

	# ★ v5.18 问号保底：布局把 QUESTION 放进 random_pool 后，"同层不重复"会挤压问号，
	# 部分轮次一个问号都不出。只要布局里有问号候选，本轮就强制保留至少一个。
	# 配方模式下类型已由用户指定，跳过随机保底（否则会凭空多出问号破坏配方）。
	var use_recipe: bool = day_rule != null and day_rule.has_recipe()
	if not use_recipe:
		_ensure_question_spawn(day_layout, resolved_types, rng, rules)

	# ★ 问号不相邻：当天若有两个问号被连线直接相连，改写其中一个为普通类型。
	#   保底仍留至少一个问号；改写优先从该节点候选池的非问号类型里按权重抽。
	#   配方模式同样生效（这是用户明确要求的结构约束，与数量配方不冲突）。
	_resolve_adjacent_questions(day_layout, resolved_types, rng, rules, weight_provider)

	# ---- 创建节点 ----
	# ★ v7.70：问号揭示避重——收集本天已出现的显式类型，揭示时优先避开
	var used_types : Array = []
	for t in resolved_types:
		if int(t) != MapNode.NodeType.QUESTION and not used_types.has(int(t)):
			used_types.append(int(t))
	for i in range(day_layout.nodes.size()):
		var ln : MapLayoutNode = day_layout.nodes[i]
		var actual_type : int = resolved_types[i]
		var n : MapNode = _create_node(actual_type as MapNode.NodeType, ln.position, ln.layer)
		n.display_offset_x = ln.display_offset_x
		n.display_jitter = ln.display_jitter
		n.unlock_relics = ln.unlock_relics.duplicate()
		n.unlock_units = ln.unlock_units.duplicate()

		# 问号节点解析：避开已用类型，揭示后把自己也登记进去，防止两个问号同结果
		if n.node_type == MapNode.NodeType.QUESTION:
			n.hidden_node_type = _roll_question_node_type(rng, rules, used_types)
			if not used_types.has(n.hidden_node_type):
				used_types.append(n.hidden_node_type)

		nodes.append(n)

	# ---- 建立连接 ----
	for i in range(day_layout.nodes.size()):
		var layout_node : MapLayoutNode = day_layout.nodes[i]
		var from_node : MapNode = nodes[i]
		for target_idx in layout_node.connects_to:
			if target_idx < 0 or target_idx >= nodes.size():
				push_warning("[MapGenerator] day=%d node[%d] 的 connects_to 越界: %d" % [day, i, target_idx])
				continue
			var to_node : MapNode = nodes[target_idx]
			if not from_node.connected_nodes.has(to_node):
				from_node.connected_nodes.append(to_node)

	# ---- 找根节点 ----
	var root: MapNode = null
	for n in nodes:
		if n.layer == 0:
			root = n
			break
	if root == null and not nodes.is_empty():
		root = nodes[0]

	# ★ 问号保底：每层至少一个非战斗结果。
	#   配方模式下用户已明确指定各类型数量，跳过这两个会改写 node_type 的保底，
	#   否则 NORMAL 会被偷偷改成 TREASURE，配方数量就对不上了。
	if not use_recipe:
		_apply_question_guarantee(nodes, rng, rules)
		_ensure_min_noncombat(nodes, rng, rules)

	_assign_map_data_to_all_nodes(nodes, rng)

	# ★ v6.58：胜利目标唯一数据源=地图场景的 VictoryObjectiveTrigger。
	#   预读到 MapNode.objective_type 仅供地图界面标记；判胜仍由战场加载 trigger 决定。
	_read_objective_from_scenes(nodes)

	# ★ 把 layout 层的波次/增援写入 map_data（layout 显式值优先，rules 补默认）
	_apply_wave_from_layout(nodes, day_layout, rng, rules, day_rule)

	# ★ 起点空节点：玩家主单位的站位，layer = -1 落在首层下方；连到所有 layer 0 节点。
	#   放在所有节点处理之后追加，避免被问号保底/地图分配/目标预读等流程误伤。
	var start_node := MapNode.new()
	start_node.node_type = MapNode.NodeType.START
	start_node.layer = -1
	start_node.custom_label = "起点"
	start_node.is_visited = true
	for n in nodes:
		if n.layer == 0 and not start_node.connected_nodes.has(n):
			start_node.connected_nodes.append(n)
	nodes.append(start_node)

	data.nodes = nodes
	data.root_node = root
	data.map_name = "第%d天" % day
	return data


# ============================================================
#  ★ v5.18 问号保底：布局含 QUESTION 候选 → 本轮至少生成一个问号
#  原因：random_pool 里的 QUESTION 会被"同层不重复"挤压。
#  做法：若 resolved_types 里没有 QUESTION，但布局某节点的 random_pool
#  含 QUESTION，则挑一个候选节点强制定为 QUESTION。
# ============================================================
static func _ensure_question_spawn(day_layout: MapLayoutDay, resolved_types: Array, rng: RandomNumberGenerator, rules: MapGenRules) -> void:
	if day_layout == null or resolved_types.size() != day_layout.nodes.size():
		return
	if rules != null and not rules.question_guarantee:
		return
	# 已有问号，无需保底
	for t in resolved_types:
		if t == MapNode.NodeType.QUESTION:
			return
	# 收集含问号候选的节点索引（优先 layer>0，避免影响起始层语义）
	var candidates : Array = []
	for i in range(day_layout.nodes.size()):
		var ln : MapLayoutNode = day_layout.nodes[i]
		if ln.random_pool.has(MapNode.NodeType.QUESTION):
			candidates.append(i)
	if candidates.is_empty():
		return
	var pick_idx : int = candidates[rng.randi() % candidates.size()]
	resolved_types[pick_idx] = MapNode.NodeType.QUESTION
	print("[MapGenerator] 问号保底：node[%d] 强制为 QUESTION（布局含候选但本轮未 roll 出）" % pick_idx)


# ============================================================
#  ★ 问号不相邻：有连线直接相连的两个 QUESTION 改写其一。
#    - 改写优先从该节点 random_pool 的非问号候选里按权重抽，空池回退 NORMAL。
#    - 至少保留一个问号（respect question_guarantee），避免把保底改没。
#    - 拓扑连线不变，只改 resolved_types，因此不影响可达性。
# ============================================================
static func _resolve_adjacent_questions(
	day_layout: MapLayoutDay,
	resolved_types: Array,
	rng: RandomNumberGenerator,
	rules: MapGenRules,
	weight_provider: MapWeightProvider
) -> void:
	if day_layout == null or resolved_types.size() != day_layout.nodes.size():
		return

	var changed: Dictionary = {}  # idx -> true，记录已改写，避免重复处理
	for i in range(day_layout.nodes.size()):
		if int(resolved_types[i]) != MapNode.NodeType.QUESTION:
			continue
		var ln_i: MapLayoutNode = day_layout.nodes[i]
		for target_idx in ln_i.connects_to:
			if target_idx < 0 or target_idx >= day_layout.nodes.size():
				continue
			if target_idx == i or changed.has(target_idx):
				continue
			if int(resolved_types[target_idx]) != MapNode.NodeType.QUESTION:
				continue

			# 至少保留一个问号：若改掉 target 会让全天问号归零，则跳过
			if _count_questions(resolved_types) <= 1:
				return

			var ln_t: MapLayoutNode = day_layout.nodes[target_idx]
			var new_type: int = _pick_non_question_type(ln_t, target_idx, rng, weight_provider, rules)
			resolved_types[target_idx] = new_type
			changed[target_idx] = true
			print("[MapGenerator] 问号不相邻：node[%d] 与 node[%d] 相连，node[%d] 改为 %s" % [
				i, target_idx, target_idx, MapConst.get_node_display_name(new_type)])


static func _count_questions(resolved_types: Array) -> int:
	var n: int = 0
	for t in resolved_types:
		if int(t) == MapNode.NodeType.QUESTION:
			n += 1
	return n


static func _pick_non_question_type(
	ln: MapLayoutNode,
	idx: int,
	rng: RandomNumberGenerator,
	weight_provider: MapWeightProvider,
	rules: MapGenRules
) -> int:
	var candidates: Array = []
	for t in ln.random_pool:
		if int(t) != MapNode.NodeType.QUESTION:
			candidates.append(int(t))
	if candidates.is_empty():
		candidates = [MapNode.NodeType.NORMAL]

	var ctx: Dictionary = {
		"day": 0, "layer": ln.layer, "layout_node": ln, "index": idx,
		"rules": rules, "purpose": "replace_adjacent_question",
	}
	var total: float = 0.0
	for t in candidates:
		total += maxf(0.0, weight_provider.get_weight(t, ctx))
	if total <= 0.0:
		return candidates[rng.randi() % candidates.size()]

	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for t in candidates:
		acc += maxf(0.0, weight_provider.get_weight(t, ctx))
		if roll < acc:
			return t
	return candidates[candidates.size() - 1]


# ============================================================
#  问号节点掷骰（战斗类型）
# ============================================================
static func _roll_question_node_type(rng: RandomNumberGenerator, rules: MapGenRules, exclude: Array = []) -> int:
	# ★ 问号揭示避重：exclude 里是本天已经出现的类型，优先不重复（v7.70）
	# ★ v6.75：单位不再带流派标签，改从队伍防具统计
	var tag_weights : Dictionary = {}
	# ★ autoload 在编辑器（@tool 预览）里未实例化，调用会报 placeholder instance。
	#   编辑器上下文跳过流派加权，仅影响工具预览；运行时（非编辑器）行为不变。
	if not Engine.is_editor_hint() and (rules == null or rules.tag_bias_enabled):
		tag_weights = SetBonusManager.get_team_armor_tag_counts()

	var top_tags : Array = []
	var sorted_tags = tag_weights.keys()
	sorted_tags.sort_custom(func(a, b): return tag_weights[a] > tag_weights[b])
	if sorted_tags.size() > 0:
		top_tags.append(sorted_tags[0])
	if sorted_tags.size() > 1:
		top_tags.append(sorted_tags[1])

	var pool : Array = [
		{"type": MapNode.NodeType.NORMAL,  "weight": 35, "tag": ""},
		{"type": MapNode.NodeType.ELITE,   "weight": 25, "tag": ""},
		{"type": MapNode.NodeType.TREASURE,"weight": 20, "tag": ""},
		{"type": MapNode.NodeType.FORGE,   "weight": 10, "tag": ""},
		{"type": MapNode.NodeType.CHAPEL,  "weight": 10, "tag": ""},
	]

	for entry in pool:
		var t_type = entry["type"]
		var add_w = 0
		for t in top_tags:
			match t:
				"冰冻":
					if t_type in [MapNode.NodeType.NORMAL, MapNode.NodeType.ELITE, MapNode.NodeType.CHAPEL]:
						add_w += 15
				"吸血":
					if t_type in [MapNode.NodeType.ELITE, MapNode.NodeType.FORGE]:
						add_w += 15
				"灼烧":
					if t_type in [MapNode.NodeType.ELITE, MapNode.NodeType.TREASURE]:
						add_w += 15
				"中毒":
					if t_type in [MapNode.NodeType.ELITE, MapNode.NodeType.NORMAL]:
						add_w += 10
				"守护":
					if t_type in [MapNode.NodeType.TREASURE, MapNode.NodeType.CHAPEL]:
						add_w += 15
				"暴击":
					if t_type in [MapNode.NodeType.FORGE, MapNode.NodeType.TREASURE]:
						add_w += 15
		entry["weight"] += add_w

	# 过滤已用类型；若全被排除则退回整池（数据限制，无法避免）
	var candidates : Array = []
	for entry in pool:
		if exclude.has(int(entry["type"])):
			continue
		candidates.append(entry)
	if candidates.is_empty():
		candidates = pool
	var total : float = 0.0
	for entry in candidates:
		total += float(entry["weight"])
	if total <= 0.0:
		return MapNode.NodeType.NORMAL
	var roll : float = rng.randf() * total
	var acc : float = 0.0
	for entry in candidates:
		acc += float(entry["weight"])
		if roll < acc:
			return entry["type"]

	return MapNode.NodeType.NORMAL


# ============================================================
#  ★ 问号保底：每层至少一个非战斗结果
# ============================================================
static func _apply_question_guarantee(nodes: Array, rng: RandomNumberGenerator, rules: MapGenRules) -> void:
	if rules != null and not rules.noncombat_per_layer:
		return
	# 按层分组
	var by_layer : Dictionary = {}
	for n in nodes:
		if not by_layer.has(n.layer):
			by_layer[n.layer] = []
		by_layer[n.layer].append(n)

	for layer_key in by_layer:
		var layer_nodes : Array = by_layer[layer_key]

		# 1. 该层已有显式非战斗节点？跳过
		var has_explicit_non_combat : bool = false
		for n in layer_nodes:
			if n.node_type in NON_COMBAT_TYPES:
				has_explicit_non_combat = true
				break
		if has_explicit_non_combat:
			continue

		# 2. 收集该层所有 QUESTION 节点
		var question_nodes : Array = []
		for n in layer_nodes:
			if n.node_type == MapNode.NodeType.QUESTION:
				question_nodes.append(n)
		if question_nodes.is_empty():
			continue

		# 3. QUESTION 解析后是否已有非战斗？
		var has_non_combat_question : bool = false
		for n in question_nodes:
			if n.hidden_node_type in NON_COMBAT_TYPES:
				has_non_combat_question = true
				break
		if has_non_combat_question:
			continue

		# 4. 全战斗 → 强制把其中一个 QUESTION 改为非战斗
		var target : MapNode = question_nodes[rng.randi() % question_nodes.size()]
		target.hidden_node_type = _roll_non_combat_question_type(rng, rules)
		print("[MapGenerator] 问号保底：layer %d 强制 QUESTION → %s" % [
			layer_key, MapConst.get_node_display_name(target.hidden_node_type)])


## L2：全天非战斗下限。优先改写 QUESTION 的隐藏类型，其次把 NORMAL 改为 TREASURE。
static func _ensure_min_noncombat(nodes: Array, rng: RandomNumberGenerator, rules: MapGenRules) -> void:
	if rules == null or rules.min_noncombat_per_day <= 0:
		return
	var count: int = 0
	for n in nodes:
		var node: MapNode = n
		var t: int = node.node_type
		if t == MapNode.NodeType.QUESTION:
			t = node.hidden_node_type
		if t in NON_COMBAT_TYPES:
			count += 1
	if count >= rules.min_noncombat_per_day:
		return
	for n in nodes:
		var node: MapNode = n
		if node.node_type == MapNode.NodeType.QUESTION:
			node.hidden_node_type = _roll_non_combat_question_type(rng, rules)
			count += 1
			if count >= rules.min_noncombat_per_day:
				return
	for n in nodes:
		var node: MapNode = n
		if node.node_type == MapNode.NodeType.NORMAL:
			node.node_type = MapNode.NodeType.TREASURE
			count += 1
			if count >= rules.min_noncombat_per_day:
				return


static func _read_objective_from_scenes(nodes: Array) -> void:
	# ★ v6.58：胜利条件唯一数据源=每张战场地图 .tscn 里的 VictoryObjectiveTrigger。
	#   这里在生成地图节点时预读一次，缓存到 MapNode.objective_type 供地图界面显示标记。
	#   缓存按 scene.resource_path 去重，避免同一张地图重复 instantiate。
	var cache : Dictionary = {}
	for node in nodes:
		var map_node : MapNode = node as MapNode
		if map_node == null or map_node.map_data == null:
			continue
		var scene : PackedScene = map_node.map_data.scene
		if scene == null:
			continue
		var key : String = scene.resource_path
		if not cache.has(key):
			cache[key] = _peek_objective_type(scene)
		map_node.objective_type = int(cache[key])


## 从 PackedScene 里找 VictoryObjectiveTrigger，读它的 objective_type。
## 只读取导出属性，不进入场景树（PackedScene.get_state 无需 instantiate）。
static func _peek_objective_type(scene: PackedScene) -> int:
	var state : SceneState = scene.get_state()
	for i in range(state.get_node_count()):
		var is_trigger : bool = false
		var obj_type : int = MapData.ObjectiveType.ANNIHILATE
		for j in range(state.get_node_property_count(i)):
			var pname : String = state.get_node_property_name(i, j)
			var pval : Variant = state.get_node_property_value(i, j)
			if pname == "script" and pval is Script:
				# 用脚本路径识别，避免依赖全局类名注册顺序
				if (pval as Script).resource_path.ends_with("VictoryObjectiveTrigger.gd"):
					is_trigger = true
			elif pname == "objective_type":
				obj_type = int(pval)
		if is_trigger:
			return obj_type
	return MapData.ObjectiveType.ANNIHILATE


# ============================================================
#  layout 波次 → MapData
# ============================================================
static func _apply_wave_from_layout(nodes: Array, day_layout: MapLayoutDay, rng: RandomNumberGenerator, rules: MapGenRules, day_rule: MapTopologyDayRule = null) -> void:
	if day_layout == null:
		return
	if nodes.size() != day_layout.nodes.size():
		return

	for i in range(nodes.size()):
		var map_node : MapNode = nodes[i]
		var layout_node : MapLayoutNode = day_layout.nodes[i]
		if map_node == null or layout_node == null:
			continue
		if map_node.map_data == null:
			continue

		var real_type : int = map_node.node_type
		if real_type == MapNode.NodeType.QUESTION and map_node.hidden_node_type != -1:
			real_type = map_node.hidden_node_type
		if real_type in NON_COMBAT_TYPES:
			continue

		# ★ L2：layout 上的显式值优先；没配的值由 rules 按层补默认。
		# 这是"预埋波次上限"，不是最终启用波数——最终值在强度确定后再算。
		var preset_max_waves : int = 1
		if layout_node.max_waves > 1:
			preset_max_waves = layout_node.max_waves
		elif rules != null:
			preset_max_waves = rules.roll_wave(map_node.layer)

		if layout_node.reinforcement_count > 0:
			map_node.map_data.reinforcement_count = layout_node.reinforcement_count
		elif rules != null:
			map_node.map_data.reinforcement_count = rules.roll_reinforce(map_node.layer)

		# 强度档写入 MapData，运行时折算为敌方等级成长
		if layout_node.intensity > 0:
			map_node.map_data.intensity = clampi(layout_node.intensity, 0, 3)
		elif rules != null:
			map_node.map_data.intensity = rules.roll_intensity(map_node.layer, rng)

		# ★ 全天强度偏移（Day2 等高压日拉高整体难度）
		if day_rule != null and day_rule.intensity_bonus != 0:
			map_node.map_data.intensity = clampi(map_node.map_data.intensity + day_rule.intensity_bonus, 0, 3)

		# ★ L3：BOSS 当天强度偏移（终局日拉高）
		if map_node.node_type == MapNode.NodeType.BOSS and day_rule != null and day_rule.boss_intensity_bonus != 0:
			map_node.map_data.intensity = clampi(map_node.map_data.intensity + day_rule.boss_intensity_bonus, 0, 3)

		# ★ 节点随机出的难度决定启用波次：难度越高波次越多，但不超过预埋上限。
		#   map_data.max_waves 存的是"本次实际启用波数"，地图按钮/胜利评级也按这个口径显示。
		#   Boss 节点照样按难度分波——Boss 单位由 WaveManager 强制锁定在第 1 波出场。
		var enabled_waves : int = preset_max_waves
		if rules != null:
			enabled_waves = rules.waves_for_intensity(map_node.map_data.intensity)
		map_node.map_data.max_waves = clampi(enabled_waves, 1, preset_max_waves)

		# 高收益倍率：显式值优先，否则走倍率池；倍率>1 且规则要求时必须带强度
		var mult: float = 1.0
		if layout_node.reward_multiplier > 1.0:
			mult = layout_node.reward_multiplier
		elif rules != null:
			mult = rules.roll_reward_mult(rng)
		if mult > 1.0 and rules != null and rules.reward_mult_requires_intensity and map_node.map_data.intensity <= 0:
			mult = 1.0
		map_node.map_data.reward_multiplier = mult


# ============================================================
#  保底专用：非战斗 QUESTION 类型掷骰
# ============================================================
static func _roll_non_combat_question_type(rng: RandomNumberGenerator, rules: MapGenRules) -> int:
	# ★ v6.75：单位不再带流派标签，改从队伍防具统计
	var tag_weights : Dictionary = {}
	if rules == null or rules.tag_bias_enabled:
		tag_weights = SetBonusManager.get_team_armor_tag_counts()

	var pool : Array = [
		{"type": MapNode.NodeType.TREASURE, "weight": 70},
		{"type": MapNode.NodeType.FORGE,    "weight": 30},
	]

	for entry in pool:
		if entry["type"] == MapNode.NodeType.TREASURE:
			if tag_weights.has("冰冻") or tag_weights.has("吸血") or tag_weights.has("守护"):
				entry["weight"] += 15
		elif entry["type"] == MapNode.NodeType.FORGE:
			if tag_weights.has("吸血") or tag_weights.has("暴击"):
				entry["weight"] += 15

	var total : float = 0.0
	for entry in pool:
		total += float(entry["weight"])
	if total <= 0.0:
		return MapNode.NodeType.TREASURE
	var roll : float = rng.randf() * total
	var acc : float = 0.0
	for entry in pool:
		acc += float(entry["weight"])
		if roll < acc:
			return entry["type"]
	return MapNode.NodeType.TREASURE


# ============================================================
#  节点创建
# ============================================================
static func _create_node(type: MapNode.NodeType, pos: Vector2, layer: int) -> MapNode:
	var node = MapNode.new()
	node.node_type = type
	node.position = pos
	node.layer = layer
	node.is_available = false
	node.is_visited = false
	node.node_id = "L%d_X%d_Y%d" % [layer, int(pos.x * 10.0), int(pos.y * 10.0)]
	return node


# ============================================================
#  地图数据分配
# ============================================================
static func _assign_map_data_to_all_nodes(nodes: Array, rng: RandomNumberGenerator):
	var combat_nodes_by_type : Dictionary = {}
	for node in nodes:
		var real_type : int = node.node_type
		if node.node_type == MapNode.NodeType.QUESTION and node.hidden_node_type != -1:
			real_type = node.hidden_node_type

		if real_type in NON_COMBAT_TYPES:
			var placeholder = MapData.new()
			placeholder.node_type = real_type
			node.map_data = placeholder
			continue

		if not combat_nodes_by_type.has(real_type):
			combat_nodes_by_type[real_type] = []
		combat_nodes_by_type[real_type].append(node)

	for node_type in combat_nodes_by_type:
		var group : Array = combat_nodes_by_type[node_type]
		# ★ 编辑器（@tool 预览）里 autoload 未实例化，LevelManager/GameState 不可调用。
		#   直接给占位 MapData，预览只看拓扑/类型/强度；运行时行为不变。
		var maps : Array = []
		if not Engine.is_editor_hint():
			maps = LevelManager.get_random_maps_for_node_type(
				node_type, group.size(), GameState.main_unit_name, rng
			)
		for i in range(group.size()):
			if i < maps.size():
				group[i].map_data = maps[i]
			else:
				group[i].map_data = _create_fallback_map_data(node_type)


static func _create_fallback_map_data(_type: MapNode.NodeType) -> MapData:
	var map = MapData.new()
	map.map_name = "备用地图"
	return map
