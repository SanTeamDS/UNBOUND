extends Control
const Print=preload("res://lab/SettingsPrint.gd")
var logo:=Print.brand()
## UNBOUND city navigation. Sole modal owner while expanded; never moves a world body.
const Style = preload("res://game/ui/shell/BreakoutStyle.gd")
const Atlas = preload("res://game/ui/tomsk_navigation/Atlas.gd")
const Pane = preload("res://game/ui/tomsk_navigation/MapPane.gd")
const PREFS := "user://tomsk-map-v1.cfg"
const MPP := [.48,.95,1.8,3.8]
const INK:=Color("#191815")
const PAPER:=Color("#fff0df")
const ORANGE:=Color("#ff4815")
var world:Node
var db:=Atlas.new()
var mini:=Pane.new()
var full:=Pane.new()
var mini_panel:=Panel.new()
var mini_btn:=Button.new()
var mini_title:=Label.new()
var sheet:=ColorRect.new()
var actions:=HBoxContainer.new()
var options:=HFlowContainer.new()
var title:=Label.new()
var sub:=Label.new()
var credits:=Label.new()
var plus:Button
var minus:Button
var mini_zoom:Button
var mode:Button
var street_btn:Button
var map_visible:Button
var close_btn:Button
var marker:Button
var hint_line:=Label.new()
var tap_start:=Vector2.INF
var pause_entry:Button
var btns:Array[Button]=[]
var opened:=false
var from_pause:=false
var mini_on:=true
var heading_up:=false
var street_on:=true
var zoom_idx:=1
var street:=0
var candidate:=-1
var stable_time:=0.
var actor_at:=Vector3.ZERO
var head:=Vector2.UP
var clock:=0.
var enabled:=false
var gate_visible:=false
var touch:Dictionary={}
var touch_btn:Dictionary={}
var drag:=false
var pad_pan:=Vector2.ZERO
var flat_map:=false
var last_scan:=Vector3(INF,INF,INF)
var last_dir:=Vector2.INF
var prev_rect:=Rect2()
var visits:=0

func _ready()->void:
	name="TomskNavigation"
	process_mode=PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter=MOUSE_FILTER_IGNORE
	mini_panel.mouse_filter=MOUSE_FILTER_IGNORE
	var frame:=_box(INK,0,ORANGE)
	frame.border_width_left=5
	mini_panel.add_theme_stylebox_override("panel",frame)
	add_child(mini_panel)
	mini.small=true
	mini_panel.add_child(mini)
	mini_panel.add_child(mini_title)
	_styled_label(mini_title,16,true)
	mini_title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	mini_title.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	mini_btn.tooltip_text="Карта Томска · J"
	mini_btn.focus_mode=FOCUS_NONE
	mini_btn.icon=preload("res://lab/hud/map.svg")
	_decorate(mini_btn,true)
	mini_btn.add_theme_color_override("icon_normal_color",INK)
	mini_btn.pressed.connect(open_chart.bind(false))
	mini_panel.add_child(mini_btn)
	sheet.color=PAPER
	sheet.draw.connect(_print_sheet)
	add_child(sheet)
	logo.mouse_filter=MOUSE_FILTER_IGNORE
	sheet.add_child(logo)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	sheet.add_child(full)
	sheet.add_child(title)
	sheet.add_child(sub)
	sheet.add_child(credits)
	_styled_label(title,32,true)
	_styled_label(sub,15,false)
	_styled_label(credits,12,false)
	for label in [title,sub,credits]:label.add_theme_color_override("font_color",INK)
	title.text="КАРТА  /  ТОМСК"
	credits.text="© OpenStreetMap contributors · ODbL 1.0"
	for bar in [actions,options]:
		sheet.add_child(bar)
		bar.add_theme_constant_override("separation",7)
		bar.add_theme_constant_override("h_separation",7)
		bar.add_theme_constant_override("v_separation",4)
		bar.mouse_filter=MOUSE_FILTER_IGNORE
	minus=_btn(actions,"−",func(): _zoom(1.45))
	plus=_btn(actions,"+",func(): _zoom(1./1.45))
	_btn(actions,"Ко мне",_recenter)
	_btn(actions,"Весь город",_overview)
	close_btn=_btn(actions,"Закрыть",request_close,true)
	map_visible=_btn(options,"",toggle_mini)
	mini_zoom=_btn(options,"",cycle_zoom)
	mode=_btn(options,"",toggle_mode)
	street_btn=_btn(options,"",toggle_street)
	marker=_btn(options,"Метка в центре",_toggle_marker)
	sheet.add_child(hint_line)
	_styled_label(hint_line,13,false)
	hint_line.add_theme_color_override("font_color",INK)
	hint_line.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	hint_line.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	world.driver.pad_changed.connect(_pad_changed)
	_load_prefs()
	_labels()
	_install_pause_entry()
	sheet.hide()
	mini_panel.hide()
	hide()
	resized.connect(_layout)
	world.hud.device_changed.connect(func(_device):_layout())
	_layout()

