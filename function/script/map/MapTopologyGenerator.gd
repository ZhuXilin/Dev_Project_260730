@tool
extends Resource
class_name MapTopologyGenerator

## 路径优先的拓扑生成器（参考杀戮尖塔的地图生成思路）：
##   1) 先规划一张「稀疏、保序、不交叉」的路径网，而不是每层铺满节点再全连接；
##   2) 再把「稳健 / 混合 / 挑战」三种风格沿路径传播，让不同分支走上不同节点类型。
## 只决定"层数 / 节点数 / 连线 / 类型"，强度、波次、奖励由 MapGenerator 装配。

const X_CENTER : float = 200.0
const X_STRIDE : float = 60.0
const Y_START : float = 130.0
const Y_STRIDE : float = 44.0

## 分支风格：0=稳健 1=混合 2=挑战
const STYLE_SAFE: int = 0
const STYLE_MIXED: int = 1
const STYLE_RISK: int = 2

## 风格 × 节点类型 匹配分。索引 = 类型 ID（1普通 2精英 3宝箱 4首领 5魂栈 6英灵殿 7未知）。
## 只决定"同层里哪个槽位拿哪个类型"——不改变配方总数，也不改变位置倾向。
## 稳健线：补给/宝箱优先、避开精英；挑战线：精英/问号优先、避开补给。
const STYLE_SCORES: Array = [
	[0, 3, 0, 4, 0, 5, 5, 1],  # 稳健
	[0, 3, 2, 3, 0, 3, 3, 3],  # 混合
	[0, 1, 5, 1, 0, 0, 0, 4],  # 挑战
]


## 路线骨架：按 rule.route_pattern（0=自动抽）决定每层节点数形状。
## 相邻层宽度差 ≤1 → 保序连线绝不交叉。
## 1 三岔汇合：中间层全 mid（默认 3）
## 2 瓶颈二选一：挑一个中间层收窄到 2
## 3 风险双线：中间层全 2，左稳健 / 右挑战（风格在 _assign_branch_styles 里分化）
static func _build_route_counts(layers: int, rule: MapTopologyDayRule, rng: RandomNumberGenerator) -> Dictionary:
	var mid: int = clampi(floori(float(rule.middle_nodes_min + rule.middle_nodes_max) / 2.0), 2, 4)
	var pattern: int = clampi(rule.route_pattern, 0, 3)
	if pattern == 0:
		if layers - 2 < 2:
			pattern = 1
		else:
			pattern = 1 + rng.randi() % 3

	var counts: Array[int] = []
	counts.append(1)  # 唯一入口
	var mid_layers: int = maxi(0, layers - 2)
	for i in range(mid_layers):
		match pattern:
			3:
				# 风险双线：全程双层干道，左稳健 / 右挑战
				counts.append(2)
			2:
				# 瓶颈：纺锤中间再收一次，形成「放→收→放→收」的资源抉择
				var w: int = mini(2 + mini(i, mid_layers - 1 - i), mid)
				if i == floori(float(mid_layers) / 2.0) and w > 2:
					w -= 1
				counts.append(w)
			_:
				# ★ 收放收：从 2 起步，逐层展到 mid，再逐层收回 2。
				#   单起点只面对 2 个入口（不是 3~4 个扇形炸开），到中段才铺开选择面。
				counts.append(mini(2 + mini(i, mid_layers - 1 - i), mid))
	counts.append(1)  # 唯一 Boss
	return {"counts": counts, "pattern": pattern}


