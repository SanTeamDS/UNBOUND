extends Control

const Motion := preload("res://game/ui/shell/MenuMotion.gd")

const Symbols := preload("res://lab/hud/Symbols.gd")
const GROUPS := ["Вождение","Камера","Свет","Телеметрия","Погода","Машина"]
const VIEWS := ["Ближняя","Дальняя","Капот","Салон"]
const Print := preload("res://lab/SettingsPrint.gd")
const Style := Print.Fonts
var from_pause := false
const ACCENT := Print.ORANGE
const PAPER := Print.PAPER
const DARK := Print.INK
const MUTED := Color("655a50")
var lab: Node
var reveal := 1.0
var page := -1
var selected := -1
var labels: Array
var details: Array
var pointer := -2
var stick := Vector2.ZERO

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hide()

func open() -> void:
	lab.pause_game(true)
	show()
	_page(-1)

func _page(index: int) -> void:
	page = index
	var transition := Motion.replace_tween(self)
	transition.tween_method(_reveal,0.0,1.0,0.19)
	selected = -1
	stick = Vector2.ZERO
	var m = lab.menu
	var state = m.state
	var light = lab.road_lights
	var weather = m.ROWS.weather[1]
	var capture := "Остановить" if lab.telemetry.recording else "Записать"
	var box := "МКПП" if state.manual else "АКПП"
	var yes := ["Выкл.", "Вкл."]
	match page:
		-1:
			labels = GROUPS
			details = [m.mode_title(lab.drive_mode),VIEWS[lab.camera_mode],yes[int(lab.headlights)],m.ROWS.telemetry[1][state.telemetry],weather[state.weather],box]
		0:
			labels = []
			for i in m.MODES.size(): labels.append(m.mode_title(i))
			labels.append("Помощники")
			details = ["Плавная тяга","Быстрый отклик","Контрруление","Баланс", "Изменены *" if m.modified() else "По режиму"]
		1:
			labels = VIEWS
			details = ["За машиной","Общий план","От капота","От первого лица"]
		2:
			labels = ["Фары","Дальний","Правый","Аварийка","Левый","Дворники"]
			details = [yes[int(lab.headlights)],yes[int(light.high)],yes[int(light.signal_mode==1)],yes[int(light.signal_mode==2)],yes[int(light.signal_mode==-1)],m.ROWS.wipers[1][state.wipers]]
		3:
			labels = ["Скрыть","Динамика","Колёса",capture]
			details = ["Без панели","Графики","По колёсам","CSV"]
		4:
			labels = weather + ["Время суток"]
			details = ["","Влажно","Умеренный","Сильный",m.ROWS.night[1][state.night]]
		5:
			labels = ["Заглушить" if lab.car.engine_running else "Запустить","АКПП" if state.manual else "МКПП","Площадка" if lab.has_node("TestCourse") else "Трасса","Настройки"]
			details = ["На стоянке","Сменить КПП","На старт","Игра и графика"]
			if lab.has_method("select_map"):
				labels[2] = "Карта"
				details[2] = lab.MAPS[lab.map_index]
		6:
			labels = lab.MAPS + ["Стресс-тест"]
			details = ["Riverside","Без препятствий","Тестовые трассы","19,83 × 21,29 км","Автозаезд · 3 круга"]
	queue_redraw()

func close(resume := false) -> void:
	hide()
	pointer = -2
	var restore := from_pause and not resume
	from_pause = false
	if restore:
		lab._reopen_pause(true)
		return
	lab.pause_game(false)

func back() -> void:
	if page < 0 or from_pause: close()
	elif page == 6: _page(5)
	else: _page(-1)

func choose(index: int) -> void:
	if index < 0:
		back()
		return
	if page < 0:
		_page(index)
		return
	if page == 5 and index == 2 and lab.has_method("select_map"):
		_page(6)
		return
	close(true)
	match page:
		6: lab.select_map(index)
		0:
			if index == 4:
				lab.menu.open_assists()
				return
			lab.menu._change(index,"drive")
		1:
			lab.set_view(index)
		2:
			match index:
				0: lab.lights()
				1: lab.toggle_high()
				2: lab.toggle_signal(1)
				3: lab.toggle_signal(2)
				4: lab.toggle_signal(-1)
				5: lab.cycle_wipers()
		3:
			if index == 3: lab.telemetry.toggle_recording()
			else: lab.menu._change(index,"telemetry")
		4:
			if index == 4: lab.menu._change((lab.menu.state.night+1)%5,"night")
			else: lab.menu._change(index,"weather")
		5:
			match index:
				0: lab.ignition()
				1: lab.gearbox()
				2: lab.toggle_course()
				3: lab.menu.open()

func _scale_factor() -> float:
	return minf(size.x / 680, size.y / 712)

