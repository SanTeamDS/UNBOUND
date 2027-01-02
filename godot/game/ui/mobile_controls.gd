extends Control
## Minimal, independent multi-touch control surface. Move magnitude is preserved.
signal reset_requested
signal quality_requested
signal metrics_requested
signal menu_changed(open:bool)
signal modal_changed(open:bool)
# City driving tools, only enabled in drive mode.
signal vehicle_tool(action:String)
signal lab_requested
const PLAYER_CONTROLLER:=preload("res://game/player/player_controller.gd")
const STYLE:=preload("res://game/ui/shell/BreakoutStyle.gd")
const RADIUS:=70.0
const SPRINT_ARC_SWEEP:=PI*0.70
const DEAD:=0.09
const BTN_RADIUS:=52.0
const NO_POINTER:=-9999
const HOLD_GEAR:=0.46
const WEAPON_NAMES=["РУКИ","ОДНА РУКА","ДВЕ РУКИ","НОЖ"]
const GEAR_LABELS=["Руки","Одна рука","Две руки","Нож (макет)"]
const JUMP_LABELS={"JUMP":"ПРЫЖОК","VAULT":"ПЕРЕПРЫГНУТЬ","CLIMB":"ПОДЪЁМ","MANTLE":"ПОДТЯНУТЬСЯ","SLIDE":"СКОЛЬЖЕНИЕ","GRAB":"ЗАХВАТ"}
const INK:=Color("141310")
const BACK:=Color("141310f5")
const SOFT:=Color("c4b5a7")
const LIGHT:=Color("fff0df")
const MUTED:=Color("c4b5a7")
const ACCENT:=Color("ff4815")
var vehicle_state:="foot"
var vehicle_near:=false
var vehicle_edge:=false
var driving_host: Node
var bindings := preload("FootBindings.gd").new()
var action_scale := 1.0
var mirrored := false
var control_profile: Node
var touch_scales:Dictionary = {}
var touch_alphas:Dictionary = {}
const TOUCH_ACTIONS := {
	"GAS":"accelerate", "BRAKE":"brake", "LEFT":"steer_left", "RIGHT":"steer_right",
	"HANDBRAKE":"handbrake", "ENTER CAR":"interact", "EXIT":"interact",
	"CAM":"camera", "LIGHT":"lights", "MODE":"pause",
	"jump":"jump", "attack":"attack", "aim":"aim", "weapon":"weapon"
}

func configure_touch(factor: float, opacity: float, left: bool) -> void:
	action_scale = factor
	mirrored = left
	self_modulate.a = opacity
	_layout()

func _touch_data(button:String) -> Dictionary:
	if not is_instance_valid(control_profile): return {}
	var action:String = TOUCH_ACTIONS.get(button, button)
	return control_profile.touch.get(action, {})

func _touch_alpha(button:String) -> float:
	return float(touch_alphas.get(button, 0.76))

func _touch_position(button:String, fallback:Vector2) -> Vector2:
	var data:=_touch_data(button)
	if data.is_empty(): return fallback
	var action: String = TOUCH_ACTIONS.get(button, button)
	# Keep the default jump target in its own row below attack at every scale.
	var default_position:Vector2=control_profile.TOUCH_DEFAULTS.get(action, {}).get("position",Vector2(-1,-1))
	if (mirrored or button=="jump") and data.get("position")==default_position:return fallback
	var p:Vector2=data.get("position", Vector2(-1,-1))
	return Vector2(_safe.position.x + _safe.size.x*p.x, _safe.position.y + _safe.size.y*p.y) if p.x >= 0.0 and p.y >= 0.0 else fallback

func _scale_rect(rect:Rect2, button:String) -> Rect2:
	var data:=_touch_data(button)
	var scale:=float(data.get("size",1.0))
	if scale <= 0.0: scale=1.0
	var center:=_touch_position(button,rect.get_center())
	return Rect2(center-rect.size*scale*.5,rect.size*scale)

func _side_x(x: float) -> float:
	return _safe.position.x+_safe.end.x-x if mirrored else x
var car_rect:Dictionary={}
func vehicle_context(state:String,near:bool)->void:
	if vehicle_state==state and vehicle_near==near:return
	if state!=vehicle_state and (state not in ["foot","approach"] or vehicle_state not in ["foot","approach"]):_clear_gameplay()
	vehicle_state=state;vehicle_near=near;queue_redraw()
func car_buttons()->Array:
	if driving_host:return []
	if vehicle_state=="drive":return ["LEFT","RIGHT","BRAKE","GAS","HANDBRAKE","EXIT","CAM","LIGHT","MODE"]
	return ["ENTER CAR"] if vehicle_state=="foot" and vehicle_near else []
var graphics_overlay:Control
var roles:Dictionary={}
var buttons:Dictionary={}
var hit_rects:Dictionary={}
var joystick_id:=NO_POINTER
var look_id:=NO_POINTER
var joy_origin:=Vector2.ZERO
var touch_origin:=Vector2.ZERO
var joy_value:=Vector2.ZERO
var look_sum:=Vector2.ZERO
var jump_edge:=false
# Separate held intent from the historic one-shot edge; only a verified
# owned input can remain held, and the controller may use it while hanging.
var _jump_keys:Dictionary={}
var _jump_pad_held:=false
var attack_edge:=false
var _attack_axis_held:=false
var aim_toggle:=false
var weapon_mode:=0
var mouse_look:=false
var menu_open:=false
var picker_open:=false
var jump_context:="JUMP"
var quality_status:="HIGH"
var stats_status:=false
var font:Font
var _bold:Font
var gear_press_time:=0.0
var gear_pointer:=NO_POINTER
var gear_press_pos:=Vector2.ZERO
var gear_canceled:=false
var keyboard_blocked:=false
var pad_blocked:=true
var _app_focused := true
var _app_paused := false
var pad_id:=-1
var menu_index:=0
var menu_axis_held:=false
var panel_rect:=Rect2()
var modal_rects:Dictionary={}
var _previous_weapon:=0
var _panel_style:StyleBoxFlat
var _row_style:StyleBoxFlat
var _active_style:StyleBoxFlat
var _slot_style:StyleBoxFlat
var _gear_style:StyleBoxFlat
var _safe:=Rect2()

