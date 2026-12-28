extends Control

const Symbols := preload("res://lab/hud/Symbols.gd")
const ORANGE := Color("ff972f")
const INK := Color("101923eb")
const MUTED := Color("8293a5")
const GREEN := Color("60efac")
const BLUE := Color("62bcff")
const RED := Color("ff6259")
const WIPERS := ["Авто", "Выкл.", "Медл.", "Быстро"]
const REDLINE := 6800.0
const DASH_SIZE := Vector2(344,134)
const COMPACT_SIZE := Vector2(224,134)
const CABIN_SIZE := Vector2(408,48)
const CABIN_COMPACT_SIZE := Vector2(224,68)

var lab: Node
var reset_button: Button
var course_button: Button
var mode_button: Button
var progress := ProgressBar.new()
var speed := 0
var gear := "1"
var rpm := 0.0
var edge := false
var gear_number := 1
var segments := 0
var speed_text := "0"
var speed_box := box(INK,18)
var gear_box := box(ORANGE,10)

var _toolbar: Array[Button] = []
var _shifts: Array[Button] = []
var _motor: Button
var _box_mode: Button
var _hydro := false
var _panel: Array[Button] = []
var _lights: Button
var _toggle: Button
var _open := false
var _area := Rect2()
var _dash := Rect2()
var _base := DASH_SIZE
var _cabin := false
var _compact := false
var _warning_y := 0.0
var _bold := FontVariation.new()
var _warning_box := box(Color("521e15f5"),12)
var _rpm_value := 0
var _assists := 0
var _headlights := false
var _high := false
var _blink := false
var _signal_mode := 0
var _wipers := 0

static func box(color: Color, radius: int = 12) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	return style

func bind(scene: Node) -> void:
	lab = scene

func _ready() -> void:
	if not lab:
		bind(get_parent().get_parent())
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_bold.base_font = ThemeDB.fallback_font
	_bold.variation_embolden = 0.65
	speed_box.border_color = Color("ffffff28")
	speed_box.set_border_width_all(1)
	speed_box.shadow_color = Color("00000033")
	speed_box.shadow_size = 5
	speed_box.shadow_offset = Vector2(0,3)
	_build_toolbar()
	_build_panel()
	resized.connect(_layout)
	_layout()

func _button(title: String, width: int, hint: String, action: Callable, panel := false) -> Button:
	var btn := Button.new()
	btn.text = title
	btn.tooltip_text = hint
	btn.custom_minimum_size = Vector2(width,60 if panel else 56)
	btn.focus_mode = FOCUS_NONE
	btn.add_theme_stylebox_override("normal",box(INK))
	btn.add_theme_stylebox_override("hover",box(Color("2d4054")))
	btn.add_theme_stylebox_override("pressed",box(Color("405972")))
	add_child(btn)
	if action.is_valid():
		btn.pressed.connect(action)
	if panel:
		_panel.append(btn)
		btn.draw.connect(_draw_switch.bind(btn, _panel.size()-1))
		btn.hide()
	else:
		_toolbar.append(btn)
	return btn

func _build_toolbar() -> void:
	if lab.has_method("ignition") and lab.car.has_method("toggle_engine"):
		_motor = _button("Заглушить",118,"Пуск и остановка на стоянке  •  I",lab.ignition)
		_box_mode = _button("АКПП",82,"Сменить коробку  •  K",lab.gearbox)
		for step in [-1,1]:
			var btn := _button("−" if step < 0 else "+",86,"Передача вниз / вверх  •  Z / X",lab.shift.bind(step))
			_toolbar.erase(btn)
			btn.add_theme_font_size_override("font_size",28)
			btn.hide()
			_shifts.append(btn)
	mode_button = _button("Комфорт",114,"Сменить режим вождения  •  M",func(): lab.call("cycle_mode"))
	course_button = _button("Трасса",110,"Сменить трассу и вернуться на старт  •  T",func(): lab.call("toggle_course"))
	_lights = _button("Фары",82,"Включить или выключить фары  •  L",func(): lab.call("lights"))
	_toggle = _button("Сигналы  ⌄",126,"Поворотники, аварийка, дальний свет и дворники",_toggle_panel)
	_button("Вид",74,"Сменить камеру  •  C",func(): lab.call("change_view"))
	reset_button = _button("Сброс",88,"Удерживайте для сброса  •  R",Callable())
	_button("Ⅱ",60,"Пауза и настройки",func(): lab.menu.open())
	reset_button.add_child(progress)
	progress.mouse_filter = MOUSE_FILTER_IGNORE
	progress.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	progress.offset_top = -5
	progress.max_value = 1
	progress.step = 0.01
	progress.show_percentage = false
	progress.add_theme_stylebox_override("background",StyleBoxEmpty.new())
	progress.add_theme_stylebox_override("fill",box(ORANGE,2))

