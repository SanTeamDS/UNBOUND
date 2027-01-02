extends Control

const Symbols := preload("res://lab/hud/Symbols.gd")
const Style := preload("res://game/ui/shell/BreakoutStyle.gd")
const ORANGE := Color("ff4815")
const PAPER := Color("fff0df")
const INK := Color("141310")
const MUTED := Color("c4b5a7")
const GREEN := Color("79eab3")
const BLUE := Color("8edcff")
const RED := Color("ff836d")
const WIPERS := ["Авто", "Выкл.", "Медл.", "Быстро"]
const REDLINE := 6800.0
const DASH_SIZE := Vector2(344,134)
const COMPACT_SIZE := Vector2(224,134)
const CABIN_SIZE := Vector2(408,48)
const CABIN_COMPACT_SIZE := Vector2(224,68)

signal device_changed(device: StringName)

var lab: Node
var last_device: StringName = &"touch" if OS.has_feature("mobile") else &"keyboard_mouse"
var reset_button: Button
var mode_button: Button
var progress := ProgressBar.new()
var speed := 0
var gear := "1"
var rpm := 0.0
var edge := false
var gear_number := 1
var segments := 0
var speed_text := "0"

var _drive_touch := preload("hud/DriveTouch.gd").new()
var _toolbar: Array[Button] = []
var _shifts: Array[Button] = []
var _hydro := false
var _area := Rect2()
var _dash := Rect2()
var _base := DASH_SIZE
var _cabin := false
var _compact := false
var _warning_y := 0.0
var _bold: Font
var _body: Font
var _rpm_value := 0
var _assists := 0
var _headlights := false
var _high := false
var _blink := false
var _signal_mode := 0
var _wipers := 0