func _ready()->void:
	control_profile = get_node_or_null("/root/ControlProfile")
	if is_instance_valid(control_profile):
		control_profile.changed.connect(_layout)
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	process_mode=Node.PROCESS_MODE_ALWAYS
	font=STYLE.font(false)
	_bold=STYLE.font(true)
	_panel_style=_style(BACK,-0.025,Color("a58b73"))
	_row_style=_style(Color("32291f"),-0.13,Color("65584b"))
	_active_style=_style(ACCENT,-0.13,ACCENT)
	_slot_style=_style(Color(INK,.88),.18,Color(LIGHT,.4))
	_gear_style=_style(Color(INK,0.93),-0.18,ACCENT)
	resized.connect(_layout)
	# In World the driving input router owns device selection on every map.
	if not driving_host:
		Input.joy_connection_changed.connect(_pad_connection)
		for id in Input.get_connected_joypads():
			_pad_connection(id,true)
	_layout()

func _pad_connection(id:int,connected:bool)->void:
	if connected and pad_id<0:
		pad_id=id
		pad_blocked=true
	elif not connected and pad_id==id:
		pad_id=-1
		_clear_gameplay()
		for other in Input.get_connected_joypads():
			if other!=id:
				pad_id=other
				break

func _style(bg:Color,slant:float,border:Color)->StyleBoxFlat:
	var st:=StyleBoxFlat.new()
	st.bg_color=bg;st.skew=Vector2(slant,0)
	st.set_border_width_all(1);st.border_color=border
	st.anti_aliasing=true
	return st

func _default_joy()->Vector2:
	return Vector2(_side_x(_safe.position.x+132),_safe.end.y-131)

func _layout()->void:
	# All dimensions are canvas logical pixels; height/width independent safe anchors.
	_safe=Rect2(Vector2.ZERO,size)
	if OS.has_feature("mobile"):
		var display_safe:=get_screen_transform().affine_inverse()*Rect2(DisplayServer.get_display_safe_area())
		if _safe.intersects(display_safe):_safe=_safe.intersection(display_safe)
	var w:=_safe.end.x;var h:=_safe.end.y
	var x:=_safe.position.x;var y:=_safe.position.y
	car_rect={"LEFT":Rect2(x+34,h-137,86,74),"RIGHT":Rect2(x+132,h-137,86,74),"BRAKE":Rect2(w-247,h-141,94,78),"GAS":Rect2(w-135,h-160,98,97),"EXIT":Rect2(w-148,y+82,110,52),"CAM":Rect2(w-246,y+82,88,52),"LIGHT":Rect2(w-344,y+82,88,52),"MODE":Rect2(w-442,y+82,88,52),"HANDBRAKE":Rect2(w-345,h-141,88,78),"ENTER CAR":Rect2(w-438,h-141,142,58)}
	buttons={
		"jump":Vector2(w-92,h-112),
		"attack":Vector2(w-96,h-231),
		"aim":Vector2(w-211,h-227),
		"weapon":Vector2(w-217,h-105),
		"menu":Vector2(w-45,y+43)
	}
	for key in ["jump","attack","aim","weapon"]:
		var point: Vector2 = _safe.end+(buttons[key]-_safe.end)*action_scale
		buttons[key] = Vector2(_side_x(point.x),point.y)
	hit_rects={
		"menu":Rect2(buttons.menu-Vector2(30,27),Vector2(60,54))
	}
	if is_instance_valid(control_profile):
		for key in ["jump","attack","aim","weapon"]:
			var data:Dictionary=_touch_data(key)
			if not data.is_empty():
				buttons[key]=_touch_position(key,buttons[key])
				touch_scales[key]=float(data.get("size",1.0))
				touch_alphas[key]=float(data.get("alpha",0.76))
		for key in car_rect:
			var data:Dictionary=_touch_data(key)
			if not data.is_empty():
				car_rect[key]=_scale_rect(car_rect[key],key)
				touch_alphas[key]=float(data.get("alpha",0.76))
	var half_slot:=Vector2(66,36)*action_scale*float(touch_scales.get("weapon",1.0))
	hit_rects.weapon=Rect2(buttons.weapon-half_slot,half_slot*2)
	if joystick_id==NO_POINTER:joy_origin=_default_joy()
	if menu_open or picker_open:_layout_modal()
	queue_redraw()

func _layout_modal()->void:
	modal_rects.clear()
	if menu_open:
		panel_rect=Rect2(_safe.get_center()-Vector2(210,218),Vector2(420,436))
		var x:=panel_rect.position.x+20
		for i in range(5):
			var keys:=["resume","quality","metrics","reset","lab"]
			modal_rects[keys[i]]=Rect2(Vector2(x,panel_rect.position.y+72+i*59),Vector2(380,51))
	elif picker_open:
		var w:=316.0;var h:=250.0
		panel_rect=Rect2(_safe.end-Vector2(w+35,h+65),Vector2(w,h))
		for i in range(4):
			modal_rects["slot_%d"%i]=Rect2(panel_rect.position+Vector2(12,48+i*46),Vector2(w-24,42))

