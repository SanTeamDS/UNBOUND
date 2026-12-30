extends Control
## Draw over the poster so the title and safe-area layout survive the handoff.
const Style := preload("BreakoutStyle.gd")
const INK := Color("141310")
const PAPER := Color("fff0df")
const ORANGE := Color("ff4815")

var settings_only := false
var elapsed := 0.0
var progress := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func _process(delta: float) -> void:
	elapsed += delta
	queue_redraw()

func _draw() -> void:
	var t := 1.0 - pow(1.0 - minf(elapsed / 0.16, 1.0), 3)
	var left := maxf(62, size.x * 0.06)
	var width := size.x - left * 2.0
	var top := size.y - roundf(142.0 * t)
	var row := Vector2(left, top + 64)
	draw_rect(Rect2(0, top, size.x, 142), INK)
	draw_rect(Rect2(0, top, size.x, 4), ORANGE)
	var label := "ПОДГОТОВКА НАСТРОЕК" if settings_only else "ЗАГРУЗКА ГОРОДА"
	draw_string(Style.font(true), row, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 38, PAPER)
	draw_string(Style.font(true), row, "%d%%" % floori(progress * 100), HORIZONTAL_ALIGNMENT_RIGHT, width, 38, ORANGE)
	for i in 3:
		var p := row + Vector2(width - 186 + i * 19, -27)
		var pulse := 0.65 + 0.35 * sin(elapsed * 10.0 - i * 1.6)
		draw_colored_polygon([p, p + Vector2(12, 0), p + Vector2(2, 27), p + Vector2(-10, 27)], Color(ORANGE, pulse))
	draw_rect(Rect2(left, top + 83, width, 8), Color(PAPER, 0.22))
	draw_rect(Rect2(left, top + 83, roundf(width * progress), 8), ORANGE)