func _print_sheet()->void:
	Print.grain(sheet)
	var area:=full.get_rect()
	sheet.draw_rect(area.grow(3),INK)
	sheet.draw_rect(area,Color("#ffeeda"))
	for x in range(0,int(area.size.x),32):
		var start:=area.position+Vector2(x,0)
		sheet.draw_line(start,start+Vector2(0,area.size.y),Color("#14131012"))
	for y in range(0,int(area.size.y),32):
		var start:=area.position+Vector2(0,y)
		sheet.draw_line(start,start+Vector2(area.size.x,0),Color("#14131012"))
	sheet.draw_rect(Rect2(area.position-Vector2(3,3),Vector2(area.size.x*.18,4)),ORANGE)
	for i in 5:
		var tip:=area.end+Vector2(-12-i*10,3)
		sheet.draw_line(tip,tip+Vector2(3,-5),ORANGE,4,true)

func _box(fill:Color,radius:int,edge:Color=Color.TRANSPARENT,border:=0)->StyleBoxFlat:
	var st:=StyleBoxFlat.new()
	st.bg_color=fill
	st.set_corner_radius_all(radius)
	st.border_color=edge
	st.set_border_width_all(border)
	st.content_margin_left=12
	st.content_margin_right=12
	return st
func _styled_label(l:Label,pt:int,display:bool)->void:
	l.mouse_filter=MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font",Style.font(display))
	l.add_theme_font_size_override("font_size",pt)
	l.add_theme_color_override("font_color",PAPER)
func _decorate(b:Button,accent:bool)->void:
	b.add_theme_font_override("font",Style.font(true))
	b.add_theme_font_size_override("font_size",17)
	for tag in ["normal","hover","pressed","hover_pressed","focus"]:
		var hot:bool=accent or tag!="normal"
		var x:=_box(ORANGE if hot else INK,0,INK,2 if tag=="focus" else 0)
		x.content_margin_left=8
		x.content_margin_right=8
		b.add_theme_stylebox_override(tag,x)
		b.add_theme_color_override("font_"+tag+"_color",INK if hot else PAPER)
	b.add_theme_color_override("font_color",INK if accent else PAPER)
func _btn(bar:Container,s:String,act:Callable,accent:=false)->Button:
	var b:=Button.new()
	b.text=s
	b.custom_minimum_size=Vector2(45,42)
	_decorate(b,accent)
	bar.add_child(b)
	b.pressed.connect(act)
	btns.append(b)
	return b
func _install_pause_entry()->void:
	var p=world.pause_panel
	pause_entry=p._button(p._actions,"TomskCityNavigation","Карта города",open_chart.bind(true))
	p._actions.move_child(pause_entry,p._maps_button.get_index())
	pause_entry.hide()
func _pause_layout()->void:
	pause_entry.visible=enabled
	var p=world.pause_panel
	p._navigator.custom_minimum_size.y=378 if enabled else 318
	var chain:Array[Button]=[]
	for child in p._actions.get_children():
		if child is Button and (child!=pause_entry or enabled):chain.append(child)
	p._link_focus(chain)
func _load_prefs()->void:
	var cfg:=ConfigFile.new()
	if cfg.load(PREFS)!=OK:return
	mini_on=cfg.get_value("hud","visible",true)==true
	heading_up=cfg.get_value("hud","heading_up",false)==true
	street_on=cfg.get_value("hud","street",true)==true
	var z=cfg.get_value("hud","zoom",1)
	zoom_idx=clampi(z,0,MPP.size()-1) if z is int else 1
func _save()->void:
	var cfg:=ConfigFile.new()
	cfg.set_value("hud","visible",mini_on)
	cfg.set_value("hud","heading_up",heading_up)
	cfg.set_value("hud","street",street_on)
	cfg.set_value("hud","zoom",zoom_idx)
	if cfg.save(PREFS)!=OK:push_warning("Tomsk map: cannot save HUD settings")
	_labels()
	_layout()
