extends Control

const Motion:=preload("res://game/ui/shell/MenuMotion.gd")
const Symbols:=preload("res://lab/hud/Symbols.gd")
const Icons:=preload("res://lab/RadialIcons.gd")
const Models:=preload("res://game/ui/PadModels.gd")
const Pad:=preload("res://game/ui/PadDiagram.gd")
const Print:=preload("res://lab/SettingsPrint.gd")
const Style:=Print.Fonts
const ACCENT:=Print.ORANGE
const PAPER:=Print.PAPER
const DARK:=Print.INK
const MUTED:=Color("655a50")
const PREFS:="user://wheel-v1.cfg"
const TITLES:=["Вождение","Камера","Освещение","Телеметрия","Погода","Автомобиль","Локации","Дворники","Навигация","Время суток","Погода","Избранное","Время в меню","Подтверждение"]
var catalog:=preload("res://lab/RadialActions.gd").new()
var lab:Node
var page:=-1
var entry_page:=-1
var history:Array[int]=[]
var from_pause:=false
var labels:Array=[]
var items:Array=[]
var favorites:Array=[]
var speed:=0
var original_speed:=1.
var pending:=""
var selected:=-1
var stick:=Vector2.ZERO
var wait_center:=false
var pointer:=-2
var tool:=-1
var device:StringName
var reveal:=1.
var pulse:=1.
var opener:=""
var pressed_at:=0
var start_point:=Vector2.ZERO
var stick_selected:=false
var mouse_active:=false
var pin_mode:=false
var focus_fx:Tween
var opened_at:=0
var profile:Node
var note:=""
var held_dirs:Dictionary={}
signal selection_sound(confirmed:bool)

func _ready()->void:
	process_mode=PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hide()
	profile=get_node_or_null("/root/ControlProfile")
	Input.joy_connection_changed.connect(_connection)
	var cfg:=ConfigFile.new()
	if cfg.load(PREFS)==OK:
		var saved=cfg.get_value("wheel","items",[])
		if saved is Array:
			for id in saved:
				if id is String and id not in favorites and favorites.size()<8:favorites.append(id)
		var rate=cfg.get_value("wheel","time",0)
		if rate is int:speed=clampi(rate,0,2)

func _save()->void:
	var cfg:=ConfigFile.new()
	cfg.set_value("wheel","items",favorites)
	cfg.set_value("wheel","time",speed)
	if cfg.save(PREFS)!=OK:note="Ошибка записи"

func open(initial_page:=-1,paused_origin:=false,source:InputEvent=null)->void:
	if visible:return
	entry_page=initial_page
	from_pause=paused_origin
	device=lab.hud.last_device
	history.clear()
	_clear_input()
	if source is InputEventKey or source is InputEventJoypadButton:
		opener=source.get_class()
		device=&"gamepad" if source is InputEventJoypadButton else &"keyboard_mouse"
		opened_at=Time.get_ticks_msec()
	original_speed=Engine.time_scale
	lab.pause_game(true)
	show()
	_page(entry_page)
	if speed!=0 and entry_page==-1 and lab.has_method("_driving"):
		Engine.time_scale=original_speed*(.25 if speed==1 else 1.)
		get_tree().paused=false

func _build()->void:
	catalog.build(lab,favorites,speed)

func _page(index:int)->void:
	_build()
	page=index
	if page==11 and catalog.pages[11].is_empty():
		page=history.pop_back() if not history.is_empty() else -1
	items=catalog.pages[page]
	labels=items.map(func(id):return catalog.entries[id].title)
	var transition:=Motion.replace_tween(self)
	transition.set_ignore_time_scale(true)
	transition.tween_method(_reveal,0.,1.,.15)
	selected=-1
	note=""
	pin_mode=false
	mouse_active=false
	held_dirs.clear()
	wait_center=stick.length()>.32
	pointer=-2
	tool=-1
	queue_redraw()

func _enter(index:int)->void:
	history.append(page)
	_page(index)

func close(resume:=false)->void:
	if not visible:return
	Engine.time_scale=original_speed
	hide()
	_clear_input()
	var restore:=from_pause and not resume
	from_pause=false
	if restore:lab._reopen_pause(true)
	else:lab.pause_game(false)

func _exit_tree()->void:
	if visible and is_node_ready():Engine.time_scale=original_speed

func back()->void:
	if pin_mode:
		pin_mode=false
		note=""
		queue_redraw()
		return
	if history.is_empty():close()
	else:_page(history.pop_back())