func _visible_action(n:String)->bool:
	if n=="attack":return true
	if n=="aim":return weapon_mode in [1,2]
	return n in ["jump","weapon","menu"]

func _pick_button(p:Vector2)->String:
	if not driving_host and hit_rects.get("menu",Rect2()).has_point(p):return "menu"
	for n in car_buttons():
		if car_rect[n].has_point(p):return n
	if vehicle_state not in ["foot","approach"]:return ""
	if hit_rects.get("weapon",Rect2()).has_point(p):return "weapon"
	for n in ["jump","attack","aim"]:
		if _visible_action(n) and p.distance_to(buttons[n])<=BTN_RADIUS*action_scale*float(touch_scales.get(n,1.0)):return n
	return ""

func set_jump_context(label:String)->void:
	var v:=label.strip_edges().to_upper()
	if v.is_empty():v="JUMP"
	if v not in ["JUMP","VAULT","CLIMB","MANTLE","SLIDE","GRAB"]:v="JUMP"
	if jump_context!=v:
		jump_context=v
		queue_redraw()
		if driving_host and not visible:
			driving_host.hud.queue_redraw()

func get_jump_label()->String:
	return JUMP_LABELS[jump_context]

func set_menu_status(quality:String,stats:bool)->void:
	if quality_status==quality and stats_status==stats:return
	quality_status=quality;stats_status=stats;queue_redraw()

func set_weapon_mode(mode:int)->void:
	var new_mode:=clampi(mode,0,WEAPON_NAMES.size()-1)
	if new_mode==weapon_mode:return
	weapon_mode=new_mode
	_previous_weapon=new_mode
	aim_toggle=false
	attack_edge=false
	queue_redraw()

func is_modal_open()->bool:return menu_open or picker_open

func _clear_gameplay()->void:
	queue_redraw()
	pad_blocked=true
	menu_axis_held=false
	roles.clear();joystick_id=NO_POINTER;look_id=NO_POINTER
	joy_value=Vector2.ZERO;look_sum=Vector2.ZERO
	joy_origin=_default_joy();touch_origin=Vector2.ZERO
	jump_edge=false;attack_edge=false;vehicle_edge=false;aim_toggle=false;mouse_look=false
	_jump_keys.clear();_jump_pad_held=false;_attack_axis_held=false
	gear_pointer=NO_POINTER;gear_press_time=0.0;gear_canceled=false
	keyboard_blocked=true

func _set_menu(open:bool)->void:
	if menu_open==open:return
	menu_index=0
	var was_modal:=is_modal_open()
	_clear_gameplay()
	picker_open=false;menu_open=open
	_layout_modal()
	menu_changed.emit(open)
	if was_modal!=is_modal_open():modal_changed.emit(is_modal_open())
	queue_redraw()

func _set_picker(open:bool)->void:
	if picker_open==open:return
	var was_modal:=is_modal_open()
	_clear_gameplay()
	picker_open=open
	_layout_modal()
	if was_modal!=is_modal_open():modal_changed.emit(is_modal_open())
	queue_redraw()

func _modal_press(p:Vector2)->void:
	if menu_open:
		if hit_rects.menu.has_point(p):_set_menu(false);return
		for key in modal_rects:
			if not modal_rects[key].has_point(p):continue
			match key:
				"resume":_set_menu(false)
				"quality":quality_requested.emit()
				"metrics":metrics_requested.emit()
				"reset":_set_menu(false);reset_requested.emit()
				"lab":_set_menu(false);lab_requested.emit()
			queue_redraw();return
	elif picker_open:
		for i in range(4):
			if modal_rects["slot_%d"%i].has_point(p):
				set_weapon_mode(i);_set_picker(false);return
		if not panel_rect.has_point(p):_set_picker(false)

func _press(n:String,index:int,p:Vector2)->void:
	match n:
		"ENTER CAR","EXIT":vehicle_edge=true
		"CAM","LIGHT","MODE":vehicle_tool.emit(n)
		"jump":jump_edge=true
		"attack":attack_edge=true
		"aim":aim_toggle=not aim_toggle
		"weapon":
			gear_pointer=index;gear_press_time=0.0;gear_press_pos=p;gear_canceled=false
		"menu":_set_menu(true)
	queue_redraw()

func handle_touch(index:int,p:Vector2,pressed:bool,canceled:bool=false)->bool:
	if is_modal_open():
		if pressed and not canceled:_modal_press(p)
		return true
	if canceled:
		if roles.has(index):
			if roles[index]=="move":joystick_id=NO_POINTER;joy_value=Vector2.ZERO;joy_origin=_default_joy()
			if roles[index]=="look":look_id=NO_POINTER
			if roles[index]=="weapon":gear_pointer=NO_POINTER;gear_canceled=true
			roles.erase(index);queue_redraw()
		return true
	if pressed:
		if roles.has(index):return true
		var b:=_pick_button(p)
		if not b.is_empty():
			if b=="weapon" and gear_pointer!=NO_POINTER:return true
			roles[index]=b;_press(b,index,p);return true
		if vehicle_state not in ["foot","approach"]:
			if p.x>size.x*.30 and look_id==NO_POINTER:
				roles[index]="look";look_id=index
			return true
		var local_x := _side_x(p.x)-_safe.position.x
		if local_x<_safe.size.x*0.47 and p.y>=size.y*0.37 and joystick_id==NO_POINTER:
			roles[index]="move";joystick_id=index
			touch_origin=p
			joy_origin=Vector2(_side_x(_safe.position.x+clampf(local_x,RADIUS+16,_safe.size.x*.47-RADIUS)),clampf(p.y,_safe.position.y+RADIUS+18,_safe.end.y-RADIUS-18))
			joy_value=Vector2.ZERO;queue_redraw();return true
		if local_x>=_safe.size.x*0.40 and look_id==NO_POINTER:
			roles[index]="look";look_id=index;return true
		return false
	if not roles.has(index):return false
	var role:String=roles[index];roles.erase(index)
	if role=="move" and joystick_id==index:
		joystick_id=NO_POINTER;joy_origin=_default_joy();joy_value=Vector2.ZERO
	if role=="look" and look_id==index:look_id=NO_POINTER
	if role=="weapon" and gear_pointer==index:
		gear_pointer=NO_POINTER
		if not gear_canceled and gear_press_time<HOLD_GEAR and hit_rects.weapon.has_point(p):
			set_weapon_mode((weapon_mode+1)%WEAPON_NAMES.size())
	queue_redraw();return true