func _labels()->void:
	map_visible.text="Миникарта: "+("вкл" if mini_on else "выкл")
	mini_zoom.text="Радиус: "+["50 м","100 м","200 м","400 м"][zoom_idx]
	mode.text="Вверх: "+("по курсу" if heading_up else "север")
	street_btn.text="Улица: "+("вкл" if street_on else "выкл")
func toggle_mini()->void:
	mini_on=not mini_on
	_save()
func toggle_mode()->void:
	heading_up=not heading_up
	_save()
func toggle_street()->void:
	street_on=not street_on
	_save()
func cycle_zoom()->void:
	zoom_idx=(zoom_idx+1)%MPP.size()
	_save()
func _layout()->void:
	if not is_inside_tree() or not mini_zoom:return
	var safe:=Rect2(Vector2.ZERO,size)
	if OS.has_feature("mobile") and DisplayServer.get_name()!="headless":
		var display:=get_screen_transform().affine_inverse()*Rect2(DisplayServer.get_display_safe_area())
		if safe.intersects(display):safe=safe.intersection(display)
	var margin:=16. if safe.size.x>=780. else 8.
	var narrow:=safe.size.x<780.
	var w:=188. if narrow else 216.
	var y0:=96. if safe.size.x<940. else 16.
	var side:=Vector2(w,112. if narrow else 130.)
	mini_panel.position=safe.position+Vector2(margin,y0)
	mini.position=Vector2(5,5)
	mini.size=side-Vector2(10,4)
	mini.visible=mini_on
	mini_title.visible=street_on
	var by:=side.y+2. if mini_on else 0.
	mini_panel.size=Vector2(w,by+37. if mini_on else 39.)
	mini_btn.position=Vector2(w-50.,by) if mini_on or street_on else Vector2.ZERO
	mini_btn.size=Vector2(49,35) if mini_on or street_on else Vector2(102,39)
	var hint:bool=world.hud.last_device==&"keyboard_mouse" and _shortcut_free()
	mini_btn.tooltip_text="Карта Томска · J" if hint else "Карта Томска"
	mini_btn.text=("J" if hint else "") if mini_on or street_on else ("Карта · J" if hint else "Карта")
	mini_title.position=Vector2(10,by)
	mini_title.size=Vector2(w-58.,34)
	if not mini_on and not street_on:mini_panel.size=mini_btn.size
	var ox:=safe.position.x+margin
	var oy:=safe.position.y+margin*.7
	logo.position=Vector2(ox,oy+3)
	logo.size=Vector2(64,52)
	title.position=Vector2(ox+75,oy-3)
	sub.position=Vector2(ox+75,oy+35.)
	sub.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	var tw:=actions.get_combined_minimum_size().x
	actions.position=Vector2(safe.end.x-margin-tw,oy+7.)
	var extra:=48. if safe.size.x<tw+title.get_combined_minimum_size().x+2*margin+87 else 0.
	sub.size=Vector2(maxf(50.,safe.size.x-2.*margin-85-(tw if extra==0 else 0.)),22)
	if extra>0:actions.position=Vector2(ox,oy+63.)
	full.position=Vector2(ox,oy+67.+extra)
	var available:=safe.size.x-2.*margin
	var line:=0.
	var second:=0.
	for item in options.get_children():
		var width:float=item.get_combined_minimum_size().x
		if line+width>available:
			second+=46.
			line=0.
		line+=width+7.
	full.size=Vector2(maxf(1.,safe.size.x-2*margin),maxf(60.,safe.end.y-full.position.y-80.-second))
	options.position=Vector2(ox,safe.end.y-71.-second)
	options.size=Vector2(safe.size.x-2.*margin,45.+second)
	credits.position=Vector2(ox,safe.end.y-23.)
	hint_line.position=Vector2(ox+credits.get_combined_minimum_size().x+10,safe.end.y-24.)
	hint_line.size=Vector2(maxf(0.,safe.end.x-margin-hint_line.position.x),20)
	hint_line.visible=hint_line.size.x>230
	_update_hint(world.hud.last_device)
	sheet.queue_redraw()
	if opened:full.queue_redraw()
func _update_hint(device:StringName)->void:
	if device==&"gamepad":
		hint_line.text="Стик — сдвиг    LB/RB — масштаб    X — метка    Y — ко мне"
	elif device==&"touch":
		hint_line.text="Касание — метка    Два пальца — масштаб"
	else:
		hint_line.text="ПКМ — метка    Колесо — масштаб    Home — ко мне    Del — убрать"

