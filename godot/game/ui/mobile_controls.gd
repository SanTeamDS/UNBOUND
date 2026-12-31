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
const RADIUS:=70.0
const SPRINT_ARC_SWEEP:=PI*0.70
const DEAD:=0.09
const BTN_RADIUS:=42.0
const NO_POINTER:=-9999
const HOLD_GEAR:=0.46
const WEAPON_NAMES=["UNARMED","ONE HAND","TWO HAND","KNIFE"]
const GEAR_LABELS=["Hands","One hand","Two hands","Knife (mockup)"]
const INK:=Color(0.022,0.045,0.065,0.82)
const BACK:=Color(0.028,0.05,0.062,0.98)
const SOFT:=Color(0.88,0.95,0.96,0.82)
const LIGHT:=Color(0.97,0.99,1.0,0.96)
const MUTED:=Color(0.57,0.68,0.72,0.98)
const ACCENT:=Color(0.46,0.89,0.78,1.0)
var vehicle_state:="foot"
var vehicle_near:=false
var vehicle_edge:=false
var driving_host: Node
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
var aim_toggle:=false
var weapon_mode:=0
var mouse_look:=false
var menu_open:=false
var picker_open:=false
var jump_context:="JUMP"
var quality_status:="HIGH"
var stats_status:=false
var font:Font
var gear_press_time:=0.0
var gear_pointer:=NO_POINTER
var gear_press_pos:=Vector2.ZERO
var gear_canceled:=false
var keyboard_blocked:=false
var pad_blocked:=true
var pad_id:=-1
var menu_index:=0
var menu_axis_held:=false
var panel_rect:=Rect2()
var modal_rects:Dictionary={}
var _previous_weapon:=0
var _panel_style:StyleBoxFlat
var _row_style:StyleBoxFlat
var _active_style:StyleBoxFlat
var _gear_style:StyleBoxFlat

func _ready()->void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	process_mode=Node.PROCESS_MODE_ALWAYS
	font=ThemeDB.fallback_font
	_panel_style=_style(BACK,18,Color(0.69,0.88,0.90,0.22))
	_row_style=_style(Color(0.22,0.32,0.35,0.56),10,Color(0.67,0.82,0.84,0.12))
	_active_style=_style(Color(0.10,0.42,0.37,0.88),10,Color(0.46,0.89,0.78,0.68))
	_gear_style=_style(INK,22,Color(0.86,0.94,0.95,0.34))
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

func _style(bg:Color,radius:int,border:Color)->StyleBoxFlat:
	var st:=StyleBoxFlat.new()
	st.bg_color=bg;st.set_corner_radius_all(radius)
	st.set_border_width_all(1);st.border_color=border
	st.anti_aliasing=true
	return st

func _default_joy()->Vector2:
	return Vector2(132,size.y-131)

func _layout()->void:
	# All dimensions are canvas logical pixels; height/width independent safe anchors.
	var w:=maxf(size.x,1.0);var h:=maxf(size.y,1.0)
	car_rect={"LEFT":Rect2(34,h-137,86,74),"RIGHT":Rect2(132,h-137,86,74),"BRAKE":Rect2(w-247,h-141,94,78),"GAS":Rect2(w-135,h-160,98,97),"EXIT":Rect2(w-148,82,110,52),"CAM":Rect2(w-246,82,88,52),"LIGHT":Rect2(w-344,82,88,52),"MODE":Rect2(w-442,82,88,52),"HANDBRAKE":Rect2(w-345,h-141,88,78),"ENTER CAR":Rect2(w-438,h-141,142,58)}
	buttons={
		"jump":Vector2(w-92,h-112),
		"attack":Vector2(w-96,h-231),
		"aim":Vector2(w-211,h-227),
		"weapon":Vector2(w-217,h-105),
		"menu":Vector2(w-45,43)
	}
	hit_rects={
		"weapon":Rect2(buttons.weapon-Vector2(66,36),Vector2(132,72)),
		"menu":Rect2(buttons.menu-Vector2(30,27),Vector2(60,54))
	}
	if joystick_id==NO_POINTER:joy_origin=_default_joy()
	if menu_open or picker_open:_layout_modal()
	queue_redraw()

func _layout_modal()->void:
	modal_rects.clear()
	if menu_open:
		panel_rect=Rect2(size*0.5-Vector2(210,218),Vector2(420,436))
		var x:=panel_rect.position.x+20
		for i in range(5):
			var keys:=["resume","quality","metrics","reset","lab"]
			modal_rects[keys[i]]=Rect2(Vector2(x,panel_rect.position.y+72+i*59),Vector2(380,51))
	elif picker_open:
		var w:=316.0;var h:=250.0
		panel_rect=Rect2(Vector2(size.x-w-35,size.y-h-65),Vector2(w,h))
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
		if _visible_action(n) and p.distance_to(buttons[n])<=52.0:return n
	return ""