func _add_look(relative:Vector2,mouse:bool)->void:
	if driving_host:
		var sensitivity:float = driving_host.sensitivity if mouse else driving_host.touch_sensitivity
		if is_instance_valid(control_profile):
			sensitivity *= control_profile.look_sensitivity
			if mouse: sensitivity *= control_profile.mouse_sensitivity
		relative *= sensitivity
	look_sum += relative

func handle_drag(index:int,p:Vector2,relative:Vector2)->bool:
	if is_modal_open():return true
	if not roles.has(index):return false
	match String(roles[index]):
		"move":
			var v:Vector2=(p-touch_origin)/RADIUS
			var m:=minf(v.length(),1.0)
			joy_value=v.normalized()*clampf((m-DEAD)/(1.0-DEAD),0.0,1.0) if m>DEAD else Vector2.ZERO
			queue_redraw()
		"look":_add_look(relative,index == -100)
		"attack","jump":
			pass # An action finger never becomes a camera finger.
		"weapon":
			if not gear_canceled and (not hit_rects.weapon.has_point(p) or p.distance_to(gear_press_pos)>25.0):
				gear_canceled=true
				queue_redraw()
	return true

func _process(delta:float)->void:
	if gear_pointer!=NO_POINTER and not gear_canceled and not is_modal_open():
		gear_press_time+=delta
		queue_redraw()
		if gear_press_time>=HOLD_GEAR:_set_picker(true)

func _pad_event(event:InputEvent)->void:
	if event.device!=pad_id:
		if driving_host and event is InputEventJoypadButton and event.pressed and event.device in Input.get_connected_joypads():
			driving_host.driver.select_pad(event.device)
		else:
			return
	var on_foot := vehicle_state in ["foot", "approach"]
	if control_profile and on_foot and not is_modal_open() and not pad_blocked:
		if event is InputEventJoypadMotion:
			var binding: Dictionary = control_profile.pad.attack
			if binding.get("kind") == "axis" and event.axis == binding.axis:
				var strength: float = event.axis_value * int(binding.sign)
				if strength >= 0.5 and not _attack_axis_held:
					attack_edge = true
					_attack_axis_held = true
				elif strength <= 0.35:
					_attack_axis_held = false
		elif control_profile.event_matches(event, "attack"):
			attack_edge = true
		elif control_profile.event_matches(event, "weapon"):
			set_weapon_mode((weapon_mode + 1) % WEAPON_NAMES.size())
	if event is InputEventJoypadMotion:
		if not menu_open or event.axis!=JOY_AXIS_LEFT_Y:return
		if absf(event.axis_value)<0.35:menu_axis_held=false
		elif not menu_axis_held and absf(event.axis_value)>0.68:
			menu_axis_held=true
			menu_index=posmod(menu_index+int(signf(event.axis_value)),modal_rects.size())
			queue_redraw()
		return
	var button:int=event.button_index
	var jump_button:int = control_profile.pad.jump.get("button",-1) if control_profile else JOY_BUTTON_A
	if not event.pressed:
		if button==jump_button:_jump_pad_held=false
		return
	if (not driving_host and button==JOY_BUTTON_START) or (button==JOY_BUTTON_B and is_modal_open()):
		if picker_open:_set_picker(false)
		else:_set_menu(not menu_open)
		return
	if menu_open:
		match button:
			JOY_BUTTON_DPAD_UP:menu_index=posmod(menu_index-1,modal_rects.size())
			JOY_BUTTON_DPAD_DOWN:menu_index=posmod(menu_index+1,modal_rects.size())
			JOY_BUTTON_A:_modal_press(modal_rects.values()[menu_index].get_center())
		queue_redraw()
		return
	if is_modal_open() or pad_blocked:return
	if not driving_host and button==JOY_BUTTON_Y:
		vehicle_edge=vehicle_state=="drive" or (vehicle_state=="foot" and vehicle_near)
	elif vehicle_state=="drive" and not driving_host:
		match button:
			JOY_BUTTON_BACK:vehicle_tool.emit("CAM")
			JOY_BUTTON_DPAD_UP:vehicle_tool.emit("LIGHT")
			JOY_BUTTON_DPAD_RIGHT:vehicle_tool.emit("MODE")
	elif vehicle_state in ["foot","approach"] and button==jump_button:
		jump_edge=true
		_jump_pad_held=true

