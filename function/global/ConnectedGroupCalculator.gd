class_name ConnectedGroupCalculator
extends RefCounted

# ============================================================
#  ConnectedGroupCalculator — 防具连通组计算
#  ★ v8.x：Build 无队伍级效果 —— 连通组只用于装备界面的连通高亮/悬停装饰，
#    不再产出任何战斗数值（原 evaluate_groups 的攻击/防御/HP%/护盾/魂火奖励已移除）。
# ============================================================

## 一个"格位"= (unit_index, row)
class Cell:
	var unit_index: int
	var row: int
	func _init(u: int, r: int):
		unit_index = u
		row = r
	func key() -> String:
		return "%d_%d" % [unit_index, row]


## 一个"连通组"
class Group:
	var cells: Array = []          # Array[Cell]
	var items: Array = []          # Array[ItemInstance]
	var unit_indices: Dictionary = {}
	var has_double_arrow: bool = false
	var edge_count: int = 0

	func size() -> int: return cells.size()
	func unit_count() -> int: return unit_indices.size()


## 主入口
static func compute_groups(slots: Array) -> Array:
	var nodes : Dictionary = {}    # cell_key -> Cell
	var items : Dictionary = {}    # cell_key -> ItemInstance
	for u in range(slots.size()):
		for r in range(slots[u].size()):
			var inst = slots[u][r]
			if inst == null: continue
			if inst.direction == Direction.Value.NONE: continue
			var c := Cell.new(u, r)
			nodes[c.key()] = c
			items[c.key()] = inst

	var parent : Dictionary = {}
	for k in nodes:
		parent[k] = k

	# 检查每对相邻格是否连通
	for u in range(slots.size()):
		for r in range(slots[u].size()):
			var key_a : String = "%d_%d" % [u, r]
			if not nodes.has(key_a): continue
			var a_inst : ItemInstance = items[key_a]

			# 单位内：A 向下连 → A 下方槽（r+1）
			if r + 1 < slots[u].size():
				var key_b : String = "%d_%d" % [u, r + 1]
				if nodes.has(key_b):
					var b_inst : ItemInstance = items[key_b]
					if _linked_vertical(a_inst.direction, b_inst.direction):
						_union(parent, key_a, key_b)

			# 跨单位向右：A 的"右/斜线"→ U+1 的 r 行 / r±1 行
			if u + 1 < slots.size():
				# 对齐：RIGHT ↔ LEFT
				if r < slots[u + 1].size():
					var key_r : String = "%d_%d" % [u + 1, r]
					if nodes.has(key_r):
						var b_inst2 : ItemInstance = items[key_r]
						if _linked_horizontal(a_inst.direction, b_inst2.direction):
							_union(parent, key_a, key_r)
				# 斜线：A 的 DIAG_NE_SW → U+1 的 r-1（右上）
				if r - 1 >= 0 and r - 1 < slots[u + 1].size():
					var key_d1 : String = "%d_%d" % [u + 1, r - 1]
					if nodes.has(key_d1):
						var b_inst3 : ItemInstance = items[key_d1]
						if _linked_diag_ur(a_inst.direction, b_inst3.direction):
							_union(parent, key_a, key_d1)
				# 斜线：A 的 DIAG_NW_SE → U+1 的 r+1（右下）
				if r + 1 < slots[u + 1].size():
					var key_d2 : String = "%d_%d" % [u + 1, r + 1]
					if nodes.has(key_d2):
						var b_inst4 : ItemInstance = items[key_d2]
						if _linked_diag_dr(a_inst.direction, b_inst4.direction):
							_union(parent, key_a, key_d2)

	# 按 root 分组
	var groups_map : Dictionary = {}
	for k in nodes:
		var root = _find(parent, k)
		if not groups_map.has(root):
			groups_map[root] = []
		groups_map[root].append(k)

	var groups : Array = []
	for root in groups_map:
		var cell_keys : Array = groups_map[root]
		if cell_keys.size() < 2: continue
		var g := Group.new()
		for ck in cell_keys:
			g.cells.append(nodes[ck])
			g.items.append(items[ck])
			g.unit_indices[nodes[ck].unit_index] = true
			var inst2 : ItemInstance = items[ck]
			if inst2.is_double_arrow():
				g.has_double_arrow = true
		g.edge_count = cell_keys.size() - 1   # 树状结构，边数 = 节点数 - 1
		groups.append(g)

	return groups


# ============================================================
#  连通判定
# ============================================================
static func _linked_vertical(a_dir: int, b_dir: int) -> bool:
	# A 有 DOWN 或 VERTICAL 且 B 有 UP 或 VERTICAL
	var a_down : bool = (a_dir == Direction.Value.DOWN or a_dir == Direction.Value.VERTICAL)
	var b_up : bool = (b_dir == Direction.Value.UP or b_dir == Direction.Value.VERTICAL)
	return a_down and b_up


static func _linked_horizontal(a_dir: int, b_dir: int) -> bool:
	# A 有 RIGHT 或 HORIZONTAL 且 B 有 LEFT 或 HORIZONTAL
	var a_right : bool = (a_dir == Direction.Value.RIGHT or a_dir == Direction.Value.HORIZONTAL)
	var b_left : bool = (b_dir == Direction.Value.LEFT or b_dir == Direction.Value.HORIZONTAL)
	return a_right and b_left


static func _linked_diag_ur(a_dir: int, b_dir: int) -> bool:
	# ★ 修复：A 的右上(◥) 与 B 的左下(◣) 对接，两者属于同一种方向枚举 DIAG_NE_SW
	return a_dir == Direction.Value.DIAG_NE_SW and b_dir == Direction.Value.DIAG_NE_SW


static func _linked_diag_dr(a_dir: int, b_dir: int) -> bool:
	# ★ 修复：A 的右下(◢) 与 B 的左上(◤) 对接，两者属于同一种方向枚举 DIAG_NW_SE
	return a_dir == Direction.Value.DIAG_NW_SE and b_dir == Direction.Value.DIAG_NW_SE


# ============================================================
#  并查集
# ============================================================
static func _find(parent: Dictionary, k: String) -> String:
	if parent[k] == k: return k
	parent[k] = _find(parent, parent[k])
	return parent[k]


static func _union(parent: Dictionary, a: String, b: String):
	var ra : String = _find(parent, a)
	var rb : String = _find(parent, b)
	if ra != rb:
		parent[ra] = rb