static func box(color: Color, radius: int = 12, slant: float = 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.skew = Vector2(slant, 0)
	return style

func bind(scene: Node) -> void:
	lab = scene

func _ready() -> void:
	if not lab:
		bind(get_parent().get_parent())
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_bold = Style.font(true)
	_body = Style.font(false)
	if "notice" in lab:
		var notice: Label = lab.notice
		notice.add_theme_font_override("font", _bold)
		notice.add_theme_font_size_override("font_size", 20)
		notice.add_theme_color_override("font_color", PAPER)
		notice.add_theme_color_override("font_outline_color", INK)
	_build_toolbar()
	if lab.has_method("_profile_action") and lab.control_profile:
		lab.control_profile.changed.connect(_sync_shortcuts)
		_sync_shortcuts()
	var driver: Node = lab.driver if "driver" in lab else null
	if driver and driver.has_method("_draw_buttons"):
		var native_draw := Callable(driver, "_draw_buttons")
		if driver.buttons.draw.is_connected(native_draw):
			driver.buttons.draw.disconnect(native_draw)
			driver.buttons.draw.connect(_draw_drive_touch.bind(driver))
			driver.buttons.queue_redraw()
	Input.joy_connection_changed.connect(_connection_changed)
	resized.connect(_layout)
	_layout()

func _sync_shortcuts() -> void:
	var profile = lab.control_profile
	for i in _shifts.size():
		var action:String = profile.SHIFT_ACTIONS[i]
		_shifts[i].tooltip_text = "%s  •  %s / %s" % [profile.DRIVE_LABELS[action],profile.key_name(action),profile.pad_name(action)]
	mode_button.tooltip_text = "Круговое меню  •  %s / %s" % [profile.key_name("radial"),profile.pad_name("radial")]
	reset_button.tooltip_text = "Сброс  •  %s / удерживайте %s" % [profile.key_name("reset"),profile.pad_name("reset")]
	queue_redraw()

func _button(title: String, width: int, hint: String, action: Callable) -> Button:
	var btn := Button.new()
	btn.text = title
	btn.tooltip_text = hint
	btn.custom_minimum_size = Vector2(width,48)
	btn.focus_mode = FOCUS_NONE
	btn.minimum_size_changed.connect(_layout, CONNECT_DEFERRED)
	btn.add_theme_font_override("font", _bold)
	btn.add_theme_font_size_override("font_size", 17)
	var colors := {"normal": Color(INK,.94), "hover": PAPER, "pressed": ORANGE, "disabled": Color(INK,.65)}
	for state in colors:
		var skin := box(colors[state],0,0.21)
		skin.content_margin_left = 12
		skin.content_margin_right = 12
		btn.add_theme_stylebox_override(state,skin)
	btn.add_theme_constant_override("h_separation",6)
	btn.add_theme_color_override("icon_normal_color",PAPER)
	btn.add_theme_color_override("icon_hover_color",INK)
	btn.add_theme_color_override("icon_pressed_color",INK)
	btn.add_theme_color_override("icon_disabled_color",MUTED)
	btn.add_theme_color_override("font_color", PAPER)
	btn.add_theme_color_override("font_hover_color", INK)
	btn.add_theme_color_override("font_pressed_color", INK)
	btn.add_theme_color_override("font_disabled_color", MUTED)
	add_child(btn)
	btn.draw.connect(_draw_contact.bind(btn))
	if action.is_valid():
		btn.pressed.connect(action)
	_toolbar.append(btn)
	return btn

var interaction: Button
var map_button: Button
var view_button: Button
var walking := false
var track_car:=false
var show_foot_hints:=true

func _build_toolbar() -> void:
	if lab.has_method("ignition") and lab.car.has_method("toggle_engine"):
		for step in [-1,1]:
			var btn := _button("−" if step < 0 else "+",86,"Передача вниз / вверх  •  Z / X",lab.shift.bind(step))
			_toolbar.erase(btn)
			btn.add_theme_font_size_override("font_size",28)
			btn.hide()
			_shifts.append(btn)
	mode_button = _button("Действия",128,"Круговое меню  •  Tab / Back",func(): lab.call("open_radial"))
	mode_button.icon = preload("hud/dial.svg")
	if lab.has_method("select_map"):
		map_button = _button("Карта",138,"Выбор карты",func(): lab.call("open_maps"))
		map_button.icon = preload("hud/map.svg")
		interaction = _button("Сесть",134,"",func(): lab.call("interact"))
		interaction.icon = preload("hud/car.svg")
	view_button = _button("Вид",74,"Сменить камеру",func(): lab.call("change_view"))
	view_button.icon = preload("hud/camera.svg")
	reset_button = _button("Сброс",88,"Удерживайте для сброса  •  R",Callable())
	reset_button.icon = preload("hud/reset.svg")
	var pause_button := _button("", 48, "Пауза и настройки", _open_pause)
	pause_button.icon = preload("hud/pause.svg")
	pause_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_button.add_theme_color_override("icon_normal_color", INK)
	var pause_skin := box(ORANGE,0,0.21)
	pause_skin.content_margin_left = 12
	pause_skin.content_margin_right = 12
	pause_button.add_theme_stylebox_override("normal", pause_skin)
	for btn in [pause_button, reset_button]:
		btn.add_theme_stylebox_override("pressed", btn.get_theme_stylebox("hover"))
	pause_button.add_theme_color_override("font_color", INK)
	reset_button.add_child(progress)
	progress.mouse_filter = MOUSE_FILTER_IGNORE
	progress.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	progress.offset_top = -5
	progress.offset_left = 3
	progress.offset_right = -13
	progress.max_value = 1
	progress.step = 0.01
	progress.show_percentage = false
	progress.add_theme_stylebox_override("background",StyleBoxEmpty.new())
	progress.add_theme_stylebox_override("fill",box(ORANGE,0,0.21))

# Touch events are consumed before Button receives them. Paint the contact
# without toggling button_pressed, which is also read by the reset logic.
func _draw_contact(btn: Button) -> void:
	if btn.disabled or btn == reset_button: return
	var exiting := btn == interaction and _exit_pointer != EXIT_NONE
	var pointer: Variant = _exit_pointer if exiting else _touch_buttons.find_key(btn)
	if not _touch_inside.get(pointer,false) or (exiting and _exit_canceled): return
	var fraction := minf(1.0,_exit_elapsed / EXIT_HOLD_SECONDS) if exiting else 1.0
	var width := (btn.size.x - 16) * fraction
	if width > 1:
		_plate(btn,Rect2(3,btn.size.y-5,width,5), INK if btn.text.is_empty() else ORANGE,1)

func _open_pause() -> void:
	if lab.has_method("open_pause"):
		lab.call("open_pause")
	else:
		lab.menu.open()

# Raw touch owns a toolbar button until release/cancel. Mouse emulation must
# never create a second GUI click from the same raw screen event.
var _touch_buttons: Dictionary = {}
var _touch_inside: Dictionary = {}
# Exit uses a single intentional hold gesture. A second pointer on the
# same button is captured but cannot start a second request.
const EXIT_NONE := -10001
const EXIT_MOUSE := -10002
const EXIT_BINDING := -10003
var _exit_binding: InputEvent
const EXIT_HOLD_SECONDS := 0.30
var _exit_pointer := EXIT_NONE
var _exit_elapsed := 0.0
var _exit_held := false
var _exit_canceled := false

func button_at(point: Vector2) -> Button:
	if not is_visible_in_tree(): return null
	for btn in _toolbar + _shifts:
		if btn.is_visible_in_tree() and Rect2(Vector2.ZERO,btn.size).has_point(btn.get_global_transform_with_canvas().affine_inverse()*point):
			return btn
	return null

func _clear_exit_pointer(cancel: bool) -> void:
	if interaction and _exit_pointer != EXIT_NONE: interaction.queue_redraw()
	if _exit_held and is_instance_valid(lab) and lab.has_method("end_exit_hold"):
		lab.end_exit_hold(cancel)
	_exit_binding = null
	_touch_inside.erase(_exit_pointer)
	_exit_pointer = EXIT_NONE
	_exit_elapsed = 0.0
	_exit_held = false
	_exit_canceled = false

func clear_touch_buttons() -> void:
	_clear_exit_pointer(true)
	for btn in _touch_buttons.values():
		if btn: btn.queue_redraw()
	_touch_buttons.clear()
	_touch_inside.clear()

# The configured keyboard/gamepad action uses the same hold timer as touch.
func exit_binding(event: InputEvent, matched: bool) -> bool:
	if matched:
		if _exit_pointer == EXIT_NONE:
			_exit_pointer = EXIT_BINDING
			_exit_binding = event.duplicate()
			_touch_inside[EXIT_BINDING] = true
		return true
	if _exit_pointer != EXIT_BINDING or event.is_pressed() or event.device != _exit_binding.device:
		return false
	if not _exit_binding.is_match(event): return false
	var short_exit := not _exit_held and not _exit_canceled
	_clear_exit_pointer(false)
	if short_exit: lab.interact()
	return true

func reset_touch_held() -> bool:
	for id in _touch_buttons:
		if _touch_buttons[id] == reset_button and _touch_inside.get(id,false): return true
	return false

func _physics_process(dt: float) -> void:
	if walking and track_car:queue_redraw()
	if _exit_pointer == EXIT_NONE or _exit_held or _exit_canceled: return
	if not _touch_inside.get(_exit_pointer,false) or not is_visible_in_tree():
		_exit_canceled = true
		return
	_exit_elapsed += dt
	if interaction: interaction.queue_redraw()
	if _exit_elapsed >= EXIT_HOLD_SECONDS:
		_exit_held = lab.begin_exit_hold()
		_exit_canceled = not _exit_held

func _input(event: InputEvent) -> void:
	observe_input(event)
	if not is_visible_in_tree(): return
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		get_viewport().set_input_as_handled()
		return
	var id: int
	var point: Vector2
	var down := false
	var ending := false
	var canceled := false
	if event is InputEventScreenTouch:
		id=event.index;point=event.position
		down=event.pressed and not event.canceled
		canceled=event.canceled
		ending=not down
	elif event is InputEventScreenDrag:
		id=event.index;point=event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		# Only the exit interaction is explicitly mouse-owned. All other
		# ordinary desktop Buttons retain their native GUI input behavior.
		id=EXIT_MOUSE;point=event.position;down=event.pressed;ending=not down
		if not _touch_buttons.has(id) and (not down or button_at(point)!=interaction): return
	elif event is InputEventMouseMotion and _touch_buttons.has(EXIT_MOUSE):
		id=EXIT_MOUSE;point=event.position
	else:
		return
	if not _touch_buttons.has(id):
		if not down: return
		var btn := button_at(point)
		if not btn: return
		_touch_buttons[id] = null if btn.disabled or _touch_buttons.values().has(btn) else btn
		_touch_inside[id] = true
		if _touch_buttons[id] == interaction and _exit_pointer != EXIT_NONE:
			_touch_buttons[id] = null
		elif _touch_buttons[id] == interaction and _exit_pointer == EXIT_NONE and lab.has_method("begin_exit_hold") and lab._driving() and not lab.remote:
			_exit_pointer=id;_exit_elapsed=0.0;_exit_held=false;_exit_canceled=false
		if _touch_buttons[id]: btn.queue_redraw()
		get_viewport().set_input_as_handled()
		return
	var btn: Button = _touch_buttons[id]
	var inside: bool = btn != null and btn.is_visible_in_tree() and not btn.disabled and Rect2(Vector2.ZERO,btn.size).has_point(btn.get_global_transform_with_canvas().affine_inverse()*point)
	if btn and (ending or inside != _touch_inside.get(id,false)): btn.queue_redraw()
	if ending:
		var exit_gesture := id == _exit_pointer
		var short_exit := exit_gesture and not _exit_held and not _exit_canceled and inside and not canceled
		_touch_buttons.erase(id)
		_touch_inside.erase(id)
		get_viewport().set_input_as_handled()
		if exit_gesture:
			_clear_exit_pointer(canceled or not inside)
			if short_exit: btn.pressed.emit()
		elif not canceled and inside and btn != reset_button:
			btn.pressed.emit()
	else:
		_touch_inside[id] = inside
		if id == _exit_pointer and not inside and not _exit_canceled:
			if _exit_held: lab.end_exit_hold(true)
			_exit_held=false
			_exit_canceled=true
		get_viewport().set_input_as_handled()


func observe_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var device := last_device
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		device = &"touch"
	elif (event is InputEventJoypadButton and event.pressed) or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.45):
		device = &"gamepad"
	elif (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed):
		device = &"keyboard_mouse"
	elif event is InputEventMouseMotion and event.relative.length_squared() >= 16:
		device = &"keyboard_mouse"
	_set_device(device)