func _sector(v: Vector2) -> int:
	return posmod(roundi((v.angle() + PI/2) * labels.size() / TAU),labels.size())

func _hover(at: Vector2) -> void:
	var v := (at - size/2) / _scale_factor()
	selected = _sector(v) if v.length() >= 103 and v.length() <= 319 else -1
	queue_redraw()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		pointer = -2
		selected = -1
		queue_redraw()

func _input(e: InputEvent) -> void:
	if not visible: return
	get_viewport().set_input_as_handled()
	if e is InputEventScreenTouch or e is InputEventMouseButton:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return
		if e is InputEventMouseButton:
			if e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
				back()
				return
			if e.button_index != MOUSE_BUTTON_LEFT: return
		var id: int = e.index if e is InputEventScreenTouch else -1
		if e.pressed and pointer == -2:
			pointer = id
			_hover(e.position)
		elif not e.pressed and pointer == id:
			pointer = -2
			_hover(e.position)
			if e.canceled: close()
			elif (e.position-size/2).length() > 319 * _scale_factor(): close()
			else: choose(selected)
	elif (e is InputEventMouseMotion and pointer < 0) or (e is InputEventScreenDrag and e.index == pointer):
		_hover(e.position)
	elif e is InputEventJoypadMotion:
		if lab.pad >= 0 and lab.pad != e.device: return
		if e.axis not in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]: return
		if e.axis == JOY_AXIS_LEFT_X: stick.x = e.axis_value
		if e.axis == JOY_AXIS_LEFT_Y: stick.y = e.axis_value
		if stick.length() > 0.55:
			selected = _sector(stick)
			queue_redraw()
	elif e is InputEventJoypadButton and e.pressed:
		if lab.pad >= 0 and lab.pad != e.device: return
		match e.button_index:
			JOY_BUTTON_A:
				if selected >= 0: choose(selected)
			JOY_BUTTON_B: back()
			JOY_BUTTON_BACK, JOY_BUTTON_START: close()
			JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN: _step(1)
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP: _step(-1)
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_TAB: close()
			KEY_ESCAPE: back()
			KEY_RIGHT, KEY_DOWN: _step(1)
			KEY_LEFT, KEY_UP: _step(-1)
			KEY_ENTER, KEY_SPACE: choose(selected)

func _step(direction: int) -> void:
	selected = posmod(selected+direction,labels.size()) if selected >= 0 else (0 if direction > 0 else labels.size()-1)
	queue_redraw()

func _text(at: Vector2, value: String, px: int, color: Color) -> void:
	draw_string(Style.font(px >= 19),at-Vector2(105,0),value.to_upper() if px >= 19 else value,HORIZONTAL_ALIGNMENT_CENTER,210,px,color)

func _reveal(value: float) -> void:
	reveal = value
	queue_redraw()

func _paper() -> void:
	# Fit strips of the Settings paper to the rim. Each strip uses the same
	# horizontal texture scale, even where the circle narrows at its poles.
	var atlas := Print.ART.get_size()
	for band in 22:
		var points := PackedVector2Array()
		var uv := PackedVector2Array()
		for side in [1,-1]:
			for j in 7:
				var k := band*6 + (j if side == 1 else 6-j)
				if side == -1 and k in [0,132]: continue
				var a := PI*k/132.0
				var p := Vector2(side*sin(a),-cos(a))*311
				points.append(p)
				uv.append(Vector2(215+p.x*0.64,219+p.y-points[0].y)/atlas)
		draw_polygon(points,[Color(1,1,1,.42)],uv,Print.ART)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("141310ac"))
	draw_set_transform(size/2,0,Vector2.ONE*_scale_factor()*lerpf(.91,1.0,reveal))
	draw_circle(Vector2(0,6),319,Color("14131088"),true,-1,true)
	draw_circle(Vector2.ZERO,319,DARK,true,-1,true)
	draw_circle(Vector2.ZERO,311,PAPER,true,-1,true)
	_paper()
	var step := TAU/labels.size()
	if selected >= 0:
		var start := selected*step-PI/2-step/2
		var wedge := PackedVector2Array([Vector2.ZERO])
		for j in 49: wedge.append(Vector2.from_angle(start+step*j/48.0)*311)
		draw_colored_polygon(wedge,ACCENT)
	for i in labels.size():
		var a := i*step-PI/2
		var edge := Vector2.from_angle(a-step/2)
		draw_line(edge*100,edge*314,DARK,4,true)
		var focus := selected == i
		var active: bool = i == lab.map_index if page == 6 else i == [lab.drive_mode,lab.camera_mode,-1,lab.telemetry.level,lab.menu.state.weather,-1,-1][page if page>=0 else 6]
		var p := Vector2.from_angle(a)*211
		if active:
			var mark := Vector2.from_angle(a-step*0.35)*278
			draw_circle(mark,13,DARK,true,-1,true)
			draw_polyline(PackedVector2Array([mark+Vector2(-7,0),mark+Vector2(-2,5),mark+Vector2(7,-6)]),PAPER,3,true)
		var icon := p-Vector2(0,32)
		match page:
			-1: _icon(i,icon,DARK)
			2:
				match i:
					0,1: Symbols.lamp(self,icon,i==1,DARK)
					2,4: Symbols.arrow(self,icon,1 if i==2 else -1,DARK)
					3: Symbols.hazard(self,icon,DARK)
					5: Symbols.wiper(self,icon,DARK)
			6: _map_icon(i,icon)
		var y := 14 if page in [-1,2,6] else 0
		_text(p+Vector2(0,y),labels[i],24,DARK)
		_text(p+Vector2(0,y+24),details[i],16,DARK if focus else MUTED)
	draw_circle(Vector2.ZERO,105,DARK,true,-1,true)
	draw_arc(Vector2.ZERO,98,0,TAU,128,ACCENT,2,true)
	if page == 0 and selected >= 0 and selected < lab.menu.MODES.size():
		_text(Vector2(0,-47),labels[selected],21,ACCENT)
		draw_multiline_string(Style.font(),Vector2(-85,-20),lab.menu.MODE_HINTS[selected],HORIZONTAL_ALIGNMENT_CENTER,170,15,-1,PAPER)
		_text(Vector2(0,66),"Назад",16,PAPER)
		return
	_text(Vector2(0,-34),"П А У З А",14,ACCENT)
	_text(Vector2(0,4),"Карта" if page==6 else ("Меню" if page<0 else GROUPS[page]),25,PAPER)
	draw_line(Vector2(-48,20),Vector2(48,20),ACCENT,3)
	_text(Vector2(0,50),"Закрыть" if page<0 else "Назад",17,PAPER)