func _input(event:InputEvent)->void:
	if not _app_focused or _app_paused: return
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:return
	if driving_host:
		driving_host.hud.observe_input(event)
		if driving_host.modal:return
		# Let World handle the configured action before legacy foot shortcuts
		# (in particular E, previously also a jump key) consume it.
		if driving_host.has_method("_profile_action") and driving_host._profile_action(event) != "":
			return
		if event is InputEventMouse and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:return
		if not visible:
			if event is InputEventScreenTouch or event is InputEventScreenDrag:return
			if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:return
		if event is InputEventKey:
			var code:int=event.physical_keycode if event.physical_keycode else event.keycode
			if vehicle_state == "drive" or code in [KEY_ESCAPE,KEY_TAB,KEY_T,KEY_C,KEY_BACKSPACE]:return
		if event is InputEventScreenTouch or event is InputEventMouseButton:
			if event.pressed and driving_host.over_toolbar(event.position):return
	if is_instance_valid(graphics_overlay) and graphics_overlay.visible:return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_pad_event(event)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if handle_touch(event.index,event.position,event.pressed,event.canceled):get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if handle_drag(event.index,event.position,event.relative):get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT:
			if handle_touch(-100,event.position,event.pressed):get_viewport().set_input_as_handled()
		elif event.button_index==MOUSE_BUTTON_RIGHT:
			mouse_look=event.pressed and not is_modal_open();get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if not driving_host and mouse_look and not is_modal_open():_add_look(event.relative,true);get_viewport().set_input_as_handled()
		elif visible and handle_drag(-100,event.position,event.relative):get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var key:int=event.physical_keycode if event.physical_keycode!=0 else event.keycode
		if not event.pressed:
			_jump_keys.erase(key)
			return
		if event.echo:return
		if key==KEY_ESCAPE:
			if picker_open:_set_picker(false)
			else:_set_menu(not menu_open)
			get_viewport().set_input_as_handled();return
		if is_modal_open():get_viewport().set_input_as_handled();return
		if key==KEY_C:
			vehicle_edge=vehicle_state=="drive" or (vehicle_state=="foot" and vehicle_near);return
		if vehicle_state not in ["foot","approach"]:
			if key==KEY_BACKSPACE:reset_requested.emit()
			if vehicle_state=="drive":
				if key==KEY_V:vehicle_tool.emit("CAM")
				if key==KEY_L:vehicle_tool.emit("LIGHT")
				if key==KEY_M:vehicle_tool.emit("MODE")
			return
		var jump_key:int = bindings.keys.jump
		if key==jump_key or (not driving_host and key==KEY_E):
			jump_edge=true
			_jump_keys[key]=true
		elif key==bindings.keys.attack:attack_edge=true
		elif key==bindings.keys.weapon:set_weapon_mode((weapon_mode+1)%WEAPON_NAMES.size())
		elif key==bindings.keys.aim and weapon_mode in [1,2]:aim_toggle=not aim_toggle;queue_redraw()
		elif key==KEY_BACKSPACE:reset_requested.emit()

func _stick(x:int,y:int)->Vector2:
	var raw:=Vector2(Input.get_joy_axis(pad_id,x),Input.get_joy_axis(pad_id,y))
	if control_profile:
		var right := x == JOY_AXIS_RIGHT_X
		var dz:float = control_profile.right_deadzone if right else (driving_host.driver.deadzone if driving_host else control_profile.left_deadzone)
		var gain:float = control_profile.right_stick_sensitivity if right else control_profile.left_stick_sensitivity
		return raw.normalized()*control_profile.axis_value(minf(raw.length(),1.0),dz,gain)
	var zone:float=driving_host.driver.deadzone if driving_host else 0.15
	return raw.normalized()*clampf((raw.length()-zone)/(1.0-zone),0,1)