func _set_device(device: StringName) -> void:
	if device != last_device:
		last_device = device
		device_changed.emit(device)
		queue_redraw()

func _connection_changed(_device: int, connected: bool) -> void:
	if not connected and last_device == &"gamepad" and Input.get_connected_joypads().is_empty():
		_set_device(&"touch" if OS.has_feature("mobile") else &"keyboard_mouse")

func _layout() -> void:
	_area = Rect2(Vector2.ZERO,size)
	if OS.has_feature("mobile"):
		var safe := get_screen_transform().affine_inverse() * Rect2(DisplayServer.get_display_safe_area())
		if _area.intersects(safe):
			_area = _area.intersection(safe)
	var margin := 24 if _area.size.x >= 780 else 14
	var right := _area.end.x - margin
	var top := _area.position.y + (22 if _area.size.y >= 600 else 10)
	top = _place_row(_toolbar,right,top,margin)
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
	if _shifts:
		var manual: bool = not walking and data.get("manual",false)
		if _shifts[0].visible != manual:
			for btn in _shifts: btn.visible = manual
			_layout()
	var water: bool = data.get("hydro",0.0) > 0.28
	if water != _hydro:
		_hydro = water
		queue_redraw()
	_place_dash()
	var next_speed := roundi(absf(data.get("speed_kmh",0)))
	var n: int = data.get("gear",1)
	var limit: float = data.get("redline",REDLINE)
	rpm = clampf(data.get("rpm",0)/limit,0,1)
	var revs := roundi(rpm * limit / 10) * 10
	var assists := int(data.get("abs",false)) | (int(data.get("tcs",false)) << 1) | (int(data.get("esc",false)) << 2)
	var lights: bool = data.get("headlights",false)
	var high: bool = data.get("high",false)
	var blink: bool = data.get("blink",false)
	var direction: int = data.get("signal_mode",0)
	var wiper := clampi(data.get("wipers",0),0,3)
	if direction != _signal_mode or high != _high or wiper != _wipers:
		_signal_mode = direction
		_high = high
		_wipers = wiper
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
	if walking:
		if show_foot_hints:_draw_foot_hints()
		if track_car and is_instance_valid(lab.car):_draw_car_pin()
		return
	track_car=false
	if _dash.size.x <= 0:
		return
	draw_set_transform(_dash.position,0,_dash.size/_base)
	_plate(self, Rect2(Vector2(2, 4), _base), Color("00000055"), 13)
	_plate(self, Rect2(Vector2.ZERO, _base), INK, 13)
	_plate(self, Rect2(Vector2(12, 0), Vector2(_base.x - 24, 4)), ORANGE, 2)
	if _cabin:
		_draw_cabin()
	else:
		_draw_cluster()
	draw_set_transform(Vector2.ZERO)
	if not _hydro and not edge:
		var badge := _dash.position - Vector2(0, 29)
		_plate(self, Rect2(badge, Vector2(108, 25)), INK, 7)
		draw_string(_bold, badge + Vector2(0,18), "B · RC12" if lab.rc12_physics else "A · Основная", HORIZONTAL_ALIGNMENT_CENTER, 108, 14, PAPER)
	if _hydro and not edge:
		var pos := _dash.get_center().x
		_plate(self, Rect2(pos-122, _dash.position.y-40, 244, 34), INK, 8)
		draw_string(_bold,Vector2(pos-110,_dash.position.y-17),"АКВАПЛАНИРОВАНИЕ",HORIZONTAL_ALIGNMENT_CENTER,220,17,BLUE)
	if edge:
		var width := minf(408,_area.size.x-20)
		var p := Vector2(_area.get_center().x-width/2,_warning_y)
		_plate(self, Rect2(p,Vector2(width,42)), ORANGE, 11)
		draw_string(_bold,p+Vector2(0,28),"Край полигона  ·  Снизьте скорость",HORIZONTAL_ALIGNMENT_CENTER,width,18,INK)

