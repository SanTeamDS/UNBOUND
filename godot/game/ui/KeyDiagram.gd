extends Control
## Physical ANSI layout. The profile stores a single code for each modifier pair.
const Print := preload("res://lab/SettingsPrint.gd")
const WIDTH := 660.0
const PITCH := 35.0
const ARROWS := {KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN, KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT}

var _labels: Dictionary = {}
var _selected := -1
var _live := -1
var _held := {}
var _row_pitch := 42.0

func show_inputs(held:Dictionary) -> void:
	if held == _held: return
	_held = held.duplicate()
	queue_redraw()

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func update_view(labels: Dictionary, selected: int, live: int) -> void:
	if _selected == selected and _live == live and _labels == labels:
		return
	_labels = labels.duplicate()
	_selected = selected
	_live = live
	queue_redraw()

func _draw() -> void:
	# Tighten row spacing in shallow panels before shrinking the key labels.
	var ratio := minf(size.x / WIDTH, size.y / 322.0)
	if ratio <= 0.0:
		return
	var height := minf(size.y / ratio, 396.0)
	_row_pitch = (height - 130.0) / 6.0
	draw_set_transform((size - Vector2(WIDTH, height) * ratio) * 0.5, 0, Vector2.ONE * ratio)
	_legend(8, "Свободно", Print.PAPER)
	_legend(168, "Назначено", Print.INK)
	_legend(340, "Выбрано", Print.ORANGE)
	_legend(502, "Нажато", Print.INK, true)
	draw_rect(Rect2(8, 39, 644, 2), Print.INK)

	_key(0, 0, KEY_ESCAPE, "Esc")
	for i in 12:
		_key(2 + i + floorf(i / 4.0) * 0.5, 0, KEY_F1 + i, "F%d" % (i + 1))
	_key(15.5, 0, KEY_PRINT, "Prt")
	_key(16.5, 0, KEY_SCROLLLOCK, "Scr")
	_key(17.5, 0, KEY_PAUSE, "Pau")

	_run(0, 1, "`1234567890-=")
	_key(13, 1, KEY_BACKSPACE, "Backspace", 2)
	_key(0, 2, KEY_TAB, "Tab", 1.5)
	_run(1.5, 2, "QWERTYUIOP[]")
	_key(13.5, 2, KEY_BACKSLASH, "\\", 1.5)
	_key(0, 3, KEY_CAPSLOCK, "Caps", 1.75)
	_run(1.75, 3, "ASDFGHJKL;'")
	_key(12.75, 3, KEY_ENTER, "Enter", 2.25)
	_key(0, 4, KEY_SHIFT, "Shift", 2.25)
	_run(2.25, 4, "ZXCVBNM,./")
	_key(12.25, 4, KEY_SHIFT, "Shift", 2.75)
	_key(0, 5, KEY_CTRL, "Ctrl", 1.25)
	_key(1.25, 5, KEY_META, "Win", 1.25)
	_key(2.5, 5, KEY_ALT, "Alt", 1.25)
	_key(3.75, 5, KEY_SPACE, "Space", 6.25)
	_key(10, 5, KEY_ALT, "Alt", 1.25)
	_key(11.25, 5, KEY_META, "Win", 1.25)
	_key(12.5, 5, KEY_MENU, "Menu", 1.25)
	_key(13.75, 5, KEY_CTRL, "Ctrl", 1.25)

	_key(15.5, 1, KEY_INSERT, "Ins")
	_key(16.5, 1, KEY_HOME, "Home")
	_key(17.5, 1, KEY_PAGEUP, "PgUp")
	_key(15.5, 2, KEY_DELETE, "Del")
	_key(16.5, 2, KEY_END, "End")
	_key(17.5, 2, KEY_PAGEDOWN, "PgDn")
	_key(16.5, 4, KEY_UP, "")
	_key(15.5, 5, KEY_LEFT, "")
	_key(16.5, 5, KEY_DOWN, "")
	_key(17.5, 5, KEY_RIGHT, "")

	# Always print the code, including keypad and extended keys outside this layout.
	var code := _live if _live > 0 else _selected
	var footer := roundf(height - 63)
	draw_rect(Rect2(8, footer, 644, 55), Print.INK)
	if code > 0:
		var badge := Rect2(8, footer, 124, 55)
		if _live > 0:
			draw_rect(badge.grow(-2), Print.ORANGE, false, 4)
		else:
			draw_rect(badge, Print.ORANGE)
		_text(badge.grow(-7), _key_name(code), 23, Print.PAPER if _live > 0 else Print.INK)
		_text(Rect2(150, footer, 488, 55), _labels.get(code, "Не назначено"), 22, Print.PAPER, HORIZONTAL_ALIGNMENT_LEFT)
	else:
		_text(Rect2(8, footer, 644, 55), "Нажмите клавишу", 21, Print.PAPER)

func _key_name(code: int) -> String:
	var title := OS.get_keycode_string(code)
	return title if not title.is_empty() else "№ %d" % code

func _legend(x: float, title: String, color: Color, pressed := false) -> void:
	var box := Rect2(x, 9, 18, 18)
	draw_rect(box, color)
	if pressed:
		draw_rect(box.grow(-1.5), Print.ORANGE, false, 3)
	elif color == Print.PAPER:
		draw_rect(box, Print.INK, false, 1.5)
	_text(Rect2(x + 26, 0, 118, 36), title, 18, Print.INK, HORIZONTAL_ALIGNMENT_LEFT)

func _run(x: float, row: int, letters: String) -> void:
	for i in letters.length():
		_key(x + i, row, letters.unicode_at(i), letters[i])

func _key(x: float, row: int, code: int, title: String, units := 1.0) -> void:
	var y := 54.0 if row == 0 else roundf(63 + row * _row_pitch)
	var left := roundf(8 + x * PITCH)
	var right := roundf(8 + (x + units) * PITCH) - 4
	var face := Rect2(left, y, right - left, roundf(_row_pitch) - 6)
	var pressed := code == _live or _held.has(code)
	var fill := Print.INK if _labels.has(code) else Print.PAPER
	if pressed:
		fill = Print.INK
		face.position.y += 2
	elif code == _selected:
		fill = Print.ORANGE
	var ink := Print.PAPER if fill == Print.INK else Print.INK
	if pressed:
		draw_rect(face.grow(1), Print.ORANGE)
		draw_rect(face.grow(-2), fill)
	else:
		draw_rect(Rect2(face.position, face.size + Vector2(0, 2)), Print.INK)
		draw_rect(face.grow(-1), fill)
	if ARROWS.has(code):
		var axis: Vector2 = ARROWS[code]
		var center := face.get_center()
		var tip := center + axis * 7
		draw_line(center - axis * 7, tip, ink, 2.5, true)
		for side in [-1, 1]:
			draw_line(tip, center + axis.orthogonal() * side * 6, ink, 2.5, true)
	else:
		_text(face.grow(-3), title, 21 if title.length() == 1 else 17, ink)

func _text(box: Rect2, title: String, pixels: int, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var font := Print.Fonts.font(true)
	while pixels > 10 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > box.size.x:
		pixels -= 1
	var baseline := roundf(box.get_center().y + (font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5)
	draw_string(font, Vector2(box.position.x, baseline), title, align, box.size.x, pixels, color)