func sample_controls()->Dictionary:
	# Desktop shift accelerates keyboard only. Touch speed comes from magnitude,
	# so it never applies the same speed multiplier twice in the controller.
	if is_modal_open() or not _app_focused or _app_paused:
		return {"move":Vector2.ZERO,"look_delta":Vector2.ZERO,"sprint":false,"jump_pressed":false,"jump_held":false,"parkour_pressed":false,"aim":false,"attack_pressed":false,"weapon_mode":weapon_mode}
	# Keep programmatic direct weapon changes compatible and reconcile stale aim.
	if weapon_mode!=_previous_weapon:
		weapon_mode=clampi(weapon_mode,0,WEAPON_NAMES.size()-1)
		_previous_weapon=weapon_mode;aim_toggle=false;attack_edge=false;queue_redraw()
	var keys := bindings.keys if vehicle_state in ["foot","approach"] else bindings.DEFAULTS
	var k:=Vector2(float(Input.is_physical_key_pressed(keys.right) or Input.is_physical_key_pressed(KEY_RIGHT))-float(Input.is_physical_key_pressed(keys.left) or Input.is_physical_key_pressed(KEY_LEFT)),float(Input.is_physical_key_pressed(keys.back) or Input.is_physical_key_pressed(KEY_DOWN))-float(Input.is_physical_key_pressed(keys.forward) or Input.is_physical_key_pressed(KEY_UP)))
	if keyboard_blocked:
		if k.length_squared()==0.0:keyboard_blocked=false
		k=Vector2.ZERO
	var keyboard:=k.length_squared()>0.0
	var sprint_key:=keyboard and Input.is_physical_key_pressed(keys.sprint)
	# WASD walks without Shift on desktop, full run on Shift. Mobile uses exact stick.
	var v:Vector2=k.normalized()*(1.0 if sprint_key else 0.68) if keyboard else joy_value
	var data:Dictionary={"move":v,"look_delta":look_sum.limit_length(500.0),"sprint":sprint_key,"jump_pressed":jump_edge,"jump_held":vehicle_state in ["foot","approach"] and (roles.values().has("jump") or not _jump_keys.is_empty() or (_jump_pad_held and not pad_blocked)),"parkour_pressed":false,"aim":aim_toggle and weapon_mode in [1,2],"attack_pressed":attack_edge,"weapon_mode":weapon_mode}
	data.vehicle_press=vehicle_edge
	data.steer=clampf(k.x+float(roles.values().has("RIGHT"))-float(roles.values().has("LEFT")),-1.,1.)
	data.gas=maxf(-k.y,float(roles.values().has("GAS")));data.brake=maxf(k.y,float(roles.values().has("BRAKE")))
	data.handbrake=float(vehicle_state=="drive" and (roles.values().has("HANDBRAKE") or Input.is_physical_key_pressed(KEY_SPACE)))
	if pad_id>=0:
		var left:=_stick(JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y)
		var right:=_stick(JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y)
		var zone:float=driving_host.driver.trigger_zone if driving_host else 0.05
		var gas:=clampf((Input.get_joy_axis(pad_id,JOY_AXIS_TRIGGER_RIGHT)-zone)/(1.0-zone),0,1)
		var brake:=clampf((Input.get_joy_axis(pad_id,JOY_AXIS_TRIGGER_LEFT)-zone)/(1.0-zone),0,1)
		var a:=Input.is_joy_button_pressed(pad_id,JOY_BUTTON_A)
		if pad_blocked:
			pad_blocked=not (left.is_zero_approx() and right.is_zero_approx() and gas==0 and brake==0 and not a)
		else:
			var speed:float=driving_host.pad_sensitivity if driving_host else 1.0
			data.look_delta+=right*minf(get_process_delta_time(),0.05)*640.0*speed
			if vehicle_state=="drive":
				if absf(left.x)>absf(data.steer):data.steer=left.x
				data.gas=maxf(data.gas,gas)
				data.brake=maxf(data.brake,brake)
				data.handbrake=maxf(data.handbrake,float(a))
			else:
				if left.length_squared()>v.length_squared():data.move=left
				if control_profile and weapon_mode in [1,2]:
					data.aim = data.aim or control_profile.pad_action_pressed(pad_id, "aim")
	look_sum=Vector2.ZERO;jump_edge=false;attack_edge=false;vehicle_edge=false
	return data

func release_all()->void:
	# Closing the parent pause panel also closes its input-capturing graphics overlay.
	if is_instance_valid(graphics_overlay) and graphics_overlay.visible:
		graphics_overlay.hide()
	var old_menu:=menu_open
	var old_modal:=is_modal_open()
	_clear_gameplay();menu_open=false;picker_open=false;modal_rects.clear()
	if old_menu:menu_changed.emit(false)
	if old_modal:modal_changed.emit(false)
	queue_redraw()

func _notification(what:int)->void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT: _app_focused = false
		NOTIFICATION_APPLICATION_FOCUS_IN: _app_focused = true
		NOTIFICATION_APPLICATION_PAUSED: _app_paused = true
		NOTIFICATION_APPLICATION_RESUMED: _app_paused = false
	if what==NOTIFICATION_APPLICATION_PAUSED or what==NOTIFICATION_APPLICATION_FOCUS_OUT:
		_clear_gameplay()
		queue_redraw()

func _center_text(value:String,p:Vector2,font_size:int,color:Color)->void:
	var tw:=_bold.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
	var baseline:=(_bold.get_ascent(font_size)-_bold.get_descent(font_size))*0.5
	draw_string(_bold,p+Vector2(-tw/2.0,baseline),value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,color)

func _left_text(value:String,p:Vector2,font_size:int,color:Color)->void:
	draw_string(font,p,value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,color)

func _line(a:Vector2,b:Vector2,col:Color,width:float=2.3)->void:
	draw_line(a,b,col,width,true)

func _disc(c:Vector2,r:float,color:Color)->void:
	draw_circle(c,r,color,true,-1,true)

func _ring(c:Vector2,r:float,color:Color,width:float=1.5)->void:
	draw_arc(c,r,0,TAU,64,color,width,true)

func _limb(points:PackedVector2Array,width:float,fg:Color)->void:
	draw_polyline(points,fg,width,true)
	for point in points:
		_disc(point,width*.5,fg)

func _leap(fg:Color)->void:
	# Local coordinates, facing right, rear leg extended.
	_disc(Vector2(6,-16),4.8,fg)
	_limb([Vector2(2,-8),Vector2(-5,3)],9,fg)
	_limb([Vector2(-5,3),Vector2(8,0),Vector2(14,10)],5.4,fg)
	_limb([Vector2(-5,3),Vector2(-13,13),Vector2(-23,11)],5,fg)
	_limb([Vector2(2,-8),Vector2(10,-6),Vector2(18,-14)],4.3,fg)
	_limb([Vector2(1,-8),Vector2(-10,-9),Vector2(-17,-2)],4.3,fg)

func _fist(fg:Color,cut:Color)->void:
	draw_colored_polygon([Vector2(-14,-4),Vector2(14,-4),Vector2(13,5),Vector2(7,11),
		Vector2(7,16),Vector2(-9,16),Vector2(-9,11),Vector2(-15,4)],fg)
	for i in 4:
		var x:=float(i*7-11)
		_limb([Vector2(x,[-10,-14,-13,-10][i]),Vector2(x,-3)],5.6,fg)
	_limb([Vector2(-15,2),Vector2(-8,-3),Vector2(1,-1)],9,cut)
	_limb([Vector2(-16,3),Vector2(-8,-2),Vector2(0,0)],5.5,fg)
	_line(Vector2(-10,11),Vector2(9,11),cut,1.8)