func set_jump_context(label:String)->void:
	var v:=label.strip_edges().to_upper()
	if v.is_empty():v="JUMP"
	if v not in ["JUMP","VAULT","CLIMB","MANTLE","SLIDE","GRAB"]:v="JUMP"
	if jump_context!=v:jump_context=v;queue_redraw()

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
	pad_blocked=true
	menu_axis_held=false
	roles.clear();joystick_id=NO_POINTER;look_id=NO_POINTER
	joy_value=Vector2.ZERO;look_sum=Vector2.ZERO
	joy_origin=_default_joy();touch_origin=Vector2.ZERO
	jump_edge=false;attack_edge=false;vehicle_edge=false;aim_toggle=false;mouse_look=false
	_jump_keys.clear();_jump_pad_held=false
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
		if p.x<size.x*0.47 and p.y>=size.y*0.37 and joystick_id==NO_POINTER:
			roles[index]="move";joystick_id=index
			touch_origin=p
			joy_origin=Vector2(clampf(p.x,RADIUS+16,size.x*.47-RADIUS),clampf(p.y,RADIUS+18,size.y-RADIUS-18))
			joy_value=Vector2.ZERO;queue_redraw();return true
		if p.x>=size.x*0.40 and look_id==NO_POINTER:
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

func handle_drag(index:int,p:Vector2,relative:Vector2)->bool:
	if is_modal_open():return true
	if not roles.has(index):return false
	match String(roles[index]):
		"move":
			var v:Vector2=(p-touch_origin)/RADIUS
			var m:=minf(v.length(),1.0)
			joy_value=v.normalized()*clampf((m-DEAD)/(1.0-DEAD),0.0,1.0) if m>DEAD else Vector2.ZERO
			queue_redraw()
		"look":look_sum+=relative
		"attack","jump":
			pass # An action finger never becomes a camera finger.
		"weapon":
			if not hit_rects.weapon.has_point(p) or p.distance_to(gear_press_pos)>25.0:gear_canceled=true
	return true

func _process(delta:float)->void:
	if gear_pointer!=NO_POINTER and not gear_canceled and not is_modal_open():
		gear_press_time+=delta
		if gear_press_time>=HOLD_GEAR:_set_picker(true)

func _pad_event(event:InputEvent)->void:
	if event.device!=pad_id:return
	if event is InputEventJoypadMotion:
		if not menu_open or event.axis!=JOY_AXIS_LEFT_Y:return
		if absf(event.axis_value)<0.35:menu_axis_held=false
		elif not menu_axis_held and absf(event.axis_value)>0.68:
			menu_axis_held=true
			menu_index=posmod(menu_index+int(signf(event.axis_value)),modal_rects.size())
			queue_redraw()
		return
	var button:int=event.button_index
	if not event.pressed:
		if button==JOY_BUTTON_A:_jump_pad_held=false
		return
	if button==JOY_BUTTON_START or (button==JOY_BUTTON_B and is_modal_open()):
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
	if button==JOY_BUTTON_Y:
		vehicle_edge=vehicle_state=="drive" or (vehicle_state=="foot" and vehicle_near)
	elif vehicle_state=="drive":
		match button:
			JOY_BUTTON_BACK:vehicle_tool.emit("CAM")
			JOY_BUTTON_DPAD_UP:vehicle_tool.emit("LIGHT")
			JOY_BUTTON_DPAD_RIGHT:vehicle_tool.emit("MODE")
	elif vehicle_state in ["foot","approach"] and button==JOY_BUTTON_A:
		jump_edge=true
		_jump_pad_held=true

func _input(event:InputEvent)->void:
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:return
	if driving_host:
		if driving_host.modal:return
		if not visible:
			if event is InputEventScreenTouch or event is InputEventScreenDrag:return
			if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:return
		if event is InputEventKey:
			var code:int=event.physical_keycode if event.physical_keycode else event.keycode
			if code in [KEY_ESCAPE,KEY_TAB,KEY_T,KEY_C,KEY_BACKSPACE]:return
		if event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_Y,JOY_BUTTON_START,JOY_BUTTON_BACK]:return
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
		if mouse_look and not is_modal_open():look_sum+=event.relative;get_viewport().set_input_as_handled()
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
		match key:
			KEY_SPACE,KEY_E:
				jump_edge=true
				_jump_keys[key]=true
			KEY_F:
				attack_edge=true
			KEY_Q:set_weapon_mode((weapon_mode+1)%WEAPON_NAMES.size())
			KEY_R:
				if weapon_mode in [1,2]:aim_toggle=not aim_toggle;queue_redraw()
			KEY_BACKSPACE:reset_requested.emit()