## 按日规则生成拓扑。rule 为空时返回空布局。
func generate_for_day(day: int, rule: MapTopologyDayRule, rng: RandomNumberGenerator, rules: MapGenRules = null) -> MapLayoutDay:
	var day_layout := MapLayoutDay.new()
	if rule == null:
		push_warning("[MapTopologyGenerator] day=%d 没有拓扑规则" % day)
		return day_layout

	var layers: int = clampi(rule.resolve_layers(rng), 1, 8)
	if layers == 1:
		# 终局日：只放一个 BOSS，layer=0 同时作为 root
		var boss := MapLayoutNode.new()
		boss.node_type = MapNode.NodeType.BOSS
		boss.layer = 0
		boss.position = Vector2(X_CENTER, Y_START)
		boss.unlock_relics = rule.boss_unlock_relics.duplicate()
		day_layout.nodes.append(boss)
		return day_layout

	var layout := _build_route_counts(layers, rule, rng)
	var counts: Array[int] = layout["counts"]
	var pattern: int = int(layout["pattern"])

	var pool: Array[MapNode.NodeType] = rule.middle_pool.duplicate()
	if pool.is_empty() and rules != null:
		for t_variant in rules.max_per_type.keys():
			var t: int = int(t_variant)
			if t == MapNode.NodeType.START or t == MapNode.NodeType.BOSS:
				continue
			if int(rules.max_per_type[t_variant]) <= 0:
				continue
			pool.append(t as MapNode.NodeType)
	if pool.is_empty():
		pool = [
			MapNode.NodeType.NORMAL,
			MapNode.NodeType.ELITE,
			MapNode.NodeType.TREASURE,
			MapNode.NodeType.QUESTION,
		]

	var nodes: Array[MapLayoutNode] = []
	for layer in range(counts.size()):
		var count: int = counts[layer]
		for i in range(count):
			var ln := MapLayoutNode.new()
			ln.layer = layer
			ln.position = Vector2(
				X_CENTER + (float(i) - float(count - 1) * 0.5) * X_STRIDE,
				Y_START - float(layer) * Y_STRIDE
			)
			if layer == 0:
				ln.node_type = rule.start_node_type
			elif layer == counts.size() - 1:
				ln.node_type = MapNode.NodeType.BOSS
				ln.unlock_relics = rule.boss_unlock_relics.duplicate()
			else:
				ln.node_type = MapNode.NodeType.NORMAL
				ln.random_pool = pool.duplicate()
			nodes.append(ln)

	day_layout.nodes = nodes

	# ★ 先画稀疏路径网，再沿路径传播风格，最后按风格填类型。
	_connect_layers(day_layout, counts, rule, rng, pattern)
	var styles: Array[int] = _assign_branch_styles(nodes, counts, pattern, rng)

	if rule.has_recipe():
		_apply_recipe(day_layout, rule, rng, styles)

	# ★ 长斜线修正：把连出/连入长边的节点往对端中点挪，缩短视觉连线。
	_apply_display_offsets(day_layout, counts)
	return day_layout


# ============================================================
#  1. 稀疏路径网
# ============================================================

## 起点连全部首层、末层全部汇入 Boss；中间层走 _connect_sparse。
## 与旧版区别：旧版每个父固定连「正下 + 一个邻居」，边数爆炸；
## 新版先保证每个子有父、每个父有子，再按 seed 稀疏加换道边。
static func _connect_layers(
	day_layout: MapLayoutDay,
	counts: Array[int],
	rule: MapTopologyDayRule,
	rng: RandomNumberGenerator,
	pattern: int = 1
) -> void:
	if counts.size() < 2:
		return
	var nodes: Array[MapLayoutNode] = day_layout.nodes
	var offsets: Array[int] = []
	var acc: int = 0
	for c in counts:
		offsets.append(acc)
		acc += c

	# 唯一入口 → 首层（首层恒为 2，扇形只有两条短线，不再是 3~4 条长斜线）
	for j in range(counts[1]):
		nodes[0].connects_to.append(offsets[1] + j)

	# 中间层：稀疏保序连线（起点层→下一层、末层→Boss 都单独处理，别重复连）
	for layer in range(1, counts.size() - 2):
		_connect_sparse(
			nodes, offsets[layer], counts[layer],
			offsets[layer + 1], counts[layer + 1],
			rule, rng, pattern
		)

	# 末层 → Boss 全部汇聚。两层短图（Day3 魂栈→BOSS）起点已直连，别再重复。
	if counts.size() > 2:
		var boss_idx: int = offsets[counts.size() - 1]
		var prev_layer: int = counts.size() - 2
		for i in range(counts[prev_layer]):
			nodes[offsets[prev_layer] + i].connects_to.append(boss_idx)