func _action(n:String,c:Vector2,radius:float)->void:
	var pressed:=roles.values().has(n)
	var active:=pressed or (n=="aim" and aim_toggle)
	var contextual:=n=="jump" and jump_context!="JUMP"
	var alpha:=_touch_alpha(n)
	var fg:=Color(INK,alpha) if active else Color(LIGHT,alpha)
	var local_scale:=action_scale*float(touch_scales.get(n,1.0))
	var r:=(radius-(3.0 if pressed else 0.0))*local_scale
	_disc(c+Vector2.DOWN*3,r+1,Color(INK,.32*alpha))
	_disc(c,r,Color(ACCENT,alpha) if active else Color(INK,.81*alpha))
	_ring(c,r-1,Color(LIGHT,.92*alpha if active else .6*alpha))
	if active:_ring(c,r+4,Color(ACCENT,.8*alpha),2.5)
	var sweep:=1.36 if contextual or active else .81
	draw_arc(c,r-3,-PI*.5-sweep,-PI*.5+sweep,36,fg if active else Color(ACCENT,alpha),4,true)
	var title:="ПРИЦЕЛ"
	var icon:=c+Vector2.UP*8*local_scale
	draw_set_transform(icon,-0.2 if n=="attack" else 0.0,Vector2.ONE*local_scale)
	match n:
		"jump":
			_leap(fg)
			title=get_jump_label()
		"attack":
			_fist(fg,ACCENT if active else INK)
			title="УДАР" if weapon_mode==0 else "АТАКА"
		"aim":
			_ring(Vector2.ZERO,11,fg,2.4)
			_disc(Vector2.ZERO,2.4,fg)
			for v in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]:
				_line(v*7,v*17,fg,2.4)
	draw_set_transform(Vector2.ZERO)
	var px:=15 if title.length()<=7 else 12
	var limit:=r*1.52
	var width:=_bold.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	draw_set_transform(c+Vector2.DOWN*18*local_scale,0,Vector2(minf(local_scale,limit/width),local_scale))
	_center_text(title,Vector2.ZERO,px,fg)
	draw_set_transform(Vector2.ZERO)

func _menu_icon()->void:
	if driving_host:return
	var r:=Rect2(buttons.menu-Vector2(23,21),Vector2(46,42))
	draw_style_box(_gear_style,r)
	var c:Vector2=buttons.menu
	if menu_open:
		_line(c+Vector2(-7,-7),c+Vector2(7,7),LIGHT)
		_line(c+Vector2(-7,7),c+Vector2(7,-7),LIGHT)
	else:
		_line(c+Vector2(-4,-9),c+Vector2(-4,9),LIGHT,3.0)
		_line(c+Vector2(4,-9),c+Vector2(4,9),LIGHT,3.0)

func _gear()->void:
	var c:Vector2=buttons.weapon
	var held:=gear_pointer!=NO_POINTER and not gear_canceled
	var a:=c-Vector2(36,0)
	draw_style_box(_slot_style,Rect2(c-Vector2(60,30),Vector2(120,60)))
	# Four indexed slots around the current loadout.
	for i in 4:
		var start:=i*PI*.5-PI*.5
		draw_arc(a,18,start+.1,start+PI*.5-.1,14,ACCENT if i==weapon_mode else Color(LIGHT,.38),3,true)
	_center_text(str(weapon_mode+1),a,19,LIGHT)
	if held:
		draw_arc(a,22,-PI*.5,TAU*gear_press_time/HOLD_GEAR-PI*.5,48,ACCENT,3.8,true)
	_center_text(WEAPON_NAMES[weapon_mode],c+Vector2(22,-3),12 if weapon_mode in [1,2] else 15,LIGHT)
	for i in 3:
		_disc(c+Vector2(15+i*7,12),1.6,ACCENT if held else SOFT)

func _draw_modal()->void:
	draw_rect(Rect2(Vector2.ZERO,size),Color(INK,0.62),true)
	draw_style_box(_panel_style,panel_rect)
	if menu_open:
		draw_string(_bold,panel_rect.position+Vector2(24,43),"ПАУЗА",HORIZONTAL_ALIGNMENT_LEFT,-1,25,LIGHT)
		_left_text("Riverside Works",panel_rect.position+Vector2(24,62),12,MUTED)
		var labels:Dictionary={"resume":"Продолжить","quality":"Графика","metrics":"Статистика","reset":"К контрольной точке","lab":"Автополигон"}
		var vals:Dictionary={"resume":"","quality":quality_status+"  >","metrics":"Вкл." if stats_status else "Выкл.","reset":">","lab":">"}
		for key in modal_rects:
			var r:Rect2=modal_rects[key]
			var active:bool=key==modal_rects.keys()[menu_index]
			var fg:=INK if active else LIGHT
			draw_style_box(_active_style if active else _row_style,r)
			_left_text(labels[key],r.position+Vector2(15,33),16,fg)
			var value:String=vals[key]
			var sw:=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
			_left_text(value,r.position+Vector2(r.size.x-sw-15,33),13,INK if active else MUTED)
		_left_text("Motion: Kevin Iglesias · Quaternius CC0 · CMU",panel_rect.position+Vector2(24,388),11,MUTED)
		_left_text("Ready clips · keviniglesias.com · mocap.cs.cmu.edu",panel_rect.position+Vector2(24,406),10,MUTED)
		_menu_icon()
	elif picker_open:
		draw_string(_bold,panel_rect.position+Vector2(16,32),"СНАРЯЖЕНИЕ",HORIZONTAL_ALIGNMENT_LEFT,-1,19,LIGHT)
		for i in range(4):
			var r:Rect2=modal_rects["slot_%d"%i]
			draw_style_box(_active_style if i==weapon_mode else _row_style,r)
			_left_text(GEAR_LABELS[i],r.position+Vector2(16,27),16,INK if i==weapon_mode else LIGHT)
			if i==weapon_mode:_center_text("ВЫБРАНО",r.position+Vector2(r.size.x-39,22),11,INK)