func _build_panel() -> void:
	_button("",68,"Левый поворотник  •  Q",func(): lab.call("toggle_signal",-1),true)
	_button("",68,"Аварийная сигнализация  •  H",func(): lab.call("toggle_signal",2),true)
	_button("",68,"Правый поворотник  •  E",func(): lab.call("toggle_signal",1),true)
	_button("",98,"Дальний свет  •  F",func(): lab.call("toggle_high"),true)
	_button("",105,"Дворники  •  Авто, выкл., медленно, быстро  •  V",func(): lab.call("cycle_wipers"),true)

func _toggle_panel() -> void:
	_open = not _open
	_toggle.text = "Сигналы  ⌃" if _open else "Сигналы  ⌄"
	_toggle.add_theme_color_override("font_color",ORANGE if _open else Color.WHITE)
	for btn in _panel:
		btn.visible = _open
	_layout()

func _draw_switch(btn: Button, index: int) -> void:
	var center := btn.size * 0.5
	match index:
		0, 2:
			var side := index - 1
			Symbols.arrow(btn,center,side,GREEN if _signal_mode in [side,2] else Color.WHITE,1.3)
		1:
			Symbols.hazard(btn,center,RED if _signal_mode == 2 else Color("ff9c91"))
		3, 4:
			var color := Color.WHITE
			if index == 3:
				if _high: color = BLUE
				Symbols.lamp(btn,center - Vector2(0,10),true,color)
			else:
				if _wipers >= 2: color = BLUE
				Symbols.wiper(btn,center - Vector2(0,10),color)
			btn.draw_string(ThemeDB.fallback_font,Vector2(0,51),"Дальний" if index == 3 else WIPERS[_wipers],
				HORIZONTAL_ALIGNMENT_CENTER,btn.size.x,15,color)

func _layout() -> void:
	_area = Rect2(Vector2.ZERO,size)
	if OS.has_feature("mobile"):
		var safe := get_screen_transform().affine_inverse() * Rect2(DisplayServer.get_display_safe_area())
		if _area.intersects(safe):
			_area = _area.intersection(safe)
	var margin := 24 if _area.size.x >= 780 else 10
	var right := _area.end.x - margin
	var top := _area.position.y + (22 if _area.size.y >= 600 else 10)
	# Keep room for the optional FPS counter on the left.
	if _area.size.x < 1010:
		top = _place_row(_toolbar.slice(0,2),right,top,margin)
		top = _place_row(_toolbar.slice(2),right,top,margin)
	else:
		top = _place_row(_toolbar,right,top,margin)
	if _open:
		top = _place_row(_panel,right,top,margin)
	if _shifts and _shifts[0].visible:
		top = _place_row(_shifts,right,top,margin)
	_warning_y = top
	_place_dash()
	queue_redraw()

func _place_row(row: Array[Button], right: float, top: float, margin: int) -> float:
	var width := -8.0
	for btn in row:
		width += btn.get_combined_minimum_size().x + 8
	var factor := minf(1,(_area.size.x - 2*margin)/width)
	var x := right - width*factor
	for btn in row:
		btn.reset_size()
		btn.position = Vector2(roundf(x),top)
		btn.scale = Vector2.ONE*factor
		x += (btn.size.x + 8)*factor
	return top + ceilf(row[0].size.y*factor) + 8