## 相邻两层的稀疏连线。核心三步：
##   A. 每个子至少有一个父（按保序映射分配）；
##   B. 每个父至少有一个子（避免死路）；
##   C. 按 seed 给部分父补一条相邻换道边，且必须满足单调性 → 绝不交叉。
static func _connect_sparse(
	nodes: Array[MapLayoutNode],
	cur_start: int, cur_count: int,
	next_start: int, next_count: int,
	rule: MapTopologyDayRule,
	rng: RandomNumberGenerator,
	pattern: int
) -> void:
	# parents_of[j] = 第 j 个子的父节点列索引集合
	var parents_of: Array[Array] = []
	for j in range(next_count):
		parents_of.append([] as Array[int])

	# A. 每个子一个父，保序
	for j in range(next_count):
		var p: int = _map_index(j, next_count, cur_count)
		parents_of[j].append(p)

	# B. 每个父一个子
	for i in range(cur_count):
		var has_child: bool = false
		for j in range(next_count):
			if (parents_of[j] as Array[int]).has(i):
				has_child = true
				break
		if not has_child:
			var j: int = _map_index(i, cur_count, next_count)
			if not (parents_of[j] as Array[int]).has(i):
				(parents_of[j] as Array[int]).append(i)

	# 记录每个父的基础目标区间，供单调性检查
	var min_dst: Array[int] = []
	var max_dst: Array[int] = []
	for i in range(cur_count):
		min_dst.append(next_count)
		max_dst.append(-1)
	for j in range(next_count):
		for p in (parents_of[j] as Array[int]):
			min_dst[p] = mini(min_dst[p], j)
			max_dst[p] = maxi(max_dst[p], j)

	# C. 稀疏换道边。风险双线(3)主干更垂直，换道概率更低。
	var extra_prob: float = 0.50
	if pattern == 3:
		extra_prob = 0.28
	elif pattern == 2:
		extra_prob = 0.40
	# vary_links 在新骨架里作为"额外换道"的微调：关掉降一档，但保底仍有换道选择。
	if rule != null and not rule.vary_links:
		extra_prob *= 0.6
	for i in range(cur_count):
		if rng.randf() >= extra_prob:
			continue
		var base: int = _map_index(i, cur_count, next_count)
		var candidates: Array[int] = []
		if base > 0:
			candidates.append(base - 1)
		if base < next_count - 1:
			candidates.append(base + 1)
		while candidates.size() > 0:
			var pick: int = rng.randi() % candidates.size()
			var d: int = candidates[pick]
			candidates.remove_at(pick)
			# 单调性：前面的父最大目标 ≤ d ≤ 后面的父最小目标
			var lo: int = 0
			for k in range(i):
				lo = maxi(lo, max_dst[k])
			var hi: int = next_count - 1
			for k in range(i + 1, cur_count):
				hi = mini(hi, min_dst[k])
			if d >= lo and d <= hi and d != min_dst[i] and d != max_dst[i]:
				(parents_of[d] as Array[int]).append(i)
				min_dst[i] = mini(min_dst[i], d)
				max_dst[i] = maxi(max_dst[i], d)
				break

	# 写入 connects_to
	for j in range(next_count):
		for p in (parents_of[j] as Array[int]):
			var target: int = next_start + j
			var from_idx: int = cur_start + p
			if not nodes[from_idx].connects_to.has(target):
				nodes[from_idx].connects_to.append(target)