func _accept(index:int,quick:=false)->void:
	if index<0 or index>=items.size():return
	if pin_mode and _can_pin():
		pin_mode=false
		_tool(1)
		return
	if page==6 and index!=lab.map_index:
		pending=items[index]
		_enter(13)
		return
	choose(index,quick)

# World scene launchers also use this API for an already selected location.
func choose(index:int,quick:=false)->void:
	if index<0 or index>=items.size():return
	var id:String=items[index]
	var action:Dictionary=catalog.entries[id]
	selection_sound.emit(true)
	if action.target>=0:
		_enter(action.target)
		return
	if id=="cancel":
		back()
		return
	if id=="confirm":
		id=pending
	elif id in ["reset","course"]:
		pending=id
		_enter(13)
		return
	if id in ["pause","slow","live"]:
		speed=index
		_save()
		back()
		note="Со следующего раза"
		return
	var keep:=not quick and (id in ["head","high","right","hazard","left","wipe","north","mini","street","radius","auto","record","hints","pin","clear"] or id.begins_with("wiper"))
	if not keep:close(true)
	var m=lab.menu
	match id:
		"assists","helpers":m.open_assists()
		"engine":lab.ignition()
		"gearbox":lab.gearbox()
		"reset":lab.reset()
		"course":lab.toggle_course()
		"settings":m.open()
		"head":lab.lights()
		"high":lab.toggle_high()
		"left":lab.toggle_signal(-1)
		"right":lab.toggle_signal(1)
		"hazard":lab.toggle_signal(2)
		"wipe":lab.cycle_wipers()
		"auto":m._change(1-m.state.weather_cycle,"weather_cycle")
		"record":lab.telemetry.toggle_recording()
		"atlas":lab.city_navigation.open_chart()
		"mini":lab.city_navigation.toggle_mini()
		"street":lab.city_navigation.toggle_street()
		"north":lab.city_navigation.toggle_mode()
		"radius":lab.city_navigation.cycle_zoom()
		"clear":lab.city_navigation._set_target(Vector2.INF)
		"pin":
			var at:Vector3=lab.car.global_position if lab._driving() else lab.player.global_position
			lab.city_navigation._set_target(Vector2(at.x,at.z))
		"stats":
			lab.open_pause()
			lab.pause_panel._show_stats()
		"hints":lab.hud.show_foot_hints=not lab.hud.show_foot_hints
		"locate":lab.hud.track_car=not lab.hud.track_car
		"stress":lab.select_map(lab.MAPS.size())
		_:
			var value:=int(id.right(1))
			match id.left(-1):
				"map":lab.select_map(value)
				"view":lab.set_view(value)
				"panel":m._change(value,"telemetry")
				"drive":m._change(value,"drive")
				"weather":m._change(value,"weather")
				"night":m._change(value,"night")
				"wiper":m._change(value,"wipers")
	if keep:
		_build()
		items=catalog.pages[page]
		labels=items.map(func(key):return catalog.entries[key].title)
		_focus(items.find(id))

func _tool(which:int)->void:
	if page in [6,13]:return
	if which==0:
		if page==11:back()
		elif catalog.pages[11].is_empty():note="Закрепите действие"
		else:_enter(11)
	elif which==1:
		if not _can_pin():note="Выберите действие"
		else:
			var id:String=items[selected]
			if id in favorites:
				favorites.erase(id)
				_save()
				if page==11:_page(11)
				else:_build()
				note="Убрано"
			elif favorites.size()>=8:note="Занято 8 из 8"
			else:
				favorites.append(id)
				_save()
				_build()
				note="В избранном"
	elif which==2 and lab.has_method("_driving"):
		if page==12:back()
		else:_enter(12)
	queue_redraw()

func _can_pin()->bool:
	return selected>=0 and page not in [6,12,13] and catalog.entries[items[selected]].target<0

func _scale_factor()->float:
	return minf(size.x/680.,size.y/740.)

func _sector(v:Vector2)->int:
	return posmod(roundi((v.angle()+PI/2)*items.size()/TAU),items.size())

func _focus(i:int)->void:
	if selected==i:return
	note=""
	selected=i
	if i>=0:
		selection_sound.emit(false)
		if device==&"gamepad" and lab.pad>=0 and profile and profile.vibration>0:
			Input.start_joy_vibration(lab.pad,0.12*profile.vibration,0.,.026)
		if focus_fx:focus_fx.kill()
		focus_fx=create_tween().set_ignore_time_scale(true)
		focus_fx.tween_method(func(t:float):pulse=t;queue_redraw(),0.,1.,.10)
	queue_redraw()