func _place_dash() -> void:
	var gap := _area
	# Use the driver's actual regions so changes to scale or handedness also
	# work when applied from the pause menu without a viewport resize.
	var driver: Node = lab.driver if lab and "driver" in lab else null
	if driver and driver.buttons.visible and driver.regions.size() >= 5:
		var steering: Rect2 = driver.regions[0].merge(driver.regions[1])
		var pedals: Rect2 = driver.regions[2].merge(driver.regions[3]).merge(driver.regions[4])
		gap.position.x = minf(steering.end.x,pedals.end.x)
		gap.end = Vector2(maxf(steering.position.x,pedals.position.x),_area.end.y)
		if gap.size.x < 200:
			# Extremely small windows: sit just above the steering buttons.
			gap = Rect2(steering.position.x,_area.position.y,steering.size.x,steering.position.y-_area.position.y)
	_cabin = lab != null and "camera_mode" in lab and lab.camera_mode == 3
	_compact = gap.size.x < (360 if _cabin else 312)
	if _cabin:
		_base = CABIN_COMPACT_SIZE if _compact else CABIN_SIZE
	else:
		_base = COMPACT_SIZE if _compact else DASH_SIZE
	var factor := clampf(minf((gap.size.x - 16)/_base.x,_area.size.y/620),0.1,1)
	var extent := _base*factor
	var margin := (9 if _cabin else 20)*factor
	var origin := Vector2(gap.get_center().x - extent.x/2,gap.end.y - extent.y - margin)
	var rect := Rect2(origin.round(),extent)
	if rect != _dash:
		_dash = rect
		queue_redraw()

func display(data: Dictionary, warning: bool) -> void:
	if _motor:
		var running: bool = data.get("engine_running",true)
		var starting: bool = data.get("starter",0.0) > 0
		var caption := "Пуск…" if starting else ("Заглушить" if running else "Запустить")
		if _motor.text != caption:
			_motor.text = caption
			_motor.add_theme_color_override("font_color",Color.WHITE if running else GREEN)
		var manual: bool = data.get("manual",false)
		if _shifts[0].visible != manual:
			_box_mode.text = "МКПП" if manual else "АКПП"
			_box_mode.add_theme_color_override("font_color",ORANGE if manual else Color.WHITE)
			for btn in _shifts: btn.visible = manual
			_layout()
	var water: bool = data.get("hydro",0.0) > 0.28
	if water != _hydro:
		_hydro = water
		queue_redraw()
	_place_dash()
	var next_speed := roundi(absf(data.get("speed_kmh",0)))
	var n: int = data.get("gear",1)
	rpm = clampf(data.get("rpm",0)/REDLINE,0,1)
	var revs := roundi(rpm * REDLINE / 10) * 10
	var assists := int(data.get("abs",false)) | (int(data.get("tcs",false)) << 1) | (int(data.get("esc",false)) << 2)
	var lights: bool = data.get("headlights",false)
	var high: bool = data.get("high",false)
	var blink: bool = data.get("blink",false)
	var direction: int = data.get("signal_mode",0)
	var wiper := clampi(data.get("wipers",0),0,3)
	if lights != _headlights:
		_lights.add_theme_color_override("font_color",GREEN if lights else Color.WHITE)
	if direction != _signal_mode or high != _high or wiper != _wipers:
		_signal_mode = direction
		_high = high
		_wipers = wiper
		for btn in _panel:
			btn.queue_redraw()
		queue_redraw()
	if next_speed == speed and n == gear_number and revs == _rpm_value and edge == warning \
			and assists == _assists and blink == _blink and lights == _headlights:
		return
	_headlights = lights
	_assists = assists
	_blink = blink
	_rpm_value = revs
	segments = ceili(rpm*26)
	if next_speed != speed:
		speed = next_speed
		speed_text = str(speed)
	if n != gear_number:
		gear_number = n
		gear = "R" if n < 0 else ("N" if n == 0 else str(n))
	edge = warning
	queue_redraw()

func _draw() -> void:
	if _dash.size.x <= 0:
		return
	draw_set_transform(_dash.position,0,_dash.size/_base)
	draw_style_box(speed_box,Rect2(Vector2.ZERO,_base))
	if _cabin:
		_draw_cabin()
	else:
		_draw_cluster()
	draw_set_transform(Vector2.ZERO)
	if _hydro and not edge:
		var pos := _dash.get_center().x
		draw_style_box(speed_box,Rect2(pos-112,_dash.position.y-40,224,34))
		draw_string(_bold,Vector2(pos-105,_dash.position.y-17),"АКВАПЛАНИРОВАНИЕ",HORIZONTAL_ALIGNMENT_CENTER,210,17,BLUE)
	if edge:
		var width := minf(408,_area.size.x-20)
		var p := Vector2(_area.get_center().x-width/2,_warning_y)
		draw_style_box(_warning_box,Rect2(p,Vector2(width,42)))
		draw_string(_bold,p+Vector2(0,28),"Край полигона  •  Снизьте скорость",HORIZONTAL_ALIGNMENT_CENTER,width,18)