static func _map_index(index: int, from_count: int, to_count: int) -> int:
	if from_count <= 1:
		return clampi(index, 0, to_count - 1)
	if to_count <= 1:
		return 0
	return clampi(int(round(float(index) / float(from_count - 1) * float(to_count - 1))), 0, to_count - 1)


# ============================================================
#  1b. 长斜线视觉修正
# ============================================================

## 层内归一化横向位置 t（-1..1），与 MapConst.compute_layer_node_x 的 t 定义一致。
static func _norm_t(index: int, count: int) -> float:
	if count <= 1:
		return 0.0
	return float(index) / float(count - 1) * 2.0 - 1.0


## 检测长斜线并给节点加 display_offset_x：
##   对每个下层父节点，取它所有连入上层子节点中 t 偏离自己最远的那个；
##   若 |Δt| ≥ LONG_T（跨半层以上），说明这条线太长 → 把父节点往"最远子节点"方向挪，
##   挪到缩短长线的位置（最多吸附到子节点 t）。只对触发的节点偏移，其余保持对称。
##   ★ 用归一化 t 而非像素，局内 canvas 与编辑器预览共用同一结果。
static func _apply_display_offsets(day_layout: MapLayoutDay, counts: Array[int]) -> void:
	var nodes: Array[MapLayoutNode] = day_layout.nodes
	if counts.size() < 2:
		return
	var offsets: Array[int] = []
	var acc: int = 0
	for c in counts:
		offsets.append(acc)
		acc += c

	# 层节点的行内序号 → 归一化 t
	var t_of: Array[float] = []
	t_of.resize(nodes.size())
	for i in range(nodes.size()):
		var layer: int = nodes[i].layer
		var idx: int = i - offsets[layer]
		t_of[i] = _norm_t(idx, counts[layer])

	# ★ 阈值取 1.9：只有「跨整个层宽」的边才算长斜线。
	#   2节点层 col0↔col1 的 Δt=2.0（要挪）；3节点层相邻身位 Δt=1.0（正常菱形，不动）。
	const LONG_T: float = 1.9   # 只抓「跨整个层宽」的边：2节点层 col0↔col1 的 Δt=2.0；3节点层相邻身位 Δt=1.0 不动
	const MIN_GAP: float = 24.0 * 1.5

	# 每层自己的 base_x（与 MapConst.compute_layer_node_x 同公式），用于间距/边界检查
	var base_x_of: Array[float] = []
	base_x_of.resize(nodes.size())
	for i in range(nodes.size()):
		var count: int = counts[nodes[i].layer]
		base_x_of[i] = _layer_base_x(i - offsets[nodes[i].layer], count)

	# 反向索引：每个节点的父节点（下层连向它的那个节点）
	var parent_of: Array[int] = []
	parent_of.resize(nodes.size())
	for i in range(nodes.size()):
		parent_of[i] = -1
	for i in range(nodes.size()):
		for target in nodes[i].connects_to:
			if target >= 0 and target < nodes.size() and parent_of[target] == -1:
				parent_of[target] = i

	# 按层从低到高处理：父节点的偏移先算好，子节点才能对齐到父节点的最终 x
	for layer in range(1, counts.size() - 1):
		for i in range(offsets[layer], offsets[layer] + counts[layer]):
			var node: MapLayoutNode = nodes[i]
			if node.connects_to.is_empty():
				continue
			var min_child_t: float = 2.0
			var max_child_t: float = -2.0
			for target in node.connects_to:
				if target < 0 or target >= nodes.size():
					continue
				min_child_t = minf(min_child_t, t_of[target])
				max_child_t = maxf(max_child_t, t_of[target])
			var span: float = max_child_t - min_child_t
			# 只在「连向横跨整层的两个节点」这种长斜线情况下挪
			if span < LONG_T:
				continue
			var parent: int = parent_of[i]
			if parent < 0:
				continue
			# ★ 对齐到父节点的最终 x（不是子节点中点）：让纵向主链成一条直线，
			#   起点 → 中间战斗节点对齐，即使上层两节点不对称也正确。
			var parent_x: float = base_x_of[parent] + nodes[parent].display_offset_x
			node.display_offset_x = parent_x - base_x_of[i]

	# ★ 同层防重叠：按最终 x 排序，左推右收保证间距 ≥ MIN_GAP，且不越界。
	for layer in range(counts.size()):
		var items: Array = []
		for i in range(nodes.size()):
			if nodes[i].layer == layer:
				items.append([base_x_of[i] + nodes[i].display_offset_x, i])
		if items.size() < 2:
			continue
		items.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		for k in range(1, items.size()):
			var gap: float = float(items[k][0]) - float(items[k - 1][0])
			if gap < MIN_GAP:
				var push: float = MIN_GAP - gap
				nodes[int(items[k][1])].display_offset_x += push
				items[k][0] = float(items[k][0]) + push
		for k in range(items.size() - 2, -1, -1):
			var gap: float = float(items[k + 1][0]) - float(items[k][0])
			if gap < MIN_GAP:
				var push: float = MIN_GAP - gap
				nodes[int(items[k][1])].display_offset_x -= push
				items[k][0] = float(items[k][0]) - push