func _foot_hints() -> Array:
	var jump: String = lab.controls.get_jump_label().to_lower().capitalize() if "controls" in lab else "Прыжок"
	var hints := [["WASD", "Движение"], ["Shift", "Бег"], ["Пробел", jump]]
	if last_device == &"gamepad":
		hints = [["Левый стик", "Движение"], ["Правый стик", "Камера"]]
		var profile = lab.control_profile if "control_profile" in lab else null
		if profile:
			for action in [["jump", jump], ["weapon", "Оружие"], ["aim", "Прицел"], ["attack", "Атака"]]:
				if not profile.pad[action[0]].is_empty():
					hints.append([profile.pad_name(action[0]), action[1]])
		else:
			hints.append(["A", jump])
	elif "controls" in lab:
		var keys:Dictionary = lab.controls.bindings.keys
		var movement := PackedStringArray()
		for action in ["forward","left","back","right"]:
			movement.append(OS.get_keycode_string(keys[action]))
		hints = [["WASD" if "".join(movement) == "WASD" else " ".join(movement),"Движение"]]
		if keys.sprint >= 0: hints.append([OS.get_keycode_string(keys.sprint),"Бег"])
		if keys.jump >= 0: hints.append(["Пробел" if keys.jump == KEY_SPACE else OS.get_keycode_string(keys.jump),jump])
		hints.append_array([["ЛКМ", "Атака"], ["ПКМ", "Курсор"]])
	return hints