func _pad_changed(_device:int)->void:
	pad_pan=Vector2.ZERO

func _toggle_marker()->void:
	_set_target(Vector2.INF if full.destination.is_finite() else full.map_center)

func _set_target(point:Vector2)->void:
	if point.is_finite() and not Rect2(-Atlas.DIM*.5,Atlas.DIM).has_point(point):return
	full.destination=point
	mini.destination=point
	marker.text="Убрать метку" if point.is_finite() else "Метка в центре"
	_layout()
	mini.queue_redraw()
	full.queue_redraw()

func _zoom(f:float)->void:
	full.set_zoom(full.mpp*f,full.size*.5)
func _overview()->void:
	full.follow=false
	full.map_center=Vector2.ZERO
	full.set_zoom(maxf(Atlas.DIM.x/full.size.x,Atlas.DIM.y/full.size.y)*1.03,full.size*.5)
func _recenter()->void:
	full.mpp=1.4
	full.reset_position()

func _process(dt:float)->void:
	var active:bool=world.map_index==3 and is_instance_valid(world.tomsk)
	if active!=enabled:
		enabled=active
		_pause_layout()
		if not enabled:
			if opened:request_close()
			street=0
			candidate=-1
			last_scan=Vector3.INF
			hide()
			return
		if not db.start():
			pause_entry.hide()
			hide()
			return
		if mini.db==null:
			mini.db=db
			full.db=db
			var suffix:="" if not OS.has_feature("mobile") else "Mobile"
			mini.detailed=load("res://game/ui/tomsk_navigation/Ground%s.png"%suffix)
			mini.overview=load("res://game/ui/tomsk_navigation/Overview%s.png"%suffix)
			full.detailed=mini.detailed
			full.overview=mini.overview
		show()
	if not enabled or not db.loaded:return
	var available:bool=not world.modal and not world.resetting and world.session.state in ["foot","drive"] and not world.controls.is_modal_open() and world.hud.visible
	if available and not gate_visible:_layout()
	gate_visible=available
	mini_panel.visible=gate_visible and not opened
	if not gate_visible and not opened:return
	if opened and pad_pan.length_squared()>.036:
		full.follow=false
		full.map_center=full.limit_center(full.map_center+pad_pan*dt*450.*full.mpp)
		full.queue_redraw()
	clock+=dt
	if clock<.14:return
	var elapsed:=clock
	clock=0
	var body:Node3D=world.car if world._driving() else world.player
	var at:=body.global_position
	var vec:Vector3=-body.global_transform.basis.z
	var hd:=Vector2(vec.x,vec.z).normalized()
	var pos:=Vector2(at.x,at.z)
	var changed:=not at.is_equal_approx(actor_at) or not hd.is_equal_approx(head)
	actor_at=at
	head=hd
	if at.distance_squared_to(last_scan)>1. or head.distance_squared_to(last_dir)>.014 or candidate!=street:
		last_scan=at
		last_dir=head
		var detected:=db.pick(at,head,street)
		visits+=1
		if candidate!=detected:
			candidate=detected
			stable_time=0.
		else:stable_time+=elapsed
		if (street==0 and candidate>0 and stable_time>=.14) or stable_time>=(1.12 if candidate==0 else .56):
			if street!=candidate:
				street=candidate
				changed=true
	var label:String=String(db.names[street]) if street>0 else "Вне именованной улицы"
	mini_title.text=label if street>0 else "Томск"
	sub.text=label
	full.subject=pos
	full.direction=head
	if changed and opened:
		if full.follow:full.map_center=full.limit_center(pos)
		full.queue_redraw()
	var turn:=(-PI*.5-head.angle()) if heading_up else 0.
	var mp:float=[50.,100.,200.,400.][zoom_idx]/maxf(1.,mini.size.x*.5)
	if gate_visible and mini_on and (mini.map_center.distance_squared_to(pos)>.12 or mini.direction.distance_squared_to(head)>.00025 or not is_equal_approx(mini.turn,turn) or not is_equal_approx(mp,mini.mpp) or changed and mini.current_id!=street):
		mini.mpp=mp
		mini.map_center=pos
		mini.subject=pos
		mini.direction=head
		mini.turn=turn
		mini.current_id=street
		mini.queue_redraw()