## 某层节点的基准 x（与 MapConst.compute_layer_node_x 完全同公式）
static func _layer_base_x(index: int, count: int) -> float:
	if count <= 1:
		return CANVAS_W_BASE * 0.5
	var t: float = float(index) / float(count - 1) * 2.0 - 1.0
	return CANVAS_W_BASE * 0.5 + t * _layer_half(count)

const CANVAS_W_BASE: float = 320.0

## 某层的半宽（与 MapConst.compute_layer_node_x 的 half 同公式）
static func _layer_half(count: int) -> float:
	if count <= 1:
		return 0.0
	var spread_ratio: float = 0.30 if count == 2 else (0.62 if count == 3 else 0.84)
	return minf(CANVAS_W_BASE * spread_ratio * 0.5, CANVAS_W_BASE * 0.5 - 24.0 * 2.0)


# ============================================================
#  2. 分支风格传播
# ============================================================

## 给首层每个入口分配风格，再沿连线逐层传播（多数票）。
## 风险双线(3)固定左稳健 / 右挑战；其它模式按 seed 打乱风格左右位置。
static func _assign_branch_styles(
	nodes: Array[MapLayoutNode],
	counts: Array[int],
	pattern: int,
	rng: RandomNumberGenerator
) -> Array[int]:
	var styles: Array[int] = []
	styles.resize(nodes.size())
	for i in range(styles.size()):
		styles[i] = STYLE_MIXED

	if counts.size() < 2:
		return styles
	var offsets: Array[int] = []
	var acc: int = 0
	for c in counts:
		offsets.append(acc)
		acc += c

	var first_layer: int = 1
	var first_count: int = counts[first_layer]
	if pattern == 3 and first_count >= 2:
		for j in range(first_count):
			styles[offsets[first_layer] + j] = STYLE_SAFE if j == 0 else STYLE_RISK
	else:
		var order: Array[int] = [STYLE_SAFE, STYLE_MIXED, STYLE_RISK]
		for i in range(order.size() - 1, 0, -1):
			var j: int = rng.randi() % (i + 1)
			var tmp: int = order[i]
			order[i] = order[j]
			order[j] = tmp
		for j in range(first_count):
			styles[offsets[first_layer] + j] = order[j % order.size()]

	# 沿边传播：每层节点取所有父的风格多数票
	for layer in range(first_layer + 1, counts.size() - 1):
		for i in range(counts[layer]):
			var idx: int = offsets[layer] + i
			var votes: Array[int] = [0, 0, 0]
			for p in range(offsets[layer - 1], offsets[layer]):
				if nodes[p].connects_to.has(idx):
					votes[styles[p]] += 1
			var best_s: int = STYLE_MIXED
			var best_v: int = -1
			for s in range(3):
				if votes[s] > best_v:
					best_v = votes[s]
					best_s = s
			styles[idx] = best_s
	return styles