func _stick(x:int,y:int)->Vector2:
	var raw:=Vector2(Input.get_joy_axis(pad_id,x),Input.get_joy_axis(pad_id,y))
	var zone:float=driving_host.driver.deadzone if driving_host else 0.15
	return raw.normalized()*clampf((raw.length()-zone)/(1.0-zone),0,1)

func sample_controls()->Dictionary:
	# Desktop shift accelerates keyboard only. Touch speed comes from magnitude,
	# so it never applies the same speed multiplier twice in the controller.
	if is_modal_open():
		return {"move":Vector2.ZERO,"look_delta":Vector2.ZERO,"sprint":false,"jump_pressed":false,"jump_held":false,"parkour_pressed":false,"aim":false,"attack_pressed":false,"weapon_mode":weapon_mode}
	# Keep programmatic direct weapon changes compatible and reconcile stale aim.
	if weapon_mode!=_previous_weapon:
		weapon_mode=clampi(weapon_mode,0,WEAPON_NAMES.size()-1)
		_previous_weapon=weapon_mode;aim_toggle=false;attack_edge=false;queue_redraw()
	var k:=Vector2(float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))-float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))-float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	if keyboard_blocked:
		if k.length_squared()==0.0:keyboard_blocked=false
		k=Vector2.ZERO
	var keyboard:=k.length_squared()>0.0
	var sprint_key:=keyboard and Input.is_physical_key_pressed(KEY_SHIFT)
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
			data.look_delta+=right*minf(get_process_delta_time(),0.05)*640.0
			if vehicle_state=="drive":
				if absf(left.x)>absf(data.steer):data.steer=left.x
				data.gas=maxf(data.gas,gas)
				data.brake=maxf(data.brake,brake)
				data.handbrake=maxf(data.handbrake,float(a))
			elif left.length_squared()>v.length_squared():
				data.move=left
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
	if what==NOTIFICATION_APPLICATION_PAUSED or what==NOTIFICATION_APPLICATION_FOCUS_OUT:
		_clear_gameplay()
		queue_redraw()

func _center_text(value:String,p:Vector2,font_size:int,color:Color)->void:
	var tw:=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
	draw_string(font,p+Vector2(-tw/2.0,font_size*.36),value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,color)

func _left_text(value:String,p:Vector2,font_size:int,color:Color)->void:
	draw_string(font,p,value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,color)

func _line(a:Vector2,b:Vector2,col:Color,width:float=2.3)->void:
	draw_line(a,b,col,width,true)

func _action(n:String,c:Vector2,radius:float)->void:
	var selected:=n=="aim" and aim_toggle
	var pressed:=roles.values().has(n)
	var color:Color=Color(0.08,0.27,0.26,0.86) if selected or pressed else INK
	var contextual:=n=="jump" and jump_context!="JUMP"
	var stroke:Color=ACCENT if selected or pressed or contextual else SOFT
	draw_circle(c,radius,color,true,-1,true)
	draw_arc(c,radius-1.0,0,TAU,64,stroke,1.6,true)
	if contextual or pressed:draw_arc(c,radius-5.0,-PI*.5,PI*.5,32,ACCENT,2.4,true)
	if n=="jump":
		# Universal upward arrow; context label describes the actual action.
		_line(c+Vector2(-10,1),c+Vector2(0,-10),LIGHT,2.7)
		_line(c+Vector2(0,-10),c+Vector2(10,1),LIGHT,2.7)
		_line(c+Vector2(0,-9),c+Vector2(0,12),LIGHT,2.7)
		_center_text(jump_context,c+Vector2(0,radius+15),13,ACCENT if contextual else LIGHT)
	elif n=="attack":
		# Abstract action marker, not a physical weapon image.
		draw_arc(c,12,0,TAU,32,LIGHT,2.0,true)
		draw_circle(c,2.7,LIGHT,true,-1,true)
		for vec in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]:
			_line(c+vec*16,c+vec*21,LIGHT)
		_center_text("PUNCH" if weapon_mode==0 else "ATTACK",c+Vector2(0,radius+14),12,LIGHT)
	elif n=="aim":
		draw_arc(c,11,0,TAU,32,LIGHT,2.0,true)
		for v in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]:_line(c+v*5,c+v*15,LIGHT,1.8)
		_center_text("AIM",c+Vector2(0,radius+14),12,ACCENT if selected else LIGHT)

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
	var r:=Rect2(c-Vector2(61,25),Vector2(122,50))
	draw_style_box(_gear_style,r)
	var p:=c+Vector2(-43,0)
	# Compact 4-way icon with selected item indicated through mode label.
	for i in range(4):
		var at:=p+Vector2(float(i%2)*8.0,float(i/2)*8.0)-Vector2(4,4)
		draw_circle(at,2.3,ACCENT if weapon_mode==i else SOFT,true,-1,true)
	_center_text(WEAPON_NAMES[weapon_mode],c+Vector2(7,-2),12,LIGHT)
	_center_text("HOLD TO SELECT",c+Vector2(7,12),10,MUTED)

