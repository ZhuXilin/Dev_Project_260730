@tool
extends Node2D
class_name MapDashedLine

## 节点间连线（自绘）：沿二次贝塞尔曲线铺像素方块。
## 控制点 = 中点 + 垂直偏移 curve，画出来是略微带弧度的弧线。
## ★ 像素风格：每 ~1px 密集采样并取整到整数像素网格，逐点画实心方块。
##   相邻方块重叠 → 线连续不断；取整坐标 → 斜线/曲线呈阶梯锯齿（Bresenham 风）。
##   纯色无抗锯齿：不画虚线，也不产生半透明边缘像素。

var from_pos: Vector2 = Vector2.ZERO
var to_pos: Vector2 = Vector2.ZERO
var line_color: Color = Color.WHITE
var line_width: float = 1.0
## 弧度：控制点相对中点的垂直偏移（像素）。0 = 直线。
var curve: float = 3.0


func setup(p_from: Vector2, p_to: Vector2, p_color: Color = Color.WHITE, p_width: float = 1.0) -> void:
	from_pos = p_from
	to_pos = p_to
	line_color = p_color
	line_width = p_width
	queue_redraw()


func set_color(p_color: Color) -> void:
	if line_color == p_color:
		return
	line_color = p_color
	queue_redraw()


## 二次贝塞尔取点：B(t) = (1-t)²·P0 + 2(1-t)t·P1 + t²·P2
static func bezier_point(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var u: float = 1.0 - t
	return u * u * p0 + 2.0 * u * t * p1 + t * t * p2


## ★ 像素风格：坐标吸附到整数像素网格，避免亚像素采样产生"太完美"的平滑斜线
static func _snap_pixel(p: Vector2) -> Vector2:
	return Vector2(roundf(p.x), roundf(p.y))


func _draw() -> void:
	var delta: Vector2 = to_pos - from_pos
	var total: float = delta.length()
	if total < 1.0:
		return
	var dir: Vector2 = delta / total
	# 垂直方向（统一朝一侧偏，弧度方向一致，避免乱）
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var ctrl: Vector2 = (from_pos + to_pos) * 0.5 + perp * curve

	# ★ 像素风铺点：每 ~1px 密集采样贝塞尔曲线并取整到整数网格。
	#   steps 取总长（至少 2），保证任意相邻采样点间距 ≤1px；
	#   每个点画一个 line_width×line_width 的实心方块，方块必然相互重叠 → 线连续不断。
	# 弧长略大于直线距离，×1.5 加密采样，保证取整后相邻方块无缝
	var steps: int = maxi(2, int(ceil(total * 1.5)))
	# 方块边长取整（奇数宽度中心落在整数像素更稳）
	var size: float = maxf(1.0, floorf(line_width))
	var half: float = floorf(size * 0.5)
	for i in range(steps + 1):
		var p: Vector2 = _snap_pixel(bezier_point(from_pos, ctrl, to_pos, float(i) / float(steps)))
		# 左上角对齐整数像素：fill=true 铺纯色方块，无抗锯齿、无半透明边缘
		draw_rect(Rect2(p.x - half, p.y - half, size, size), line_color, true)