static func _style_score(style: int, type: int) -> int:
	if type <= 0 or type >= STYLE_SCORES[0].size():
		return 0
	var row: Array = STYLE_SCORES[clampi(style, 0, 2)]
	return int(row[type])


# ============================================================
#  3. 按风格填类型（保留配方数量与位置倾向）
# ============================================================

## 把 (min,max) 当占比权重按槽位等比放大（最大余数法保证总数精确），
## 按位置倾向拼成类型池；每层取到一批类型后，再按各槽位的分支风格挑最匹配的类型。
static func _apply_recipe(
	day_layout: MapLayoutDay,
	rule: MapTopologyDayRule,
	rng: RandomNumberGenerator,
	styles: Array[int] = []
) -> void:
	var nodes: Array[MapLayoutNode] = day_layout.nodes

	var middle_indices: Array[int] = []
	for i in range(nodes.size()):
		var ln: MapLayoutNode = nodes[i]
		if ln.layer > 0 and ln.node_type != MapNode.NodeType.BOSS:
			middle_indices.append(i)
	var total: int = middle_indices.size()
	if total == 0:
		return

	var specs: Array = [
		[MapNode.NodeType.NORMAL, rule.quota_normal, rule.pos_normal],
		[MapNode.NodeType.ELITE, rule.quota_elite, rule.pos_elite],
		[MapNode.NodeType.TREASURE, rule.quota_treasure, rule.pos_treasure],
		[MapNode.NodeType.FORGE, rule.quota_forge, rule.pos_forge],
		[MapNode.NodeType.CHAPEL, rule.quota_chapel, rule.pos_chapel],
		[MapNode.NodeType.QUESTION, rule.quota_question, rule.pos_question],
	]
	var weight_sum: float = 0.0
	for spec in specs:
		var q: Vector2i = spec[1]
		weight_sum += float(maxi(q.x, 0) + maxi(q.y, 0)) * 0.5
	var filler: int = int(rule.fill_type)

	# 最大余数法分配各类型数量
	var counts_by_type: Dictionary = {}
	var remainders: Array = []
	var allocated: int = 0
	for spec in specs:
		var t: int = int(spec[0])
		var q: Vector2i = spec[1]
		var w: float = float(maxi(q.x, 0) + maxi(q.y, 0)) * 0.5
		if weight_sum <= 0.0:
			counts_by_type[t] = 0
			continue
		var exact: float = float(total) * w / weight_sum
		var base: int = int(floor(exact))
		counts_by_type[t] = base
		allocated += base
		remainders.append([t, exact - float(base)])
	remainders.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	var idx: int = 0
	while allocated < total and idx < remainders.size():
		var t: int = int(remainders[idx][0])
		counts_by_type[t] = int(counts_by_type[t]) + 1
		allocated += 1
		idx += 1

	# ★ 问号保底：配方给问号上限 >0，但收放收让槽位变少时最大余数法可能把它挤成 0。
	#   从占比最多的类型借 1 个回来，保证当天有探索点（问号不相邻由下游再处理）。
	if rule.quota_question.y > 0 and int(counts_by_type.get(MapNode.NodeType.QUESTION, 0)) == 0 and total >= 3:
		var donor: int = MapNode.NodeType.NORMAL
		var donor_count: int = -1
		for spec in specs:
			var t: int = int(spec[0])
			if t == MapNode.NodeType.QUESTION:
				continue
			var c: int = int(counts_by_type.get(t, 0))
			if c > donor_count:
				donor_count = c
				donor = t
		if donor_count > 0:
			counts_by_type[donor] = donor_count - 1
			counts_by_type[MapNode.NodeType.QUESTION] = 1

	# 四段类型袋（位置倾向），段内洗牌
	var buckets: Array[Array] = []
	for seg in range(4):
		buckets.append([] as Array[int])
	for spec in specs:
		var t: int = int(spec[0])
		var pos: int = clampi(int(spec[2]), 0, 3)
		var cnt: int = int(counts_by_type.get(t, 0))
		for k in range(cnt):
			(buckets[pos] as Array[int]).append(t)
	for bucket in buckets:
		var arr: Array[int] = bucket
		for i in range(arr.size() - 1, 0, -1):
			var j: int = rng.randi() % (i + 1)
			var tmp: int = arr[i]
			arr[i] = arr[j]
			arr[j] = tmp

	# 中间节点按层分组
	var by_layer: Dictionary = {}
	for k in range(total):
		var ln: MapLayoutNode = nodes[middle_indices[k]]
		if not by_layer.has(ln.layer):
			var new_arr: Array[int] = []
			by_layer[ln.layer] = new_arr
		(by_layer[ln.layer] as Array[int]).append(k)
	var layer_keys: Array = by_layer.keys()
	layer_keys.sort()

	# 合并类型池：靠前段在前 → 前层先取，靠后段在后 → 后层取到精英
	var pool: Array[int] = []
	for bucket in buckets:
		for t in (bucket as Array[int]):
			pool.append(t)

	var assigned: Array[int] = []
	assigned.resize(total)
	var pool_idx: int = 0
	for lk in layer_keys:
		var slots: Array[int] = by_layer[lk] as Array[int]
		var row: Array[int] = []
		for si in range(slots.size()):
			if pool_idx < pool.size():
				row.append(pool[pool_idx])
				pool_idx += 1
			else:
				row.append(filler)

		# ★ 分支风格分化：同层里，稳健槽位优先拿补给，挑战槽位优先拿精英/问号。
		#   只改变"谁拿哪个"，不改变本层拿到的类型集合 → 配方总数不受影响。
		var remaining: Array[int] = row.duplicate()
		for si in range(slots.size()):
			var node_index: int = middle_indices[slots[si]]
			var style: int = STYLE_MIXED
			if styles.size() > node_index:
				style = styles[node_index]
			var best_pos: int = 0
			var best_score: int = -1
			for ri in range(remaining.size()):
				var t: int = int(remaining[ri])
				var sc: int = _style_score(style, t)
				if sc > best_score or (sc == best_score and rng.randf() < 0.5):
					best_score = sc
					best_pos = ri
			assigned[slots[si]] = remaining[best_pos]
			remaining.remove_at(best_pos)

	# 每层至少 1 个非普通：从"非普通最多"的层借一个换进来
	var normal_type: int = MapNode.NodeType.NORMAL
	for lk in layer_keys:
		var slots: Array[int] = by_layer[lk] as Array[int]
		var special_slot: int = -1
		var normal_slot: int = -1
		for s in slots:
			if int(assigned[s]) != normal_type and special_slot < 0:
				special_slot = s
			elif int(assigned[s]) == normal_type and normal_slot < 0:
				normal_slot = s
		if special_slot >= 0 or normal_slot < 0:
			continue
		for donor_lk in layer_keys:
			if donor_lk == lk:
				continue
			var donor_slots: Array[int] = by_layer[donor_lk] as Array[int]
			var donor_special: Array[int] = []
			for s in donor_slots:
				if int(assigned[s]) != normal_type:
					donor_special.append(s)
			if donor_special.size() >= 2:
				var give: int = donor_special[rng.randi() % donor_special.size()]
				var tmp: int = assigned[normal_slot]
				assigned[normal_slot] = assigned[give]
				assigned[give] = tmp
				break

	for k in range(total):
		var ln: MapLayoutNode = nodes[middle_indices[k]]
		ln.node_type = assigned[k] as MapNode.NodeType
		ln.random_pool = []