# Screen-space cue uses exactly the stick's active direction and the same
# analog sprint threshold as the controller. No extra gameplay state or polling.
func get_sprint_arc()->Dictionary:
	var visible:=joystick_id!=NO_POINTER and not is_modal_open() and not (aim_toggle and weapon_mode in [1,2]) and PLAYER_CONTROLLER.is_analog_sprint(joy_value.length())
	var center:=joy_value.angle() if visible else 0.0
	return {"visible":visible,"center_angle":center,"sweep":SPRINT_ARC_SWEEP,"start_angle":center-SPRINT_ARC_SWEEP*.5,"end_angle":center+SPRINT_ARC_SWEEP*.5}

func _draw()->void:
	if font==null or buttons.is_empty():return
	if is_modal_open():
		_draw_modal();return
	for n in car_buttons():
		var r:Rect2=car_rect[n]
		var alpha:=_touch_alpha(n)
		var pressed:=roles.values().has(n)
		var bg:=ACCENT if pressed else INK
		var border:=ACCENT if pressed else Color(LIGHT,.6)
		draw_style_box(_style(Color(bg,alpha),-0.18,Color(border,alpha)),r)
		var cap:String={"LEFT":"◀","RIGHT":"▶","HANDBRAKE":"РУЧН.","GAS":"ГАЗ","BRAKE":"СТОП","CAM":"ВИД","LIGHT":"СВЕТ","MODE":"РЕЖИМ"}.get(n,n)
		if n=="EXIT" or n=="ENTER CAR":
			cap="Выйти" if n=="EXIT" else "Сесть"
			if not OS.has_feature("mobile"):cap+= " · Y" if pad_id>=0 else " · C"
		_center_text(cap,r.get_center(),16,Color(INK,alpha) if pressed else Color(LIGHT,alpha))
	if vehicle_state not in ["foot","approach"]:
		_menu_icon()
		return
	_draw_stick()
	_action("jump",buttons.jump,BTN_RADIUS)
	_action("attack",buttons.attack,46)
	if weapon_mode in [1,2]:_action("aim",buttons.aim,43)
	var slot_scale:=action_scale*float(touch_scales.get("weapon",1.0))
	draw_set_transform(buttons.weapon*(1.0-slot_scale),0,Vector2.ONE*slot_scale)
	_gear()
	draw_set_transform(Vector2.ZERO)
	_menu_icon()
	if aim_toggle or weapon_mode in [1,2]:
		var c:=size*.5
		for v in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]:
			_line(c+v*4,c+v*13,INK,3.4)
			_line(c+v*5,c+v*12,LIGHT,1.5)

func _draw_stick()->void:
	var c:=joy_origin
	var active:=joystick_id!=NO_POINTER
	var knob:=c+joy_value*(RADIUS-32)
	var strength:=joy_value.length()
	_disc(c,RADIUS,Color(INK,.54 if active else .43))
	_ring(c,RADIUS,Color(LIGHT,.57))
	if active:
		for i in 16:
			if i%4==0:continue
			var tick:=Vector2.from_angle(i*TAU/16)
			_line(c+tick*54,c+tick*59,Color(LIGHT,.5),1.6)
	for i in 4:
		var a:=i*PI*.5
		var axis:=Vector2.from_angle(a)
		var d:=axis.orthogonal()
		var p:=c+axis*(RADIUS-8)
		var tint:=ACCENT if joy_value.dot(axis)>.42 else Color(LIGHT,.88)
		draw_arc(c,RADIUS-5,a+.23,a+PI*.5-.23,18,Color(LIGHT,.36),2,true)
		draw_polyline([p-axis*5-d*7,p,p-axis*5+d*7],tint,2.8,true)
	if strength>.05:
		var arc:=get_sprint_arc()
		var sweep:=SPRINT_ARC_SWEEP*.5 if arc.visible else .2+strength*.42
		draw_arc(c,RADIUS+4,joy_value.angle()-sweep,joy_value.angle()+sweep,36,ACCENT,6 if arc.visible else 3,true)
		if arc.visible:
			var forward:=joy_value.normalized()
			var side:=forward.orthogonal()
			var tip:=c+forward*(RADIUS+14)
			draw_polyline([tip-forward*6-side*8,tip,tip-forward*6+side*8],ACCENT,3.5,true)
		_line(c,knob,Color(ACCENT,.65),11)
		_disc(c,5.5,ACCENT)
	_disc(knob+Vector2.DOWN*4,32,Color(INK,.48))
	_disc(knob,31,INK)
	_disc(knob,28,ACCENT if active else LIGHT)
	_ring(knob,24,Color(INK,.28),1)
	# Slashed U echoes the wordmark.
	draw_set_transform(knob)
	draw_colored_polygon([Vector2(-10,-11),Vector2(-3,-11),Vector2(-7,5),Vector2(0,5),
		Vector2(5,-11),Vector2(12,-11),Vector2(7,6),Vector2(1,11),Vector2(-9,11),Vector2(-13,6)],INK)
	_line(Vector2(-16,6),Vector2(16,-6),ACCENT if active else LIGHT,2.2)
	draw_set_transform(Vector2.ZERO)
