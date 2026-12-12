class_name MapConst
extends RefCounted

# ============================================================
#  基础尺寸
# ============================================================

const CELL_SIZE : int = 16
const DEFAULT_MAP_SIZE : Vector2i = Vector2i(20, 15)


# ============================================================
#  高亮 / 预览颜色
# ============================================================
const HIGHLIGHT_MOVE : Color = Color(0.6, 0.6, 0.6, 0.5)
const HIGHLIGHT_ATTACK : Color = Color(0.8, 0.2, 0.2, 0.5)
const HIGHLIGHT_HEAL : Color = Color(0.2, 0.5, 0.8, 0.5)
const HIGHLIGHT_ENEMY_HEAL : Color = Color(0.2, 0.5, 0.4, 0.5)
const HIGHLIGHT_SPAWN : Color = Color(0.2, 0.6, 1.0, 0.4)
const HIGHLIGHT_BATTLE_START : Color = Color(0.7, 0.3, 0.9, 0.5)
const HIGHLIGHT_EVENT : Color = Color(0.3, 0.6, 1.0, 0.5)
const HIGHLIGHT_HP_HEAL : Color = Color(0.0, 1.0, 0.0, 0.5)
const HIGHLIGHT_HP_DAMAGE : Color = Color(1.0, 0.0, 0.0, 0.5)
const HIGHLIGHT_OBJECTIVE : Color = Color(1.0, 0.78, 0.2, 0.6)


# ============================================================
#  地图节点 / 连线颜色
# ============================================================
## ★ 连线配色（杀戮尖塔式）：通往下一个可进入节点=橙色、其余未经过=白色、经过=灰色。
const MAP_LINE_COLOR : Color = Color.WHITE          # 未经过：白色
const MAP_LINE_PASSED_COLOR : Color = Color("8a8a8aff")  # 经过：灰色
## ★ 可进入节点的描边 / 通往它的连线共用同一橙色（唯一来源，避免两处硬编码）
const MAP_AVAILABLE_COLOR : Color = Color(1.0, 0.6, 0.2, 1.0)
const MAP_LINE_WIDTH : float = 1
## ★ 连线样式：1px 实线（无虚线、无抗锯齿半透明边缘）+ 略微弧度（二次贝塞尔控制点偏移）。
## ★ 弧度：控制点相对中点的垂直偏移（像素），作为「单侧最大弧度」。
##   方向由线的水平位置决定：左侧外凸取负、右侧外凸取正、中线接近 0 —— 整组路线呈圆拱扇形，
##   而不是所有线朝同一侧弯。二次贝塞尔中点实际偏移≈curve/2。
const MAP_LINE_CURVE : float = 3.0

## 按线的水平位置算有符号弧度：以 layout_width 中线为轴，左侧向左凸、右侧向右凸。
## 返回值的符号对应 MapDashedLine 的 perp 方向（对从下往上的线，正=向右、负=向左）。
static func compute_line_curve(from_pos: Vector2, to_pos: Vector2, layout_width: float) -> float:
	if layout_width <= 0.0:
		return 0.0
	var center_x: float = layout_width * 0.5
	var half: float = maxf(layout_width * 0.5, 1.0)
	var mid_x: float = (from_pos.x + to_pos.x) * 0.5
	# 归一化后乘放大系数：地图列集中在中线附近（最边缘线中点距中线≈48~72px，
	# offset 仅 0.3~0.45），直接乘会太弱看不出圆拱，×2.2 让典型边缘线接近满幅。
	var offset: float = clampf((mid_x - center_x) / half, -1.0, 1.0) * 2.2
	return MAP_LINE_CURVE * clampf(offset, -1.0, 1.0)
const MAP_NODE_VISITED : Color = Color(0.75, 0.75, 0.75)
const MAP_NODE_UNAVAILABLE : Color = Color(0.85, 0.85, 0.85)
const MAP_NODE_AVAILABLE : Color = Color.WHITE


# ============================================================
#  地图节点按钮尺寸 / 字号
# ============================================================
# ★ 修改为 32x32 尺寸
const MAP_NODE_SIZE : Vector2 = Vector2(24, 24)
const MAP_NODE_FONT_SIZE : int = 7


# ============================================================
#  地图节点图片路径
# ============================================================
const MAP_NODE_ICON_DIR : String = "res://content/images/ui/mapicon/"


# ============================================================
#  战斗动画时长
# ============================================================
const PERFORMANCE_DURATION : float = 0.5
const STEP_DURATION_PLAYER : float = 0.15
const STEP_DURATION_AI : float = 0.12

## 受击闪光时长（只覆盖动画前段，后续只有位移）
const HIT_FLASH_DURATION : float = 0.08

## 受击位移总时长（必须 > HIT_FLASH_DURATION）
const HIT_OFFSET_DURATION : float = 0.25

## 受击位移距离（像素）
const HIT_OFFSET_DISTANCE : float = 5.0