func open_chart(paused_entry:=false)->void:
	if opened or not enabled or not db.loaded or world.resetting:return
	if paused_entry and (not world.modal or not world.pause_panel.visible):return
	if not paused_entry and (world.modal or world.controls.is_modal_open() or world.session.state not in ["foot","drive"]):return
	from_pause=paused_entry
	opened=true
	tap_start=Vector2.INF
	touch_btn.clear()
	if from_pause:world.pause_panel.close()
	else:world.pause_game(true)
	mini_panel.hide()
	sheet.show()
	var body:Node3D=world.car if world._driving() else world.player
	full.subject=Vector2(body.global_position.x,body.global_position.z)
	full.direction=Vector2(-body.global_transform.basis.z.x,-body.global_transform.basis.z.z).normalized()
	_layout()
	_recenter()
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	close_btn.grab_focus()
func request_close()->void:
	if not opened:return
	var prev:=from_pause
	from_pause=false
	opened=false
	pad_pan=Vector2.ZERO
	drag=false
	touch.clear()
	touch_btn.clear()
	sheet.hide()
	if prev:
		world.pause_panel.open(world.hud.last_device)
		if enabled:pause_entry.grab_focus()
	else:world.pause_game(false)
func _pan_pixels(d:Vector2)->void:
	full.follow=false
	full.map_center=full.limit_center(full.map_center-d*full.mpp)
	full.queue_redraw()
func _event_point(position_on_screen:Vector2)->Vector2:
	return get_global_transform_with_canvas().affine_inverse()*position_on_screen
func _button_at(p:Vector2)->Button:
	for b in btns:
		if b.is_visible_in_tree() and b.get_global_rect().has_point(p):return b
	return null
func _shortcut_free()->bool:
	return KEY_J not in world.control_profile.keys.values() and KEY_J not in world.controls.bindings.keys.values()