func _map_icon(i: int, p: Vector2) -> void:
	if i == labels.size()-1:
		_icon(3,p,DARK)
		return
	match i:
		0:
			for n in 3:
				var h: int = [19,32,24][n]
				draw_rect(Rect2(p+Vector2(-17+12*n,15-h),Vector2(9,h)),DARK,false,2.5)
		1:
			draw_polyline(PackedVector2Array([p+Vector2(-19,12),p+Vector2(-10,-12),p+Vector2(10,-12),p+Vector2(19,12),p+Vector2(-19,12)]),DARK,3,true)
			for y in [-9,0,9]: draw_line(p+Vector2(0,y-3),p+Vector2(0,y+3),DARK,2)
		2:
			draw_line(p+Vector2(-14,-16),p+Vector2(-14,17),DARK,3,true)
			for row in 3:
				for col in 5:
					if (row+col)%2 == 0: draw_rect(Rect2(p+Vector2(-13+6*col,-15+6*row),Vector2(6,6)),DARK)
		3:
			draw_circle(p+Vector2(0,-5),12,DARK,true,-1,true)
			draw_colored_polygon([p+Vector2(-11,0),p+Vector2(11,0),p+Vector2(0,17)],DARK)
			draw_circle(p+Vector2(0,-5),5,ACCENT if selected==i else PAPER,true,-1,true)

func _icon(i: int, p: Vector2, c: Color) -> void:
	match i:
		0:
			draw_arc(p,16,0,TAU,38,c,3,true)
			for angle in [0,PI,PI/2]: draw_line(p,p+Vector2.from_angle(angle)*15,c,3,true)
			draw_circle(p,5,c)
		1:
			draw_rect(Rect2(p-Vector2(18,11),Vector2(36,24)),c,false,3)
			draw_circle(p,7,c,false,3,true)
			draw_line(p-Vector2(8,15),p+Vector2(8,-15),c,3)
		2: Symbols.lamp(self,p,false,c)
		3:
			draw_polyline(PackedVector2Array([p+Vector2(-20,2),p+Vector2(-10,2),p+Vector2(-4,-15),p+Vector2(3,14),p+Vector2(9,-3),p+Vector2(19,-3)]),c,3,true)
		4:
			draw_circle(p,9,c,false,3,true)
			for n in 8:
				var v := Vector2.from_angle(n*TAU/8)
				draw_line(p+v*13,p+v*18,c,3,true)
		5:
			draw_rect(Rect2(p-Vector2(18,3),Vector2(36,13)),c,false,3)
			draw_polyline(PackedVector2Array([p+Vector2(-15,-3),p+Vector2(-10,-13),p+Vector2(10,-13),p+Vector2(15,-3)]),c,3,true)
			for x in [-12,12]:
				draw_circle(p+Vector2(x,3),3,c)
				draw_line(p+Vector2(x,10),p+Vector2(x,15),c,5)