func _draw_car_pin()->void:
	var camera:=get_viewport().get_camera_3d()
	if not camera:return
	var at:Vector3=lab.car.global_position+Vector3.UP*1.7
	var local:=camera.to_local(at)
	var center:=_area.get_center()
	var point:=center+Vector2(signf(local.x) if local.x!=0 else 1.,0)*size.x
	if not camera.is_position_behind(at):point=camera.unproject_position(at)
	var marker:=point.clamp(_area.position+Vector2(70,110),_area.end-Vector2(70,92))
	var label:="Авто  %d м"%roundi(lab.player.global_position.distance_to(lab.car.global_position))
	draw_rect(Rect2(marker-Vector2(58,15),Vector2(116,30)),INK)
	draw_string(_bold,marker+Vector2(-58,6),label,HORIZONTAL_ALIGNMENT_CENTER,116,17,PAPER)
	var dir:=(point-marker).normalized() if point!=marker else Vector2.DOWN
	var tip:=marker+dir*minf(60.,17./maxf(.01,absf(dir.y)))
	draw_colored_polygon([tip+dir*10,tip+dir.orthogonal()*7,tip-dir.orthogonal()*7],ORANGE)

func _draw_foot_hints() -> void:
	if last_device == &"touch" or ("controls" in lab and lab.controls.visible):
		return
	var hints := _foot_hints()
	var x := _area.position.x + 24
	var y := _area.end.y - 54
	for hint in hints:
		var key: String = hint[0]
		var label: String = hint[1]
		var key_width := _bold.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 24
		var width := key_width + _body.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 28
		if x + width > _area.end.x - 12:
			break
		_plate(self, Rect2(x, y, width, 34), INK, 8)
		_plate(self, Rect2(x, y, key_width, 34), PAPER, 8)
		draw_string(_bold, Vector2(x, y + 22), key, HORIZONTAL_ALIGNMENT_CENTER, key_width, 15, INK)
		draw_string(_body, Vector2(x + key_width + 10, y + 22), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, PAPER)
		x += width + 8

