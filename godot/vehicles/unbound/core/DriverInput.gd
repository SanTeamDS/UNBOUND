extends Node

signal pad_changed(device: int)

@export var deadzone := 0.14
@export_range(0.0, 0.3) var trigger_zone := 0.05
@export var bumper_pedals := false
@export var hide_touch_with_pad := false
@export var steer_rate := 3.2
@export var return_rate := 5.5
@export var force_touch := false
@export var left_handed := false
@export_range(0.6, 1.3) var button_scale := 1.0
@export_range(0.1, 1.0) var opacity := 0.76
@onready var buttons: Control = $Touch/Buttons

var vehicle: RigidBody3D
var enabled := true
var command_sink: Callable
var focused := true
var touches: Dictionary[int, int] = {}
var held_mask := 0
var pad := -1
const LABELS := ["‹", "›", "ГАЗ", "СТОП", "РУЧН."]
var styles: Array[StyleBoxFlat] = [StyleBoxFlat.new(), StyleBoxFlat.new()]
var regions: Array[Rect2] = []
var steer := 0.0
var steering_mode := 0
var steering_finger := -1
var analog := 0.0
var slider := Rect2()
var released := true
var _pad_steering := false
var control_profile: Node
const SLIDER_SPAN := 0.36

func set_steering_mode(index: int) -> void:
	var mode := clampi(index, 0, 1)
	if steering_mode != mode:
		steering_mode = mode
		_clear()

func _ready() -> void:
	control_profile = get_node_or_null("/root/ControlProfile")
	if is_instance_valid(control_profile):
		deadzone = control_profile.left_deadzone
		trigger_zone = control_profile.trigger_deadzone
		control_profile.changed.connect(_layout)
	Input.joy_connection_changed.connect(_refresh_pad)
	_refresh_pad()
	buttons.draw.connect(_draw_buttons)
	buttons.resized.connect(_layout)
	_layout()
	_refresh()

func bind_vehicle(car: RigidBody3D) -> void:
	_clear()
	vehicle = car
	_refresh()

func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		released = false
	_clear()
	_refresh()

func _clear() -> void:
	_pad_steering = false
	steering_finger = -1
	analog = 0.0
	touches.clear()
	held_mask = 0
	steer = 0
	if command_sink.is_valid():
		command_sink.call(0.0,0.0,0.0,0.0)
	elif is_instance_valid(vehicle):
		vehicle.call("set_command", 0, 0, 0, 0)
	if is_node_ready():
		buttons.queue_redraw()

func _refresh() -> void:
	if is_node_ready():
		buttons.visible = enabled and focused and is_instance_valid(vehicle) and (force_touch or OS.has_feature("mobile"))
		if hide_touch_with_pad and pad >= 0:
			buttons.visible = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_PAUSED or what == NOTIFICATION_EXIT_TREE:
		if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
			focused = false
		released = false
		_clear()
		_refresh()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		focused = true
		_refresh()

const TOUCH_KEYS := ["steer_left","steer_right","accelerate","brake","handbrake"]

func _layout() -> void:
	steering_finger = -1
	analog = 0.0
	held_mask = 0
	for id in touches:
		touches[id] = BLOCKED_TOUCH
	var area := buttons.get_rect()
	if OS.has_feature("mobile"):
		var safe := DisplayServer.get_display_safe_area()
		area = area.intersection(buttons.get_screen_transform().affine_inverse() * Rect2(safe))
	var size := minf(area.size.x / 7.5, area.size.y / 5.5) * button_scale
	var y := area.end.y - size * 1.25
	var x := area.position.x + size * 0.25
	var r := area.end.x - size * 1.25
	if left_handed:
		x = r - size * 1.14
		r = area.position.x + size * 1.39
	regions = [
		Rect2(x, y, size, size), Rect2(x + size * 1.14, y, size, size),
		Rect2(r, y - size * 0.5, size, size * 1.5), Rect2(r - size * 1.14, y, size, size),
		Rect2(r - size * 1.14, y - size, size, size * 0.84)]
	if control_profile:
		for i in TOUCH_KEYS.size():
			var action: String = TOUCH_KEYS[i]
			var data: Dictionary = control_profile.touch[action]
			if data == control_profile.TOUCH_DEFAULTS[action]: continue
			var extent: Vector2 = regions[i].size * data.size
			var center: Vector2 = area.position + area.size * data.position
			regions[i] = Rect2(center - extent * .5, extent)
	slider = regions[0].merge(regions[1])
	buttons.queue_redraw()

