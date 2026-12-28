extends RefCounted

# All symbols use the same local origin at the centre of the icon.
static func arrow(canvas: CanvasItem, at: Vector2, direction: int, color: Color, scale: float = 1.0) -> void:
	var shape := PackedVector2Array()
	for p in [Vector2(-12,-4),Vector2(1,-4),Vector2(1,-10),Vector2(13,0),
			Vector2(1,10),Vector2(1,4),Vector2(-12,4)]:
		shape.append(at + p * Vector2(direction, 1) * scale)
	canvas.draw_colored_polygon(shape, color)
	shape.append(shape[0])
	canvas.draw_polyline(shape, color, 1.0, true)

static func lamp(canvas: CanvasItem, at: Vector2, high: bool, color: Color) -> void:
	canvas.draw_arc(at + Vector2(3,0), 8, -PI/2, PI/2, 18, color, 2, true)
	canvas.draw_polyline(PackedVector2Array([
		at + Vector2(3,-8), at + Vector2(0,-8), at + Vector2(-1,0),
		at + Vector2(0,8), at + Vector2(3,8)]), color, 2, true)
	for y in [-5,0,5]:
		canvas.draw_line(at + Vector2(-13,y + (0 if high else 4)), at + Vector2(-4,y), color, 2, true)

static func hazard(canvas: CanvasItem, at: Vector2, color: Color) -> void:
	for s in [1.0, 0.46]:
		canvas.draw_polyline(PackedVector2Array([
			at + Vector2(0,-14) * s, at + Vector2(15,12) * s,
			at + Vector2(-15,12) * s, at + Vector2(0,-14) * s]), color, 2.4, true)

static func wiper(canvas: CanvasItem, at: Vector2, color: Color) -> void:
	var pivot := at + Vector2(0,11)
	for radius in [7, 22]:
		canvas.draw_arc(pivot, radius, -PI/2 - 0.76, -PI/2 + 0.76, 20, color, 2, true)
	for side in [-1,1]:
		var dir := Vector2.UP.rotated(side * 0.76)
		canvas.draw_line(pivot + dir * 7, pivot + dir * 22, color, 2, true)
	canvas.draw_line(pivot, pivot + Vector2(7,-17), color, 2.5, true)
	canvas.draw_circle(pivot, 2.5, color, true, -1, true)