func _hover(at:Vector2)->void:
	var v:=(at-size*.5)/_scale_factor()
	if _tool_at(at)>=0:return
	if v.length()>319 and pointer==-2 and opener.is_empty():return
	_focus(_sector(v) if v.length()>=105 else -1)

func _clear_input()->void:
	pointer=-2
	tool=-1
	opener=""
	stick_selected=false
	selected=-1
	stick=Vector2.ZERO
	held_dirs.clear()
	wait_center=false
	queue_redraw()

func _connection(id:int,connected:bool)->void:
	if visible and not connected and (lab.pad<0 or lab.pad==id):_clear_input()

func _notification(what:int)->void:
	if visible and what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_clear_input()
		get_tree().paused=true

func _shortcut(e:InputEvent)->bool:
	if lab.has_method("_driving") and profile:
		var press:=e.duplicate() as InputEvent
		press.pressed=true
		return profile.event_matches(press,"radial")
	return e.button_index==JOY_BUTTON_BACK if e is InputEventJoypadButton else (e.physical_keycode==KEY_TAB or e.keycode==KEY_TAB)

func _input(e:InputEvent)->void:
	if not visible:return
	get_viewport().set_input_as_handled()
	if e is InputEventMouseMotion:
		if e.relative.length_squared()<1:return
		if not mouse_active and pointer==-2 and e.position.distance_to(size*.5)<105*_scale_factor():return
		mouse_active=true
	if e is InputEventJoypadMotion or e is InputEventJoypadButton:
		if lab.pad>=0 and lab.pad!=e.device:return
		if e is InputEventJoypadMotion and e.axis not in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]:return
		if e is InputEventJoypadMotion and absf(e.axis_value)<.32 and not stick_selected and not wait_center:return
		device=&"gamepad"
		mouse_active=false
	elif e is InputEventScreenTouch or e is InputEventScreenDrag:device=&"touch"
	elif e is InputEventMouse or e is InputEventKey:
		if e.device==InputEvent.DEVICE_ID_EMULATION:return
		device=&"keyboard_mouse"
	else:return
	queue_redraw()
	if e is InputEventKey or e is InputEventJoypadButton:
		mouse_active=false
		if e is InputEventKey and e.echo:return
		if _shortcut(e):
			if e.pressed:close()
			elif opener==e.get_class():
				opener=""
				if Time.get_ticks_msec()-opened_at>=280 and page!=13:
					if selected>=0:_accept(selected,true)
					else:close()
			return
		var code:int=e.button_index if e is InputEventJoypadButton else (e.physical_keycode if e.physical_keycode else e.keycode)
		var dirs:Dictionary={JOY_BUTTON_DPAD_UP:Vector2.UP,JOY_BUTTON_DPAD_RIGHT:Vector2.RIGHT,JOY_BUTTON_DPAD_DOWN:Vector2.DOWN,JOY_BUTTON_DPAD_LEFT:Vector2.LEFT} if e is InputEventJoypadButton else {KEY_W:Vector2.UP,KEY_UP:Vector2.UP,KEY_A:Vector2.LEFT,KEY_LEFT:Vector2.LEFT,KEY_S:Vector2.DOWN,KEY_DOWN:Vector2.DOWN,KEY_D:Vector2.RIGHT,KEY_RIGHT:Vector2.RIGHT}
		if dirs.has(code):
			stick_selected=false
			if not e.pressed:
				held_dirs.erase(code)
				return
			held_dirs[code]=dirs[code]
			var dir:=Vector2.ZERO
			for axis in held_dirs.values():dir+=axis
			if dir!=Vector2.ZERO:_focus(_sector(dir))
			return
		if not e.pressed:return
		opener=""
		match code:
			KEY_ESCAPE,JOY_BUTTON_B:back()
			JOY_BUTTON_START:close()
			KEY_ENTER,KEY_SPACE,KEY_KP_ENTER,JOY_BUTTON_A:_accept(selected)
			KEY_F,JOY_BUTTON_Y:_tool(0)
			KEY_R,JOY_BUTTON_X:_tool(1)
			KEY_G,JOY_BUTTON_RIGHT_STICK:_tool(2)
			KEY_Q,JOY_BUTTON_LEFT_SHOULDER:_focus(posmod(selected-1,items.size()) if selected>=0 else items.size()-1)
			KEY_E,JOY_BUTTON_RIGHT_SHOULDER:_focus(posmod(selected+1,items.size()))
	elif e is InputEventJoypadMotion:
		stick[e.axis]=e.axis_value
		if stick.length()<.32:
			wait_center=false
			if stick_selected:_focus(-1)
			stick_selected=false
		elif not wait_center and stick.length()>.55:
			stick_selected=true
			if selected>=0 and absf(stick.angle_to(Vector2.from_angle(selected*TAU/items.size()-PI/2)))<PI/items.size()+.06:return
			_focus(_sector(stick))
	elif e is InputEventMouseMotion or e is InputEventScreenDrag:
		if e is InputEventScreenDrag and e.index!=pointer:return
		if tool<0:_hover(e.position)
	elif e is InputEventScreenTouch or e is InputEventMouseButton:
		if e is InputEventMouseButton:
			if e.button_index==MOUSE_BUTTON_RIGHT and e.pressed:
				back()
				return
			if e.button_index!=MOUSE_BUTTON_LEFT:return
		var id:int=e.index if e is InputEventScreenTouch else -1
		if e.pressed and pointer==-2:
			opener=""
			stick_selected=false
			pressed_at=Time.get_ticks_msec()
			start_point=e.position
			pointer=id
			tool=_tool_at(e.position)
			if tool<0:_hover(e.position)
		elif not e.pressed and pointer==id:
			pointer=-2
			var action:=tool
			tool=-1
			if e.canceled:
				_focus(-1)
				return
			if action>=0:
				if action==_tool_at(e.position):
					if action==1:
						pin_mode=not pin_mode
						note="Выберите действие" if pin_mode else ""
					else:_tool(action)
				return
			if _tool_at(e.position)>=0:return
			_hover(e.position)
			var radius:float=e.position.distance_to(size*.5)/_scale_factor()
			if radius>319:close()
			elif radius<105:back()
			elif e is InputEventScreenTouch and not pin_mode and _can_pin() and start_point.distance_to(e.position)<14 and Time.get_ticks_msec()-pressed_at>=500:_tool(1)
			else:_accept(selected)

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

