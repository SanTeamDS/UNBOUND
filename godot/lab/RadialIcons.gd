extends RefCounted

const Symbols := preload("res://lab/hud/Symbols.gd")
const WIDTH := 2.5

# Local x,y pairs keep the paths independent of the caller's draw transform.
static func _path(canvas: Control, p: Vector2, ink: Color, xy: Array, width := WIDTH) -> void:
	var points := PackedVector2Array()
	for i in range(0, xy.size(), 2):
		points.append(p + Vector2(xy[i], xy[i + 1]))
	canvas.draw_polyline(points, ink, width, true)

static func _ring(canvas: Control, p: Vector2, ink: Color, radius: float) -> void:
	canvas.draw_circle(p, radius, ink, false, WIDTH, true)

static func _car(canvas: Control, p: Vector2, ink: Color) -> void:
	_path(canvas, p, ink, [-13,7, -13,0, -9,-9, 9,-9, 13,0, 13,7, -13,7])
	_path(canvas, p, ink, [-12,-1, 12,-1])
	for side in [-1, 1]:
		canvas.draw_circle(p + Vector2(8 * side, 3), 1.8, ink, true, -1, true)
		_path(canvas, p, ink, [10 * side,7, 10 * side,11], 4.0)

static func paint(canvas: Control, key: String, p: Vector2, ink: Color, paper: Color) -> void:
	match key:
		"drive":
			_ring(canvas, p, ink, 14)
			_path(canvas, p, ink, [-13,-3, -5,-3, 0,1, 5,-3, 13,-3], 3.5)
			_path(canvas, p, ink, [0,1, 0,14], 4.0)
			canvas.draw_circle(p, 5, ink, true, -1, true)
			canvas.draw_circle(p, 2, paper, true, -1, true)
		"camera":
			_path(canvas, p, ink, [-14,10, -14,-7, -7,-7, -4,-11, 4,-11, 7,-7, 14,-7, 14,10, -14,10])
			_ring(canvas, p + Vector2.DOWN, ink, 5.5)
		"lights":
			Symbols.lamp(canvas, p, false, ink)
		"wipers":
			Symbols.wiper(canvas, p, ink)
		"vehicle":
			_car(canvas, p, ink)
		"weather", "rain":
			if key == "weather":
				_ring(canvas, p + Vector2(-6,-6), ink, 6)
				for i in range(4):
					var ray := Vector2.LEFT.rotated(i * PI / 4)
					canvas.draw_line(p + Vector2(-6,-6) + ray * 8, p + Vector2(-6,-6) + ray * 10, ink, WIDTH, true)
			var q := p + Vector2(0, 5 if key == "weather" else -3)
			for offset in [Vector2(-7,1), Vector2(2,-2), Vector2(9,1)]:
				var radius := 8 if offset.y < 0 else 6
				canvas.draw_circle(q + offset, radius, ink, true, -1, true)
			_path(canvas, q, ink, [-7,4, 9,4], 6)
			if key == "rain":
				for x in [-8, 0, 8]:
					_path(canvas, p, ink, [x+1,7, x-2,14])
		"telemetry":
			_path(canvas, p, ink, [-16,2, -9,2, -4,-11, 3,12, 8,-3, 11,2, 16,2], 3)
		"navigation":
			_path(canvas, p, ink, [-12,13, 0,-14, 12,13, 0,7, -12,13])
		"stats":
			for x in [-10, 0, 10]:
				var y := -13 if x == 0 else (-6 if x < 0 else 1)
				_path(canvas, p, ink, [x,12, x,y], 6)
		"favorites", "star":
			var star := PackedVector2Array()
			for i in range(10):
				star.append(p + Vector2.UP.rotated(i * TAU / 10) * (15 if i % 2 == 0 else 7))
			if key == "favorites":
				canvas.draw_colored_polygon(star, ink)
			star.append(star[0])
			canvas.draw_polyline(star, ink, WIDTH, true)
		"time":
			_ring(canvas, p, ink, 14)
			_path(canvas, p, ink, [0,-9, 0,0, 7,4])
		"hud":
			canvas.draw_rect(Rect2(p - Vector2(14,10), Vector2(28,20)), ink, false, WIDTH, true)
			_path(canvas, p, ink, [-10,-5, -2,-5])
			_path(canvas, p, ink, [-10,5, 0,5])
			_ring(canvas, p + Vector2(7,3), ink, 3)
		"reset":
			canvas.draw_arc(p, 13, -2.52, PI * 0.9, 42, ink, WIDTH, true)
			_path(canvas, p, ink, [-12,-15, -12,-6, -3,-6])
		"gearbox":
			_path(canvas, p, ink, [-11,0, 11,0])
			for x in [-11, 0, 11]:
				_path(canvas, p, ink, [x,-10, x,10])
				for y in [-10, 10]:
					canvas.draw_circle(p + Vector2(x,y), 3, ink, true, -1, true)
		"engine":
			_path(canvas, p, ink, [-10,-6, -6,-6, -6,-9, 6,-9, 6,-6, 10,-6, 10,7, 6,7, 3,10, -5,10, -10,5, -10,-6])
			_path(canvas, p, ink, [-6,-14, 6,-14])
			_path(canvas, p, ink, [0,-14, 0,-9])
			_path(canvas, p, ink, [-15,-5, -15,6])
			_path(canvas, p, ink, [-15,0, -10,0])
			_path(canvas, p, ink, [10,-2, 15,-4, 15,6, 10,4])
		"location", "car_pin":
			var center := p + Vector2(0,-4)
			canvas.draw_arc(center, 11, PI * 0.8, PI * 0.2 + TAU, 40, ink, WIDTH, true)
			_path(canvas, p, ink, [-9,2, 0,15, 9,2])
			if key == "location":
				_ring(canvas, center, ink, 4)
			else:
				_path(canvas, center, ink, [-6,4, -6,0, -3,-4, 3,-4, 6,0, 6,4], 2)
				_path(canvas, center, ink, [-6,1, 6,1], 3)
		"record":
			_ring(canvas, p, ink, 14)
			canvas.draw_circle(p, 8, ink, true, -1, true)
		"confirm":
			_path(canvas, p, ink, [-13,0, -4,9, 13,-9], 4)
		"cancel":
			_path(canvas, p, ink, [-10,-10, 10,10], 4)
			_path(canvas, p, ink, [-10,10, 10,-10], 4)
		"fog":
			for y in [-9, 3]:
				_path(canvas, p, ink, [-15,y, 9,y])
				_path(canvas, p, ink, [-9,y+6, 15,y+6])
		"snow":
			for i in range(6):
				var axis := Vector2.UP.rotated(i * TAU / 6)
				canvas.draw_line(p, p + axis * 15, ink, WIDTH, true)
				for side in [-1, 1]:
					canvas.draw_line(p + axis * 8, p + axis * 12 + axis.orthogonal() * side * 4, ink, 2, true)
		"compass":
			_ring(canvas, p, ink, 15)
			_path(canvas, p, ink, [-7,9, -3,-3, 7,-9, 3,3, -7,9])
			_path(canvas, p, ink, [-3,-3, 3,3])
		"settings":
			_ring(canvas, p, ink, 10.5)
			_ring(canvas, p, ink, 4)
			for i in range(8):
				var axis := Vector2.UP.rotated(i * TAU / 8)
				canvas.draw_line(p + axis * 10, p + axis * 15, ink, 5, true)