func _draw_cabin() -> void:
	# The car's physical tachometer sits immediately above this strip.
	var offset := Vector2(25,-4) if _compact else Vector2.ZERO
	draw_string(_bold,offset+Vector2(8,35),speed_text,HORIZONTAL_ALIGNMENT_RIGHT,66,32)
	draw_string(ThemeDB.fallback_font,offset+Vector2(78,34),"км/ч",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("d2dde9"))
	draw_style_box(gear_box,Rect2(offset+Vector2(122,7),Vector2(34,34)))
	draw_string(_bold,offset+Vector2(122,32),gear,HORIZONTAL_ALIGNMENT_CENTER,34,23,Color("141c26"))
	if _compact:
		_draw_indicators(Vector2(22,51),180)
	else:
		_draw_indicators(Vector2(182,24),200)

func _draw_cluster() -> void:
	var font := ThemeDB.fallback_font
	var gear_x := _base.x - 72
	draw_style_box(gear_box,Rect2(gear_x,14,55,54))
	draw_string(_bold,Vector2(gear_x,55),gear,HORIZONTAL_ALIGNMENT_CENTER,55,38,Color("141c26"))
	var digits := 91 if _compact else 128
	var px := 45 if _compact else 62
	var y := 48 if _compact else 63
	if speed_text.length() < 3:
		var padding := "0".repeat(3 - speed_text.length())
		var occupied := _bold.get_string_size(speed_text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
		draw_string(_bold,Vector2(8,y),padding,HORIZONTAL_ALIGNMENT_RIGHT,digits-occupied,px,Color("374451"))
	draw_string(_bold,Vector2(8,y),speed_text,HORIZONTAL_ALIGNMENT_RIGHT,digits,px)
	draw_string(font,Vector2(digits+14,y),"км/ч",HORIZONTAL_ALIGNMENT_LEFT,-1,15,Color("d2dde9"))
	var rev_color := RED if rpm > 0.9 else Color("f6f9ff")
	if _compact:
		draw_string(font,Vector2(16,71),str(_rpm_value)+" об/мин",HORIZONTAL_ALIGNMENT_CENTER,125,14,rev_color)
	else:
		draw_string(_bold,Vector2(188,41),str(_rpm_value),HORIZONTAL_ALIGNMENT_RIGHT,66,23,rev_color)
		draw_string(font,Vector2(188,62),"об/мин",HORIZONTAL_ALIGNMENT_RIGHT,66,15,MUTED)
	var step := (_base.x-36)/26
	for i in 26:
		var color := ORANGE if i < 23 else RED
		if i >= segments:
			color = Color("3c4a59") if i < 23 else Color("773b42")
		var x := 17+i*step
		draw_colored_polygon(PackedVector2Array([Vector2(x+3,80),Vector2(x+step+1,80),
				Vector2(x+step-2,89),Vector2(x,89)]),color)
	var inset := 22 if _compact else 32
	_draw_indicators(Vector2(inset,111),_base.x - 2*inset)

func _draw_indicators(origin: Vector2, width: float) -> void:
	var span := width/5
	var small := span < 45
	for side in [-1,1]:
		var lit := _blink and _signal_mode in [side,2]
		var at := origin if side < 0 else origin + Vector2(width,0)
		Symbols.arrow(self,at,side,GREEN if lit else Color("546477"),0.77 if small else 1.0)
	for i in 3:
		var active := (_assists & (1 << i)) != 0
		draw_string(_bold,origin+Vector2(span*(i+0.5),5),["ABS","TCS","ESC"][i],
			HORIZONTAL_ALIGNMENT_CENTER,span,13 if small else 16,ORANGE if active else MUTED)
	Symbols.lamp(self,origin+Vector2(span*4,0),_high,BLUE if _high else (GREEN if _headlights else MUTED))