func _input(e:InputEvent)->void:
	if not enabled or not visible:return
	var key:bool= e is InputEventKey and (e.keycode==KEY_J or e.physical_keycode==KEY_J) and not e.ctrl_pressed and not e.alt_pressed and not e.meta_pressed
	if not opened:
		if not gate_visible or world.modal:return
		if key and e.pressed and not e.echo and _shortcut_free():
			open_chart()
			get_viewport().set_input_as_handled()
		elif e is InputEventScreenTouch:
			var p:=_event_point(e.position)
			if e.pressed and mini_panel.get_global_rect().has_point(p):
				touch_btn[e.index]=p
				get_viewport().set_input_as_handled()
			elif not e.pressed and touch_btn.has(e.index):
				var start:Vector2=touch_btn[e.index]
				touch_btn.erase(e.index)
				get_viewport().set_input_as_handled()
				if not e.canceled and start.distance_to(p)<16. and mini_panel.get_global_rect().has_point(p):open_chart()
		elif e is InputEventScreenDrag and touch_btn.has(e.index):
			get_viewport().set_input_as_handled()
		return
	if e is InputEventKey:
		_update_hint(&"keyboard_mouse")
		if e.pressed:
			match e.physical_keycode if e.physical_keycode else e.keycode:
				KEY_P:
					if not e.echo:_set_target(full.map_center)
				KEY_DELETE:_set_target(Vector2.INF)
				KEY_ESCAPE,KEY_J:
					if not e.echo:request_close()
				KEY_EQUAL,KEY_PLUS,KEY_KP_ADD:_zoom(1./1.45)
				KEY_MINUS,KEY_KP_SUBTRACT:_zoom(1.45)
				KEY_HOME:_recenter()
				KEY_END:_overview()
				KEY_LEFT:_pan_pixels(Vector2(50,0))
				KEY_RIGHT:_pan_pixels(Vector2(-50,0))
				KEY_UP:_pan_pixels(Vector2(0,50))
				KEY_DOWN:_pan_pixels(Vector2(0,-50))
				KEY_TAB:_focus_step(-1 if e.shift_pressed else 1)
				KEY_ENTER,KEY_KP_ENTER,KEY_SPACE:
					if not e.echo:_activate()
	elif e is InputEventJoypadMotion:
		var v:float=e.axis_value if absf(e.axis_value)>.2 else 0.
		if e.axis==JOY_AXIS_LEFT_X:pad_pan.x=v
		if e.axis==JOY_AXIS_LEFT_Y:pad_pan.y=v
	elif e is InputEventJoypadButton:
		if e.pressed:
			_update_hint(&"gamepad")
			match e.button_index:
				JOY_BUTTON_X:_set_target(full.map_center)
				JOY_BUTTON_B,JOY_BUTTON_START:request_close()
				JOY_BUTTON_LEFT_SHOULDER:_zoom(1.45)
				JOY_BUTTON_RIGHT_SHOULDER:_zoom(1./1.45)
				JOY_BUTTON_Y:_recenter()
				JOY_BUTTON_DPAD_LEFT:_focus_direction(Vector2.LEFT)
				JOY_BUTTON_DPAD_RIGHT:_focus_direction(Vector2.RIGHT)
				JOY_BUTTON_DPAD_UP:_focus_direction(Vector2.UP)
				JOY_BUTTON_DPAD_DOWN:_focus_direction(Vector2.DOWN)
				JOY_BUTTON_A:_activate()
	elif e is InputEventMouseButton:
		_update_hint(&"keyboard_mouse")
		var p:=_event_point(e.position)
		if e.button_index==MOUSE_BUTTON_LEFT:
			if e.pressed:
				if _button_at(p):return # Let the normal GUI own this precise click.
				drag=full.get_global_rect().has_point(p)
			else:
				if not drag:return
				drag=false
		elif e.pressed and full.get_global_rect().has_point(p):
			if e.button_index==MOUSE_BUTTON_RIGHT:_set_target(full.to_world(p-full.position))
			if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				full.follow=false
				full.set_zoom(full.mpp*(1./1.3 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.3),p-full.position)
	elif e is InputEventMouseMotion:
		if drag:_pan_pixels(e.relative)
		else:return
	elif e is InputEventScreenTouch:
		_update_hint(&"touch")
		var p:=_event_point(e.position)
		if e.pressed and not e.canceled:
			tap_start=p if touch.is_empty() and touch_btn.is_empty() else Vector2.INF
			var b:=_button_at(p)
			if b:touch_btn[e.index]=[b,p]
			elif full.get_global_rect().has_point(p):touch[e.index]=p
		else:
			if touch_btn.has(e.index):
				var origin=touch_btn[e.index]
				touch_btn.erase(e.index)
				if origin is Array and not e.canceled and origin[1].distance_to(p)<16 and origin[0]==_button_at(p):origin[0].pressed.emit()
			if touch.has(e.index) and not e.canceled and tap_start.distance_to(p)<10 and full.get_global_rect().has_point(p):
				_set_target(full.to_world(p-full.position))
			tap_start=Vector2.INF
			touch.erase(e.index)
	elif e is InputEventScreenDrag and touch.has(e.index):
		var p:=_event_point(e.position)
		var prev:Vector2=touch[e.index]
		touch[e.index]=p
		if touch.size()==1:
			if tap_start.is_finite():
				if tap_start.distance_to(p)<10:
					get_viewport().set_input_as_handled()
					return
				prev=tap_start
				tap_start=Vector2.INF
			_pan_pixels(p-prev)
		elif touch.size()==2:
			var ids:=touch.keys()
			var other:Vector2=touch[ids[0] if ids[1]==e.index else ids[1]]
			var before:=prev.distance_to(other)
			var after:=p.distance_to(other)
			if before>10. and after>10.:
				full.follow=false
				_pan_pixels((p-prev)*.5)
				full.set_zoom(full.mpp*before/after,(p+other)*.5-full.position)
	get_viewport().set_input_as_handled()
func _activate()->void:
	var b:=get_viewport().gui_get_focus_owner() as Button
	if b and b in btns:b.pressed.emit()
func _focus_direction(axis:Vector2)->void:
	var current:=get_viewport().gui_get_focus_owner() as Button
	if current not in btns:
		close_btn.grab_focus()
		return
	var best:=INF
	var next:=current
	for b in btns:
		var delta:=b.get_global_rect().get_center()-current.get_global_rect().get_center()
		var along:=axis.dot(delta)
		var across:=absf(axis.cross(delta))
		if along<1 or (axis.x!=0 and across>5):continue
		var score:=along*size.x+across if axis.y!=0 else along
		if score<best:
			best=score
			next=b
	next.grab_focus()

func _focus_step(d:int)->void:
	var n:=btns.find(get_viewport().gui_get_focus_owner())
	btns[posmod(n+d,btns.size())].grab_focus()
func _notification(what:int)->void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_PAUSED]:
		tap_start=Vector2.INF
		pad_pan=Vector2.ZERO
		touch.clear()
		touch_btn.clear()
		drag=false