const DAMAGE_POPUP_DURATION : float = 0.5
const DAMAGE_POPUP_SIZE : Vector2 = Vector2(50, 25)
const DAMAGE_FONT_SIZE : int = 12


# ============================================================
#  敌人 AI 评分权重
# ============================================================
const AI_HP_LOW_THRESHOLD : float = 0.4
const AI_SCORE_KILL_BONUS : int = 50
const AI_SCORE_NO_COUNTER_BONUS : int = 30
const AI_SCORE_DEATH_PENALTY : int = -100
const AI_SCORE_ALLY_NEAR_BONUS : int = 5
const AI_SCORE_DIST_PLAYER_WEIGHT : float = 0.5
const AI_SCORE_DIST_ENEMY_WEIGHT : float = 2.0
const AI_SCORE_TERRAIN_DEF_WEIGHT : float = 2.0


# ============================================================
#  节点类型显示名（全项目唯一来源）
# ============================================================
static func get_node_display_name(node_type: int) -> String:
	match node_type:
		MapNode.NodeType.NORMAL:   return "普通"
		MapNode.NodeType.ELITE:    return "精英"
		MapNode.NodeType.BOSS:     return "首领"
		MapNode.NodeType.FORGE:    return "魂栈"
		MapNode.NodeType.TREASURE: return "宝箱"
		MapNode.NodeType.CHAPEL:   return "英灵殿"
		MapNode.NodeType.QUESTION: return "未知"
	return "?"


# ============================================================
#  节点图片资源加载
# ============================================================
static func get_node_texture(node_type: int, hidden_type: int = -1) -> Texture2D:
	var real_type = node_type
	# 如果是问号节点且已经探明，用探明后的真实类型
	if node_type == MapNode.NodeType.QUESTION and hidden_type != -1:
		real_type = hidden_type

	# 这里根据你的美术资源命名进行对应，后续新增只需改这里
	var icon_name := ""
	match real_type:
		MapNode.NodeType.START:    icon_name = "mapscene_node_001.png" # 起点（已走过，灰描边）
		MapNode.NodeType.NORMAL:   icon_name = "mapscene_node_002.png" # 普通战斗
		MapNode.NodeType.ELITE:    icon_name = "mapscene_node_003.png" # 精英
		MapNode.NodeType.BOSS:     icon_name = "mapscene_node_004.png" # 首领
		MapNode.NodeType.FORGE:    icon_name = "mapscene_node_005.png" # 魂栈
		MapNode.NodeType.TREASURE: icon_name = "mapscene_node_006.png" # 宝箱
		MapNode.NodeType.CHAPEL:   icon_name = "mapscene_node_007.png" # 英灵殿
		MapNode.NodeType.QUESTION: icon_name = "mapscene_node_008.png" # 未知问号

	var full_path = MAP_NODE_ICON_DIR + icon_name
	if ResourceLoader.exists(full_path):
		return load(full_path)
	return null


# ============================================================
#  阵营定义（供编辑器下拉框使用）
# ============================================================
enum Faction {
	KINGDOM,
	PIRATE,
	DRAGON,
	NEUTRAL
}

const FACTION_CN = {
	Faction.KINGDOM: "王国",
	Faction.PIRATE: "海盗",
	Faction.DRAGON: "龙族",
	Faction.NEUTRAL: "中立"
}

static func get_faction_cn(f: int) -> String:
	return FACTION_CN.get(f, "未知")


# ============================================================
#  节点排列（局内 MapScene 的菱形对称布局）
# ============================================================

## ★ 固定列网格（参考杀戮尖塔）：所有层共用同一组横向列，不再"节点越多铺得越开"。
##   旧版 spread 随节点数变（2层 0.30 / 3层 0.62）→ 3 节点层最左被甩到 x=61，
##   而它上下层最左在 x=112，形成菱形/纺锤。现在层内 t 仍按 -1..+1 均分，
##   只要 spread 统一，2 节点的 (±1) 与 3 节点的端点 (±1) 就落在完全相同的两列，
##   于是最左/最右列天然贯穿全图，只剩中间层多一个中列。配合个体抖动即可"几乎对齐"。
const MAP_LAYER_SPREAD_RATIO : float = 0.30   # half = canvas * 0.15（默认 canvas=320 → half=48，三列 112/160/208）

static func compute_layer_node_x(index: int, count: int, canvas_width: float, node_width: float) -> float:
	var center_x : float = canvas_width * 0.5
	if count <= 1:
		return center_x
	var side_guard : float = node_width * 2.0
	var half : float = minf(canvas_width * MAP_LAYER_SPREAD_RATIO * 0.5, canvas_width * 0.5 - side_guard)
	var t : float = float(index) / float(count - 1) * 2.0 - 1.0  # -1..+1
	return center_x + t * half


## ★ v6.56：层内节点的纵向 y 坐标（局内与编辑器共用）。layer 越大越靠上。
static func compute_layer_node_y(layer: int, max_layer: int, top_offset: float, layer_height: float) -> float:
	return top_offset + (max_layer - layer + 0.5) * layer_height
