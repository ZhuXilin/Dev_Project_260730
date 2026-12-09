@tool
extends Node2D
class_name MapDashedLine

## 杀戮尖塔式柔和虚线曲线（自绘）：Godot 4.7 的 Line2D 无内置 dashed 属性，
## 故用 draw_line 按「实线段 / 间隔」交替绘制。
## 曲线用二次贝塞尔：控制点 = 中点 + 垂直偏移 curve，画出来是略微带弧度的弧线。

var from_pos: Vector2 = Vector2.ZERO
var to_pos: Vector2 = Vector2.ZERO
var line_color: Color = Color.WHITE
var line_width: float = 2.0
var dash_on: float = 3.0
var dash_off: float = 5.0
## 弧度：控制点相对中点的垂直偏移（像素）。0 = 直线。
var curve: float = 3.0


func setup(p_from: Vector2, p_to: Vector2, p_color: Color = Color.WHITE, p_width: float = 2.0) -> void:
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


func _draw() -> void:
	var delta: Vector2 = to_pos - from_pos
	var total: float = delta.length()
	if total < 1.0:
		return
	var dir: Vector2 = delta / total
	# 垂直方向（统一朝一侧偏，弧度方向一致，避免乱）
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var ctrl: Vector2 = (from_pos + to_pos) * 0.5 + perp * curve

	# 按弧长采样：段数随线长增加，保证曲线平滑
	var steps: int = clampi(int(total / 3.0), 8, 48)
	var points: PackedVector2Array = PackedVector2Array()
	points.append(from_pos)
	for i in range(1, steps):
		points.append(bezier_point(from_pos, ctrl, to_pos, float(i) / float(steps)))
	points.append(to_pos)

	# 沿曲线累计弧长，按 dash_on/off 交替画短线段
	var period: float = maxf(0.1, dash_on + dash_off)
	var walked: float = 0.0
	for k in range(points.size() - 1):
		var a: Vector2 = points[k]
		var b: Vector2 = points[k + 1]
		var seg_len: float = a.distance_to(b)
		if seg_len < 0.001:
			continue
		var seg_start: float = walked
		var seg_end: float = walked + seg_len
		# 遍历这个采样段覆盖的所有 dash 周期
		var cyc: int = int(floor(seg_start / period))
		while float(cyc) * period < seg_end:
			var dash_start: float = float(cyc) * period
			var dash_end: float = dash_start + dash_on
			var lo: float = maxf(seg_start, dash_start)
			var hi: float = minf(seg_end, dash_end)
			if hi > lo:
				var t0: float = (lo - seg_start) / seg_len
				var t1: float = (hi - seg_start) / seg_len
				draw_line(a.lerp(b, t0), a.lerp(b, t1), line_color, line_width, true)
			cyc += 1
		walked = seg_end