func _draw_modal()->void:
	draw_rect(Rect2(Vector2.ZERO,size),Color(0.01,0.03,0.045,0.53),true)
	draw_style_box(_panel_style,panel_rect)
	if menu_open:
		_left_text("Пауза",panel_rect.position+Vector2(24,43),21,LIGHT)
		_left_text("Riverside Works",panel_rect.position+Vector2(24,62),12,MUTED)
		var labels:Dictionary={"resume":"Продолжить","quality":"Графика","metrics":"Статистика","reset":"К контрольной точке","lab":"Автополигон"}
		var vals:Dictionary={"resume":"","quality":quality_status+"  >","metrics":"Вкл." if stats_status else "Выкл.","reset":">","lab":">"}
		for key in modal_rects:
			var r:Rect2=modal_rects[key]
			draw_style_box(_active_style if key==modal_rects.keys()[menu_index] else _row_style,r)
			_left_text(labels[key],r.position+Vector2(15,33),16,LIGHT)
			var value:String=vals[key]
			var sw:=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
			_left_text(value,r.position+Vector2(r.size.x-sw-15,33),13,ACCENT if key!="reset" else MUTED)
		_left_text("Motion: Kevin Iglesias · Quaternius CC0 · CMU",panel_rect.position+Vector2(24,388),11,MUTED)
		_left_text("Ready clips · keviniglesias.com · mocap.cs.cmu.edu",panel_rect.position+Vector2(24,406),10,MUTED)
		_menu_icon()
	elif picker_open:
		_left_text("SELECT EQUIPMENT",panel_rect.position+Vector2(16,32),15,LIGHT)
		for i in range(4):
			var r:Rect2=modal_rects["slot_%d"%i]
			draw_style_box(_active_style if i==weapon_mode else _row_style,r)
			_left_text(GEAR_LABELS[i],r.position+Vector2(16,27),16,LIGHT)
			if i==weapon_mode:_center_text("ACTIVE",r.position+Vector2(r.size.x-35,22),11,ACCENT)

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
		var r:Rect2=car_rect[n];draw_style_box(_active_style if roles.values().has(n) else _panel_style,r)
		var cap:String={"LEFT":"◀","RIGHT":"▶","HANDBRAKE":"HAND"}.get(n,n)
		if n=="EXIT" or n=="ENTER CAR":
			cap="Выйти" if n=="EXIT" else "Сесть"
			if not OS.has_feature("mobile"):cap+= " · Y" if pad_id>=0 else " · C"
		_center_text(cap,r.get_center()-Vector2(0,5 if n=="BRAKE" else 0),16,LIGHT)
		if n=="BRAKE":_center_text("AT STOP: TAP R",r.get_center()+Vector2(0,12),10,MUTED)
	if vehicle_state not in ["foot","approach"]:
		_menu_icon()
		return
	var active:=joystick_id!=NO_POINTER
	var opacity:=1.0 if active else .62
	draw_circle(joy_origin,RADIUS,Color(.025,.05,.07,.63*opacity),true,-1,true)
	draw_circle(joy_origin,RADIUS*.72,Color(.12,.25,.27,.15*opacity),true,-1,true)
	draw_arc(joy_origin,RADIUS-1,0,TAU,64,Color(.69,.85,.85,.68*opacity),1.8,true)
	for a in [0.,PI*.5,PI,PI*1.5]:
		var v:=Vector2.from_angle(a);_line(joy_origin+v*(RADIUS-11),joy_origin+v*(RADIUS-4),Color(.55,.78,.77,.6*opacity),1.6)
	var knob:=joy_origin+joy_value*RADIUS*.69
	draw_circle(knob,24.5,Color(.78,.89,.90,.63*opacity),true,-1,true)
	draw_arc(knob,24.0,0,TAU,32,Color(.96,.99,1.0,.62*opacity),1.2,true)
	var sprint_arc:=get_sprint_arc()
	if sprint_arc.visible:
		draw_arc(joy_origin,RADIUS-2,sprint_arc.start_angle,sprint_arc.end_angle,24,ACCENT,2.8,true)
	_action("jump",buttons.jump,42.0)
	_action("attack",buttons.attack,42.0)
	if weapon_mode in [1,2]:_action("aim",buttons.aim,36.0)
	_gear();_menu_icon()
	if aim_toggle or weapon_mode in [1,2]:
		var c:=size*.5
		for v in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]:
			_line(c+v*5,c+v*12,Color(.97,.99,1,.95),1.5)
