class_name AreaCells
extends RefCounted

## ★ v7.26：范围格计算工具（独立模块，放 combat/ 供各 Manager 共享）。
##   从 CombatManager.get_area_cells 抽离的纯几何逻辑，无副作用、无外部依赖。
##   CombatManager.get_area_cells 保留为转发壳，兼容 DragMoveController 等外部调用。
##
##   范围口径：
##   · 5 = 十字（中心 + 上下左右）
##   · 9 = 九宫格 3×3（含中心）
##   · 3 = 直线（从 from_cell 指向 center 的方向，中心 + 沿线后 2 格）
##   · 其它 = 仅中心格


const LINE_DEFAULT_FROM : Vector2i = Vector2i(-999, -999)


static func get_cells(center: Vector2i, area: int, from_cell: Vector2i = LINE_DEFAULT_FROM) -> Array[Vector2i]:
	var out : Array[Vector2i] = []
	if area == 5:
		out = [center, center + Vector2i(1,0), center + Vector2i(-1,0),
			center + Vector2i(0,1), center + Vector2i(0,-1)]
	elif area == 9:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				out.append(center + Vector2i(dx, dy))
	elif area == 3:
		# 直线：从攻击者指向目标的方向，目标格 + 沿线后2格
		var dir : Vector2i = center - from_cell
		if absi(dir.x) >= absi(dir.y):
			dir = Vector2i(signi(dir.x), 0)
		else:
			dir = Vector2i(0, signi(dir.y))
		if dir == Vector2i.ZERO:
			return [center]
		for i in range(3):
			out.append(center + dir * i)
	else:
		out = [center]
	return out
