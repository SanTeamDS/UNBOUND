extends ColorRect

const Print := preload("res://lab/SettingsPrint.gd")
const Fonts := preload("res://game/ui/shell/BreakoutStyle.gd")
const INK := Print.INK
const PAPER := Print.PAPER
const ORANGE := Print.ORANGE
const LIVE := Vector2(376, 546)
const REPORT := Vector2(1080, 616)
const MUTED := Color("655a50")

var graphs := preload("StressGraphs.gd").new()
var retry := Button.new()
var leave := Button.new()
var progress := 0.0
var caption := "Прогрев…"
var summary := {}
var rows: Array[Dictionary] = []
const ResourceMeter := preload("StressResources.gd")
var resources: ResourceMeter
var _hardware := Print.group_title("Использование ресурсов")
var _laps := Print.group_title("По кругам")
var _frames := Print.group_title("Частота кадров  /  FPS")

func _ready() -> void:
	color = PAPER
	for child in [graphs, _hardware, _laps, _frames, retry, leave]:
		add_child(child)
	leave.text = "В ИГРУ" if OS.has_feature("mobile") else "В ИГРУ    ESC"
	retry.text = "ПОВТОРИТЬ ЗАЕЗД"
	for button in [leave, retry]:
		button.add_theme_font_override("font", Fonts.font(true))
		button.add_theme_font_size_override("font_size", 20)
		for state in ["normal", "hover", "pressed"]:
			var skin := StyleBoxFlat.new()
			skin.bg_color = INK if state != "normal" else ORANGE if button == retry else PAPER
			skin.border_color = INK
			skin.set_border_width_all(2)
			button.add_theme_stylebox_override(state, skin)
			button.add_theme_color_override("font_color" if state == "normal" else "font_"+state+"_color", INK if state == "normal" else PAPER)
	get_viewport().size_changed.connect(_layout)
	_layout()

func _layout() -> void:
	var done := graphs.complete
	var area := get_viewport_rect()
	if OS.has_feature("mobile"):
		var safe := get_viewport().get_screen_transform().affine_inverse() * Rect2(DisplayServer.get_display_safe_area())
		if area.intersects(safe): area = area.intersection(safe)
	size = REPORT if done else LIVE
	scale = Vector2.ONE * minf(1, minf((area.size.x-32)/size.x, (area.size.y-32)/size.y))
	position = area.position + ((area.size-size*scale)*0.5 if done else Vector2(16,16))
	_laps.visible = done
	_laps.position = Vector2(512,116)
	_laps.size = Vector2(544,36)
	_frames.visible = done
	_frames.position = Vector2(24,116)
	_frames.size = Vector2(464,36)
	_hardware.text = "ПИКОВЫЕ ЗНАЧЕНИЯ" if done else "РЕСУРСЫ ИГРЫ"
	_hardware.position = Vector2(512,354) if done else Vector2(16,366)
	_hardware.size = Vector2(544 if done else 344,36)
	graphs.position = Vector2(24,242) if done else Vector2(16,172)
	graphs.size = Vector2(464,226) if done else Vector2(344,180)
	retry.visible = done
	retry.position = Vector2(800,542)
	retry.size = Vector2(256,50)
	leave.position = Vector2(512,542) if done else Vector2(16,482)
	leave.size = Vector2(274 if done else 344,50)
	queue_redraw()

func finish(message: String, laps: Array[Dictionary]) -> void:
	caption = message
	rows = laps
	graphs.complete = true
	graphs.queue_redraw()
	_layout()

func _text(value: String, x: float, y: float, width: float, px: int, bold := false, align := HORIZONTAL_ALIGNMENT_LEFT, tint := INK) -> void:
	draw_string(Fonts.font(bold), Vector2(x,y), value, align, width, px, tint)