func _draw_cabin() -> void:
	# The car's physical tachometer sits immediately above this strip.
	var offset := Vector2(25,-4) if _compact else Vector2.ZERO
	draw_string(_bold,offset+Vector2(8,35),speed_text,HORIZONTAL_ALIGNMENT_RIGHT,66,32,PAPER)
	draw_string(_body,offset+Vector2(78,34),"км/ч",HORIZONTAL_ALIGNMENT_LEFT,-1,14,MUTED)
	_plate(self, Rect2(offset+Vector2(122,7), Vector2(34,34)), ORANGE, 7)
	draw_string(_bold,offset+Vector2(122,32),gear,HORIZONTAL_ALIGNMENT_CENTER,34,23,INK)
	if _compact:
		_draw_indicators(Vector2(22,51),180)
	else:
		_draw_indicators(Vector2(182,24),200)

func _draw_cluster() -> void:
	var gear_x := _base.x - 72
	_plate(self, Rect2(gear_x, 14, 55, 54), ORANGE, 11)
	draw_string(_bold,Vector2(gear_x,55),gear,HORIZONTAL_ALIGNMENT_CENTER,55,38,INK)
	var digits := 91 if _compact else 128
	var px := 45 if _compact else 62
	var y := 48 if _compact else 63
	if speed_text.length() < 3:
		var padding := "0".repeat(3 - speed_text.length())
		var occupied := _bold.get_string_size(speed_text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
		draw_string(_bold,Vector2(8,y),padding,HORIZONTAL_ALIGNMENT_RIGHT,digits-occupied,px,Color("62574d"))
	draw_string(_bold,Vector2(8,y),speed_text,HORIZONTAL_ALIGNMENT_RIGHT,digits,px,PAPER)
	draw_string(_body,Vector2(digits+14,y),"км/ч",HORIZONTAL_ALIGNMENT_LEFT,-1,15,MUTED)
	var rev_color := RED if rpm > 0.9 else PAPER
	if _compact:
		draw_string(_body,Vector2(16,71),str(_rpm_value)+" об/мин",HORIZONTAL_ALIGNMENT_CENTER,125,14,rev_color)
	else:
		draw_string(_bold,Vector2(188,41),str(_rpm_value),HORIZONTAL_ALIGNMENT_RIGHT,66,23,rev_color)
		draw_string(_body,Vector2(188,62),"об/мин",HORIZONTAL_ALIGNMENT_RIGHT,66,15,MUTED)
	var step := (_base.x-36)/26
	for i in 26:
		var color := ORANGE if i < 23 else RED
		if i >= segments:
			color = Color("5f5146") if i < 23 else Color("87412f")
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
		Symbols.arrow(self,at,side,GREEN if lit else Color("837466"),0.77 if small else 1.0)
	for i in 3:
		var active := (_assists & (1 << i)) != 0
		draw_string(_bold,origin+Vector2(span*(i+0.5),5),["ABS","TCS","ESC"][i],
			HORIZONTAL_ALIGNMENT_CENTER,span,13 if small else 16,ORANGE if active else MUTED)
	Symbols.lamp(self,origin+Vector2(span*4,0),_high,BLUE if _high else (GREEN if _headlights else MUTED))

static func _plate(canvas: CanvasItem, rect: Rect2, color: Color, cut: float) -> void:
	var p := rect.position
	var e := rect.end
	canvas.draw_colored_polygon(PackedVector2Array([
		Vector2(p.x + cut, p.y), Vector2(e.x, p.y),
		Vector2(e.x - cut, e.y), Vector2(p.x, e.y)
	]), color)

func _draw_drive_touch(driver: Node) -> void:
	_drive_touch.paint(driver, _bold)