func _tool_rect(i:int)->Rect2:
	var width:=minf(184.,(size.x-28)/3.)
	return Rect2(Vector2(size.x*.5+(i-1)*(width+6)-width*.5,size.y-48),Vector2(width,42))

func _tool_at(point:Vector2)->int:
	if page in [6,13]:return -1
	for i in (3 if lab.has_method("_driving") else 2):
		if _tool_rect(i).has_point(point):return i
	return -1

func _glyph(code:int)->String:
	var family:String=Models.MODELS[profile.diagram_family] if profile else "Авто"
	if family=="Авто":family=Models.detect(Input.get_joy_name(lab.pad)) if lab.pad>=0 else "Xbox"
	return Pad.glyph(family,code)

func _draw()->void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("141310b8"))
	var pad:=device==&"gamepad"
	var touch:=device==&"touch"
	var hint:="WASD — выбор    /    Q · E — по кругу    /    Enter — принять    /    Esc — назад"
	if pad:
		hint="Стик — выбор    /    %s · %s — по кругу    /    %s — принять    /    %s — назад"%[_glyph(JOY_BUTTON_LEFT_SHOULDER),_glyph(JOY_BUTTON_RIGHT_SHOULDER),_glyph(JOY_BUTTON_A),_glyph(JOY_BUTTON_B)]
	elif touch:
		hint="Касание — выбор    /    Центр — назад"
		if page not in [6,12,13]:hint+="    /    Удержание — в избранное"
	draw_string(Style.font(),Vector2(0,22),hint,HORIZONTAL_ALIGNMENT_CENTER,size.x,14,PAPER)
	if page not in [6,13]:
		var pin:bool=_can_pin() and items[selected] in favorites
		var commands:=["К действиям" if page==11 else "Избранное","Отмена" if pin_mode else ("Открепить" if pin else "Закрепить"),"Темп игры"]
		var keys:=[_glyph(JOY_BUTTON_Y),_glyph(JOY_BUTTON_X),_glyph(JOY_BUTTON_RIGHT_STICK)] if pad else ["F","R","G"]
		for i in (3 if lab.has_method("_driving") else 2):
			var box:=_tool_rect(i)
			var active:=tool==i or (i==0 and page==11) or (i==1 and pin_mode) or (i==2 and page==12)
			draw_rect(box,ACCENT if active else DARK)
			draw_rect(Rect2(box.position,Vector2(4,box.size.y)),ACCENT)
			var label:String=("" if touch else keys[i]+"   ")+commands[i]
			draw_string(Style.font(true),box.position+Vector2(0,27),label,HORIZONTAL_ALIGNMENT_CENTER,box.size.x,17,DARK if active else PAPER)
	draw_set_transform(size*.5,0,Vector2.ONE*_scale_factor()*lerpf(.94,1.,reveal))
	draw_circle(Vector2(0,6),319,Color("14131088"),true,-1,true)
	draw_circle(Vector2.ZERO,319,DARK,true,-1,true)
	draw_circle(Vector2.ZERO,311,PAPER,true,-1,true)
	_paper()
	var step:=TAU/items.size()
	if selected>=0:
		var start:=selected*step-PI/2-step*.5
		var wedge:=PackedVector2Array([Vector2.ZERO])
		for j in 97:wedge.append(Vector2.from_angle(start+step*j/96.)*(311+6*pulse))
		draw_colored_polygon(wedge,ACCENT)
	for i in items.size():
		var a:=i*step-PI/2
		var edge:=Vector2.from_angle(a-step*.5)
		if items.size()>1:draw_line(edge*100,edge*314,DARK,3,true)
		var focus:=selected==i
		var item:Dictionary=catalog.entries[items[i]]
		var p:Vector2=Vector2.from_angle(a)*(213.+ (4.*pulse if focus else 0.))
		if item.active:
			var mark:=Vector2.from_angle(a-step*.31)*278
			draw_circle(mark,11,DARK,true,-1,true)
			draw_polyline(PackedVector2Array([mark+Vector2(-6,0),mark+Vector2(-2,4),mark+Vector2(6,-5)]),PAPER,2.5,true)
		if items[i] in favorites:
			draw_circle(Vector2.from_angle(a+step*.30)*280,6,DARK if focus else ACCENT,true,-1,true)
		var icon:=p-Vector2(0,30)
		match item.icon:
			"high":Symbols.lamp(self,icon,true,DARK)
			"left","right":Symbols.arrow(self,icon,-1 if item.icon=="left" else 1,DARK)
			"hazard":Symbols.hazard(self,icon,DARK)
			_:Icons.paint(self,item.icon,icon,DARK,ACCENT if focus else PAPER)
		var pt:=21 if items.size()>6 or item.title.length()>11 else 24
		_text(p+Vector2(0,14),item.title,pt,DARK)
		_text(p+Vector2(0,36),item.detail,15,DARK if focus else MUTED)
	draw_circle(Vector2.ZERO,105,DARK,true,-1,true)
	draw_arc(Vector2.ZERO,98,0,TAU,128,ACCENT,2,true)
	var group:String=TITLES[page] if page>=0 else ("За рулём" if not lab.has_method("_driving") or lab._driving() else "Пешком")
	var center:String=catalog.entries[pending].title+"?" if page==13 else (labels[selected] if selected>=0 else "Действия" if page<0 else group)
	_text(Vector2(0,-46),group.to_upper() if selected>=0 or page==13 else ("ПАУЗА" if get_tree().paused else "В ИГРЕ"),13,ACCENT)
	_text(Vector2(0,-15),center,19 if center.length()>11 else 23,PAPER)
	var info:=note
	if info.is_empty():
		if page==13:info="Сброс позиции" if pending=="reset" else "Смена сцены"
		elif pin_mode:info="Выберите команду для избранного"
		elif selected>=0:
			var item:Dictionary=catalog.entries[items[selected]]
			info="Открыть раздел" if item.target>=0 else item.detail
			if item.id in ["head","high","left","right","hazard","auto","hints","mini","street"]:
				info="Выключить" if item.active else "Включить"
			elif item.id=="locate":info="Скрыть указатель" if item.active else "Показать направление"
			elif item.id=="reset":info="Вернуть на старт"
			elif item.id=="record":info="Остановить запись CSV" if item.active else "Записать данные CSV"
			elif item.id=="wipe":info="Следующий режим"
			elif item.id=="north":info="Север сверху" if item.detail=="По курсу" else "Вращать по курсу"
			if page==0 and selected<4:info=lab.menu.MODE_HINTS[selected]
		elif page==12:info="При следующем открытии"
		else:info="Выберите сектор"
	draw_multiline_string(Style.font(),Vector2(-83,10),info,HORIZONTAL_ALIGNMENT_CENTER,166,14,3,PAPER)
	_text(Vector2(0,65),"Закрыть" if history.is_empty() else "Назад",15,ACCENT)
