extends ColorRect

const Print := preload("res://lab/SettingsPrint.gd")
const Motion := preload("MenuMotion.gd")
const Stats := preload("res://game/services/SessionStats.gd")
const INK := Print.INK
const ORANGE := Print.ORANGE
const PAPER := Print.PAPER

var back := Button.new()
var poster := Control.new()
var stats: Stats
var reveal := 0.0

func _init() -> void:
	hide()
	color = PAPER
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func _ready() -> void:
	add_child(Print.brand())
	get_child(0).position = Vector2(30, 25)
	add_child(poster)
	poster.draw.connect(Print.plate.bind(poster))
	poster.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(back)
	back.name = "StatisticsBack"
	back.size = Vector2(212, 52)
	back.add_theme_font_override("font", Print.Fonts.font(true))
	back.add_theme_font_size_override("font_size", 24)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = ORANGE if state in ["normal", "focus"] else Color("ff773f")
		back.add_theme_stylebox_override(state, box)
		back.add_theme_color_override("font_" + state + "_color", INK)
	back.add_theme_color_override("font_color", INK)
	Motion.new().attach(back)
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	poster.visible = size.x >= 1140
	poster.size = Vector2(minf(440, roundf(size.x * 0.29)), size.y - 205)
	poster.position = Vector2(size.x - poster.size.x - 30, 104)
	back.position = size - Vector2(242, 74)
	queue_redraw()

func present(data: Stats) -> void:
	stats = data
	show()
	back.grab_focus()
	Motion.fade(poster, 0.3)
	Motion.replace_tween(self).tween_method(_animate, 0.0, 1.0, 0.38)

func _animate(t: float) -> void:
	reveal = t
	queue_redraw()

static func clock(seconds: float) -> String:
	var s := floori(seconds + 0.00001)
	return "%02d:%02d:%02d" % [floori(s / 3600.0), floori(s / 60.0) % 60, s % 60]

static func distance(meters: float) -> String:
	return ("%.2f км" % (meters / 1000.0)).replace(".", ",") if meters >= 1000 else "%d м" % roundi(meters)

func _text(at: Vector2, caption: String, px: int, display := false, ink := INK, right := -1.0) -> void:
	draw_string(Print.Fonts.font(display), at, caption, HORIZONTAL_ALIGNMENT_RIGHT if right > 0 else HORIZONTAL_ALIGNMENT_LEFT, right, px, ink)

func _draw() -> void:
	if not stats: return
	Print.grain(self)
	_text(Vector2(102, 65), "СТАТИСТИКА", 44, true)
	_text(Vector2(30, 58), "ТЕКУЩАЯ СЕССИЯ", 21, true, INK, size.x - 60)
	draw_line(Vector2(30, 88), Vector2(size.x - 30, 88), INK, 2)
	var w := poster.position.x - 54 if poster.visible else size.x - 60
	var h := size.y - 205
	var total := stats.foot_seconds + stats.drive_seconds
	var share := stats.foot_seconds / total if total > 0 else 0.0
	draw_set_transform(Vector2(30, 104))
	draw_rect(Rect2(0, 0, w, 125), INK)
	draw_rect(Rect2(0, 0, 7, 125), ORANGE)
	for i in 2:
		var x := 26.0 + i * w * 0.5
		_text(Vector2(x, 35), "Время в игре" if i == 0 else "Общий путь", 19, false, PAPER)
		_text(Vector2(x, 100), clock(total) if i == 0 else distance(stats.foot_meters + stats.drive_meters), 56, true, ORANGE if i == 0 else PAPER)
	draw_line(Vector2(w/2, 20), Vector2(w/2, 105), Color("fff0df55"), 1)
	var split := roundf(w * share * reveal)
	draw_rect(Rect2(0, 151, w, 13), INK if total > 0 else Color("14131033"))
	draw_rect(Rect2(0, 151, split, 13), ORANGE)
	var foot_speed := stats.foot_meters * 3.6 / stats.foot_seconds if stats.foot_seconds > 0 else 0.0
	for i in 2:
		var x := i * (w * 0.5 + 12)
		var width := w * 0.5 - 12
		var tint := ORANGE if i == 0 else INK
		var percent := roundi(share * 100)
		draw_rect(Rect2(x, 188, width, 43), tint)
		var lettering := INK if i == 0 else PAPER
		_text(Vector2(x + 16, 217), "ПЕШКОМ" if i == 0 else "ЗА РУЛЁМ", 22, true, lettering)
		_text(Vector2(x, 217), ("%d %%" % (percent if i == 0 else 100 - percent)) if total > 0 else "—", 21, true, lettering, width - 16)
		var labels := ["Время", "Путь", "Ср. скорость" if i == 0 else "Макс. скорость"]
		var pace := ("%.1f км/ч" % foot_speed).replace(".", ",")
		var values := [clock(stats.foot_seconds if i == 0 else stats.drive_seconds), distance(stats.foot_meters if i == 0 else stats.drive_meters), pace if i == 0 else "%d км/ч" % roundi(stats.peak_kmh)]
		for j in 3:
			var y := 231 + (h - 231) * (j + 0.5) / 3.0
			_text(Vector2(x + 12, y + 6), labels[j], 18)
			_text(Vector2(x, y + 9), values[j], 26, true, INK, width - 12)
			var line := 231 + (h - 231) * (j + 1) / 3.0
			draw_line(Vector2(x, line), Vector2(x + width, line), Color("14131055"), 1)
	draw_set_transform(Vector2.ZERO)
	_text(Vector2(30, size.y - 41), "Пауза не учитывается. При смене карты отсчёт начнётся заново.", 17)
