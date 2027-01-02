extends RefCounted

const INK := Color("141310")
const PAPER := Color("fff0df")
const ORANGE := Color("ff4815")


var _plate_style := StyleBoxFlat.new()

func paint(driver: Node, face: Font) -> void:
	var canvas: Control = driver.buttons
	var opacity: float = driver.opacity
	if driver.steering_mode == 1 and not driver.regions.is_empty():
		_slider(canvas, driver.slider, driver.SLIDER_SPAN, driver.analog, driver.steering_finger >= 0, opacity)
	for i in range(2 if driver.steering_mode == 1 else 0, driver.regions.size()):
		var rect: Rect2 = driver.regions[i]
		var down: bool = (driver.held_mask & (1 << i)) != 0
		var bg := Color(ORANGE, maxf(0.82, opacity)) if down else Color(INK, opacity)
		var fg := INK if down else Color(PAPER, sqrt(opacity))
		if i < 2:
			_arrow(canvas, rect, -1 if i == 0 else 1, bg, fg)
		else:
			_pedal(canvas, rect, i, face, driver.LABELS[i], bg, fg)


func _plate(c: Control, rect: Rect2, bg: Color, fg: Color) -> void:
	var style := _plate_style
	style.bg_color = bg
	style.border_color = Color(fg, fg.a * 0.55)
	style.set_border_width_all(maxi(1, roundi(rect.size.y * 0.014)))
	var cut := minf(rect.size.x * 0.1,rect.size.y * 0.18)
	style.skew = Vector2(cut / rect.size.y,0)
	c.draw_style_box(style, rect.grow_individual(-cut*.5,0,-cut*.5,0))


func _arrow(c: Control, rect: Rect2, direction: int, bg: Color, fg: Color) -> void:
	var p := rect.get_center()
	var down := fg == INK
	var r := rect.size.x * (0.445 if down else 0.49)
	if down:
		c.draw_circle(p, rect.size.x * 0.49, bg, false, r * 0.04, true)
	c.draw_circle(p, r, bg, true, -1, true)
	c.draw_circle(p, r * 0.97, Color(fg, fg.a * 0.55), false, r * 0.032, true)
	var angle := PI if direction < 0 else 0.0
	c.draw_arc(p, r * 0.88, angle - 0.61, angle + 0.61, 24, INK if fg == INK else Color(ORANGE,fg.a), r * 0.06, true)
	var x := Vector2.RIGHT * direction * r
	var y := Vector2.DOWN * r
	c.draw_colored_polygon(PackedVector2Array([
		p - x * 0.33 - y * 0.46, p - y * 0.46, p + x * 0.46,
		p + y * 0.46, p - x * 0.33 + y * 0.46, p + x * 0.13
	]), fg)


func _pedal(c: Control, rect: Rect2, id: int, face: Font, label: String, bg: Color, fg: Color) -> void:
	var w := rect.size.x
	var mid := rect.get_center()
	var icon := mid - Vector2.DOWN * w * 0.12
	var accent := INK if fg == INK else Color(ORANGE,fg.a)
	_plate(c, rect, bg, fg)
	if fg == INK:
		c.draw_line(Vector2(mid.x-w*.25,rect.end.y-w*.08),Vector2(mid.x+w*.25,rect.end.y-w*.08),INK,w*.04,true)
	for side in [-1, 1]:
		var x: float = mid.x + side * w * 0.34
		var rows := floori((rect.size.y / w - 0.35) / 0.09)
		for row in rows:
			var y := mid.y + (row - (rows - 1) * 0.5) * w * 0.09
			c.draw_line(Vector2(x - w * 0.046, y), Vector2(x + w * 0.046, y), Color(fg, fg.a * 0.37), w * 0.032, true)
	if id == 2:
		for offset in [-0.08, 0.08]:
			var tip: Vector2 = icon + Vector2.DOWN * w * (offset - 0.09)
			c.draw_polyline(PackedVector2Array([tip + Vector2(-0.15, 0.12) * w, tip, tip + Vector2(0.15, 0.12) * w]), accent, w * 0.055, true)
	else:
		c.draw_circle(icon, w * 0.136, accent, false, w * 0.024, true)
		for angle in [0.0, PI]:
			c.draw_arc(icon, w * 0.19, angle - 0.72, angle + 0.72, 16, accent, w * 0.024, true)
		_text(c, face, "P" if id == 4 else "!", icon, w * 0.19, fg)
	_text(c, face, label, mid + Vector2.DOWN * w * 0.16, w * (0.145 if id == 4 else 0.175), fg)


func _text(c: Control, face: Font, label: String, center: Vector2, size: float, color: Color) -> void:
	var px := maxi(1, roundi(size))
	var width := face.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var origin := center + Vector2(-width, face.get_ascent(px) - face.get_descent(px)) * 0.5
	c.draw_string(face, origin.round(), label, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


func _slider(c: Control, rect: Rect2, fraction: float, axis: float, down: bool, opacity: float) -> void:
	var h := rect.size.y
	var p := rect.get_center()
	var span := Vector2.RIGHT * rect.size.x * fraction
	var thumb := p + span * axis
	var fg := Color(PAPER, sqrt(opacity))
	_plate(c, rect, Color(INK, opacity), fg)
	for i in range(-8, 9):
		var tick := p + span * (i / 8.0)
		var length := h * (0.15 if i % 4 == 0 else 0.075)
		c.draw_line(tick + Vector2.UP * length, tick + Vector2.DOWN * length, fg, h * 0.014, true)
	c.draw_line(p - span, p + span, fg, h * 0.032, true)
	if not is_zero_approx(axis):
		c.draw_line(p, thumb, ORANGE, h * 0.065, true)
	if down:
		c.draw_circle(thumb,h*.28,ORANGE,false,h*.025,true)
	c.draw_circle(thumb, h * 0.23, ORANGE if down else PAPER, true, -1, true)
	for i in range(-1, 2):
		var grip := thumb + Vector2.RIGHT * i * h * 0.057
		c.draw_line(grip + Vector2.UP * h * 0.08, grip + Vector2.DOWN * h * 0.08, INK, h * 0.022, true)