func _draw_buttons() -> void:
	var font := ThemeDB.fallback_font
	for i in styles.size():
		var style := styles[i]
		style.set_corner_radius_all(roundi(regions[0].size.x * 0.2))
		style.bg_color = Color("166b92") if i==1 else Color("182431")
		style.bg_color.a = opacity
	for i in regions.size():
		if steering_mode == 1 and i < 2:
			if i == 0:
				var center := slider.get_center()
				var span := slider.size.x * SLIDER_SPAN
				buttons.draw_style_box(styles[0], slider)
				buttons.draw_line(center-Vector2.RIGHT*span, center+Vector2.RIGHT*span, Color.WHITE, 3,true)
				var mark := Vector2.UP * slider.size.y * 0.35
				buttons.draw_line(center-mark,center+mark,Color.WHITE,2,true)
				var thumb := center+Vector2.RIGHT*span*analog
				buttons.draw_circle(thumb,slider.size.y*0.24,Color("ff972f"),true,-1,true)
				buttons.draw_circle(thumb,slider.size.y*0.1,Color("182431"),true,-1,true)
			continue
		var rect := regions[i]
		var style := styles[(held_mask >> i) & 1]
		style.bg_color.a = opacity
		if control_profile:
			var action: String = TOUCH_KEYS[i]
			if control_profile.touch[action] != control_profile.TOUCH_DEFAULTS[action]:
				style.bg_color.a = control_profile.touch[action].alpha
		buttons.draw_style_box(style, rect)
		var px := roundi(rect.size.x * (0.62 if i < 2 else 0.21))
		var baseline := rect.get_center().y + (font.get_ascent(px) - font.get_descent(px)) * 0.5
		buttons.draw_string(font, Vector2(rect.position.x, baseline), LABELS[i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, px)

const BLOCKED_TOUCH := -2
func hit_region(point: Vector2) -> bool:
	if not is_node_ready() or not buttons.is_visible_in_tree():
		return false
	var p := buttons.get_global_transform_with_canvas().affine_inverse() * point
	if steering_mode == 1 and slider.has_point(p):
		return true
	for i in range(2 if steering_mode == 1 else 0, regions.size()):
		if regions[i].has_point(p):
			return true
	return false

func _input(event: InputEvent) -> void:
	if not buttons.visible or not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	var p: Vector2 = buttons.get_global_transform_with_canvas().affine_inverse() * event.position
	var captured := touches.has(event.index)
	var ending: bool = event is InputEventScreenTouch and (not event.pressed or event.canceled)
	if event.index == steering_finger:
		if ending:
			steering_finger = -1
			analog = 0.0
			touches.erase(event.index)
		else:
			var axis: float = (p.x - slider.get_center().x) / (slider.size.x * SLIDER_SPAN)
			analog = _axis_value(axis, 0.055)
		buttons.queue_redraw()
		get_viewport().set_input_as_handled()
		return
	if captured and touches[event.index] == BLOCKED_TOUCH:
		if ending: touches.erase(event.index)
		get_viewport().set_input_as_handled()
		return
	if steering_mode == 1 and event is InputEventScreenTouch and event.pressed and not event.canceled and not captured and slider.has_point(p):
		if steering_finger >= 0:
			touches[event.index] = BLOCKED_TOUCH
		else:
			steering_finger = event.index
			touches[event.index] = -1
			analog = _axis_value((p.x - slider.get_center().x) / (slider.size.x * SLIDER_SPAN), 0.055)
			buttons.queue_redraw()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenDrag and not captured:
		return
	if not ending:
		if captured: touches[event.index] = -1
		for i in range(2 if steering_mode == 1 else 0, regions.size()):
			if regions[i].has_point(p):
				touches[event.index] = i
				captured = true
				break
	else:
		touches.erase(event.index)
	if captured:
		var mask := 0
		for id in touches:
			if touches[id] >= 0:
				mask |= 1 << touches[id]
		if mask != held_mask:
			held_mask = mask
			buttons.queue_redraw()
		get_viewport().set_input_as_handled()

func _refresh_pad(device := -1, connected := false) -> void:
	var pads := Input.get_connected_joypads()
	if not connected:
		pads.erase(device)
	if pad not in pads:
		select_pad(-1 if pads.is_empty() else pads[0])

func select_pad(device: int) -> void:
	if pad == device:
		return
	pad = device
	_clear()
	released = pad < 0
	_refresh()
	pad_changed.emit(pad)

func _pedal(axis: JoyAxis) -> float:
	return clampf((Input.get_joy_axis(pad, axis) - trigger_zone) / (1.0 - trigger_zone), 0.0, 1.0)

func _axis_value(axis: float, zone: float) -> float:
	var value := clampf((absf(axis) - zone) / maxf(0.001, 1.0 - zone), 0.0, 1.0)
	# Half gain near centre for small corrections, full lock at the edge.
	return signf(axis) * value * (0.5 + 0.5 * value * value)

func _speed_blend() -> float:
	if not (&"speed_enabled" in vehicle) or not vehicle.speed_enabled:
		return 0.0
	var velocity := vehicle.linear_velocity
	var strength := float(vehicle.call("get_assist_strength", "speed")) if vehicle.has_method("get_assist_strength") else 1.0
	return strength * smoothstep(8.0, 32.0, Vector2(velocity.x, velocity.z).length())

func _digital_steer(target: float, dt: float, blend := 0.0) -> float:
	# Consume only the time needed to cross neutral at the faster return rate.
	var center_rate := return_rate * 1.35
	if is_zero_approx(target):
		return move_toward(steer, 0.0, dt * center_rate)
	var current := steer
	# Don't spend the whole grip window crossing neutral on a button reversal.
	# Only accelerate a command the driver is actually holding into the slide.
	var counter := 0.0
	if is_instance_valid(vehicle) and &"drive_mode" in vehicle and vehicle.drive_mode == 2:
		var forward_speed := -vehicle.global_basis.z.dot(vehicle.linear_velocity)
		var lateral := vehicle.global_basis.x.dot(vehicle.linear_velocity)
		counter = smoothstep(13.0, 24.0, forward_speed) * smoothstep(0.06, 0.18, target * lateral / maxf(1.0, forward_speed))
	if current * target < 0.0:
		var reversal := maxf(center_rate, steer_rate * 2.0)
		if is_instance_valid(vehicle) and &"drive_mode" in vehicle and vehicle.drive_mode == 2:
			reversal *= 1.0 + 1.5 * maxf(counter, 1.0 - smoothstep(10.0, 15.0, vehicle.linear_velocity.length()))
		else:
			# Shorten only the trip to neutral. Keep the first tap on the
			# new side and the player's configured turn rate unchanged.
			reversal *= 1.0 + 0.45 * blend
		var crossing := absf(current) / reversal
		if dt <= crossing:
			return move_toward(current, 0.0, dt * reversal)
		dt -= crossing
		current = 0.0
	# Keep short taps precise. Once a button is held through centre travel,
	# bring in the remaining input faster as the speed-sensitive rack narrows.
	var gain := 1.0 - 0.5 * blend * (1.0 - smoothstep(0.0, 0.45, absf(current)))
	gain += 0.4 * counter
	gain += 0.90 * blend * smoothstep(0.08, 0.32, absf(current))
	# Keep the first tap unchanged, then wind on lock sooner in tight streets.
	if is_instance_valid(vehicle):
		var speed := vehicle.linear_velocity.length()
		gain += 0.52 * (1.0 - smoothstep(10.0, 16.0, speed)) * smoothstep(0.15, 0.35, absf(current))
		if &"drive_mode" in vehicle and vehicle.drive_mode in [1, 3]:
			gain += 0.55 * smoothstep(0.13, 0.30, absf(current))
		elif &"drive_mode" in vehicle and vehicle.drive_mode == 0:
			gain += 0.85 * blend * smoothstep(0.32, 0.70, absf(current))
	return move_toward(current, target, dt * steer_rate * 1.25 * gain)

func _key_down(action:String, fallback:int) -> bool:
	if is_instance_valid(control_profile):
		return control_profile.is_key_pressed(action)
	return Input.is_physical_key_pressed(fallback)

func _pad_action_value(action:String) -> float:
	if not is_instance_valid(control_profile) or pad < 0:return 0.0
	var binding:Dictionary = control_profile.pad.get(action,{})
	if binding.get("kind","")=="button":
		return float(Input.is_joy_button_pressed(pad,int(binding.get("button",-1))))
	if binding.get("kind","")=="axis":
		var axis := int(binding.get("axis",-1))
		if axis < 0:return 0.0
		var value := Input.get_joy_axis(pad,axis) * int(binding.get("sign",1))
		return clampf((value - trigger_zone) / maxf(.001,1.0-trigger_zone),0.0,1.0) if axis in [JOY_AXIS_TRIGGER_LEFT,JOY_AXIS_TRIGGER_RIGHT] else maxf(0.0,control_profile.axis_value(value,deadzone,control_profile.left_stick_sensitivity))
	return 0.0

func _pad_steer_value() -> float:
	if not is_instance_valid(control_profile) or pad < 0:return 0.0
	return _pad_action_value("steer_right")-_pad_action_value("steer_left")
func _physics_process(dt: float) -> void:
	if not enabled or not focused or not is_instance_valid(vehicle):
		return
	var left := _key_down("steer_left", KEY_A) or Input.is_key_pressed(KEY_LEFT) or (held_mask & 1)!=0
	var right := _key_down("steer_right", KEY_D) or Input.is_key_pressed(KEY_RIGHT) or (held_mask & 2)!=0
	var target := float(right) - float(left)
	var precise := steering_finger >= 0
	if precise:
		target = analog
	var gas := float(_key_down("accelerate", KEY_W) or Input.is_key_pressed(KEY_UP) or (held_mask & 4)!=0)
	var stop := float(_key_down("brake", KEY_S) or Input.is_key_pressed(KEY_DOWN) or (held_mask & 8)!=0)
	var park := float(_key_down("handbrake", KEY_SPACE) or (held_mask & 16)!=0)
	if pad >= 0:
		var axis := _pad_steer_value() if is_instance_valid(control_profile) else _axis_value(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), deadzone)
		# Send the stick's final neutral sample directly, without slowing keyboard return.
		if not precise and (axis != 0.0 or (_pad_steering and target == 0.0)):
			precise = true
			target = axis
		_pad_steering = steering_finger < 0 and axis != 0.0
		gas = maxf(gas, _pad_action_value("accelerate") if control_profile else _pedal(JOY_AXIS_TRIGGER_RIGHT))
		stop = maxf(stop, _pad_action_value("brake") if control_profile else _pedal(JOY_AXIS_TRIGGER_LEFT))
		if bumper_pedals:
			gas = maxf(gas, float(Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)))
			stop = maxf(stop, float(Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER)))
		park = maxf(park, _pad_action_value("handbrake") if is_instance_valid(control_profile) else float(Input.is_joy_button_pressed(pad, JOY_BUTTON_A)))
	if not released:
		released = maxf(gas, maxf(stop, park)) < 0.08 and is_zero_approx(target)
		return
	var blend := _speed_blend()
	if precise:
		# Static curve for both axes. Preserve full lock and immediate release.
		var margin := 1.0 - absf(target)
		steer = target * (1.0 - 0.35 * blend * margin * margin)
	else:
		steer = _digital_steer(target, dt, blend)
	if command_sink.is_valid():
		command_sink.call(steer,gas,stop,park)
	else:
		vehicle.call(&"set_command", steer, gas, stop, park)
