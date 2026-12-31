extends Control
## Each column covers one HUD refresh. Peak time keeps isolated stalls visible.
const Print := preload("res://lab/SettingsPrint.gd")
const COLORS := [Print.PAPER, Color("ff673a")]
var history: Array[Vector2] = []
var boundaries: Array[int] = []
var complete := false
var _count := 0
var _total := 0.0
var _peak := 0.0

func add_frame(ms: float) -> void:
	_count += 1
	_total += ms
	_peak = maxf(_peak, ms)

func flush() -> void:
	if _count == 0: return
	history.append(Vector2(1000.0 * _count / _total, _peak))
	_count = 0
	_total = 0
	_peak = 0
	queue_redraw()

func _draw() -> void:
	var first := 0 if complete else maxi(0, history.size() - 60)
	var count := history.size() - first
	var step := (size.x - 4) / maxi(1, count - 1)
	for axis in 2:
		var h := size.y * 0.5 - 35
		var y := 27.0 + size.y * 0.5 * axis
		var color: Color = COLORS[axis]
		var high := 1.0
		for i in range(first, history.size()):
			high = maxf(high, history[i][axis])
		var label := "СРЕДНИЙ FPS" if axis == 0 else "ПИК ВРЕМЕНИ КАДРА"
		var value := "—" if count == 0 else "%.1f" % history[-1][axis]
		if complete and count: value = "макс. %.1f" % high
		value += " мс" if axis else " FPS"
		draw_string(Print.Fonts.font(true), Vector2(0, y-7), label, HORIZONTAL_ALIGNMENT_LEFT, size.x, 18, Print.INK)
		draw_string(Print.Fonts.font(), Vector2(0, y-7), value, HORIZONTAL_ALIGNMENT_RIGHT, size.x, 15, Print.INK)
		draw_rect(Rect2(0, y, size.x, h), Print.INK)
		for j in [0.25, 0.5, 0.75]:
			draw_line(Vector2(0,y+h*j), Vector2(size.x,y+h*j), Color("fff0df26"))
		for boundary in boundaries:
			if boundary > first and boundary < history.size():
				var x := 2 + (boundary-first-0.5)*step
				draw_line(Vector2(x,y), Vector2(x,y+h), Color("fff0df99"))
		var points := PackedVector2Array()
		for i in range(first, history.size()):
			points.append(Vector2(2 + (i-first)*step, y + h - 4 - (h-8)*history[i][axis]/high))
		if count > 1: draw_polyline(points, color, 2.0, true)
		if count > 0: draw_circle(points[-1], 2.5, color)