func _draw() -> void:
	# Crop the last paper tile to keep the live view around the sheet clear.
	for y in range(0, ceili(size.y), 46):
		for x in range(0, ceili(size.x), 402):
			var tile := Vector2(minf(402,size.x-x), minf(46,size.y-y))
			draw_texture_rect_region(Print.ART, Rect2(Vector2(x,y),tile), Rect2(Vector2(14,218),tile), Color(1,1,1,.42))
	var done := graphs.complete
	if done:
		_text("ИТОГИ СТРЕСС-ТЕСТА", 24, 62, 600, 42, true)
		_text(caption, 640, 54, 416, 21, true, HORIZONTAL_ALIGNMENT_RIGHT)
		draw_rect(Rect2(24,85,1032,3), INK)
		draw_rect(Rect2(24,85,116,3), ORANGE)
		_draw_laps()
		_text("0,1% Low — FPS по самым медленным 0,1% кадров.", 24, 497, 475, 16)
		_text("p95 — время, за которое успели отрисоваться", 24, 528, 475, 16)
		_text("95% кадров. Чем оно меньше, тем лучше.", 24, 550, 475, 16)
		if resources.peaks.size() < 4:
			_text("Прочерк означает, что устройство не передало данные.", 512, 515, 544, 15, false, HORIZONTAL_ALIGNMENT_LEFT, MUTED)
		else:
			_text("Вертикальные линии на графиках разделяют круги.", 512, 515, 544, 15, false, HORIZONTAL_ALIGNMENT_LEFT, MUTED)
	else:
		_text("СТРЕСС-ТЕСТ", 16, 46, 218, 32, true)
		_text("RIVERSIDE", 265, 43, 95, 16, true, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(caption, 16, 86, 344, 15)
		draw_rect(Rect2(16,99,344,5), Color("14131033"))
		draw_rect(Rect2(16,99,344*progress,5), ORANGE)
	var step := 116 if done else 86
	var y := 164 if done else 114
	var left := 24 if done else 16
	var keys := ["fps","min_fps","max_fps","low_0_1_fps"]
	var names := ["Ср. FPS","Мин.","Макс.","0,1% Low"]
	for i in 4:
		var x := left+i*step
		if i == 0: draw_rect(Rect2(x,y,step,67 if done else 52), ORANGE)
		var value := "—" if summary.is_empty() else "%.1f" % summary[keys[i]]
		_text(names[i], x, y+18, step, 15 if done else 13, false, HORIZONTAL_ALIGNMENT_CENTER)
		_text(value, x, y+(55 if done else 45), step, 34 if done else 25, true, HORIZONTAL_ALIGNMENT_CENTER)
	var labels := ["CPU", resources.gpu_label, resources.memory_label, "VRAM"]
	var counters := ["cpu","gpu","ram","vram"]
	for i in 4:
		var w := 260 if done else 164
		var x := (512 if done else 16) + (i%2)*(284 if done else 180)
		var base := (425 if done else 430) + (i/2)*(43 if done else 32)
		_text(labels[i], x, base, w, 17 if done else 14)
		_text(resources.reading(counters[i], done), x, base, w, 22 if done else 17, true, HORIZONTAL_ALIGNMENT_RIGHT)
		draw_line(Vector2(x,base+8), Vector2(x+w,base+8), Color("14131044"))

func _draw_laps() -> void:
	var headers := ["Сценарий", "FPS", "0,1% Low", "p50", "p95", "p99"]
	var widths := [173, 63, 94, 68, 68, 68]
	for r in range(-1,rows.size()):
		var values := headers
		if r >= 0:
			var row := rows[r]
			values = [row.stage, "%.1f" % row.fps, "%.1f" % row.low_0_1_fps, "%.1f" % row.p50_ms, "%.1f" % row.p95_ms, "%.1f" % row.p99_ms]
		var x := 512
		var y := 221+r*40
		for i in 6:
			_text(values[i], x, y, widths[i], 15 if r < 0 else 16, r < 0, HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT)
			x += widths[i]
		draw_line(Vector2(512,y+11), Vector2(1056,y+11), INK if r < 0 else Color("14131044"))
	_text("Средний FPS и 0,1% Low в кадрах/с     ·     p50, p95, p99 в мс", 512,337,544,15,false,HORIZONTAL_ALIGNMENT_LEFT,MUTED)
