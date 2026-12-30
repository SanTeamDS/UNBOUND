extends Control
## Freeze one clean reference frame. The right side stays on the live renderer.
const Motion := preload("res://game/ui/shell/MenuMotion.gd")
const Fonts := preload("res://game/ui/shell/BreakoutStyle.gd")
const INK := Color("141310")
const PAPER := Color("fff0df")
const ORANGE := Color("ff4815")
signal show_before(enabled: bool)
signal closed
var bar := HBoxContainer.new()
var flip := Button.new()
var divider := Button.new()
var back := Button.new()
var reference: ImageTexture
var before := true
var split := false
var ratio := 0.5
var generation := 0
var pointer := -1
var device := "keyboard"
var safe := Rect2()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(bar)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation",8)
	for button in [flip,divider,back]:
		bar.add_child(button)
		button.custom_minimum_size = Vector2(188,54)
		button.focus_mode = FOCUS_NONE
		button.add_theme_font_override("font",Fonts.font(true))
		button.add_theme_font_size_override("font_size",21)
		for mode in ["normal","pressed","hover"]:
			var skin := StyleBoxFlat.new()
			skin.bg_color = INK if mode=="normal" else ORANGE
			button.add_theme_stylebox_override(mode,skin)
			button.add_theme_color_override("font_"+mode+"_color" if mode!="normal" else "font_color",PAPER if mode=="normal" else INK)
		Motion.new().attach(button)
	flip.pressed.connect(toggle)
	divider.pressed.connect(toggle_split)
	back.pressed.connect(closed.emit)
	hide()

func layout(rect: Rect2) -> void:
	safe = rect
	bar.position = Vector2(rect.position.x,rect.end.y-78)
	bar.size = Vector2(rect.size.x,54)
	queue_redraw()

func labels(input: String) -> void:
	device = input
	var keys := ["A","X","B"] if device=="gamepad" else ["Пробел","S","Esc"]
	if device=="touch": keys = ["","",""]
	flip.text = ("ПОСЛЕ" if before else "ДО") + "    " + keys[0]
	divider.text = ("ВЕСЬ ЭКРАН" if split else "РАЗДЕЛИТЬ") + "    " + keys[1]
	back.text = "НАЗАД    " + keys[2]
	queue_redraw()

func open() -> void:
	show()
	ratio = 0.5
	_set_mode(true,false)
	Motion.fade(bar)

func close() -> void:
	generation += 1
	reference = null
	pointer = -1
	split = false
	hide()

func toggle() -> void:
	_set_mode(not before,false)

func _set_mode(original: bool, divided: bool) -> void:
	generation += 1
	before = original
	split = divided
	bar.show()
	pointer = -1
	show_before.emit(original)
	labels(device)

func toggle_split() -> void:
	if split or not bar.visible:
		_set_mode(false,false)
		return
	if reference == null:
		_set_mode(true,false)
		var token := generation
		bar.hide()
		queue_redraw()
		for i in 3:
			await RenderingServer.frame_post_draw
			if token != generation: return
		var frame := get_viewport().get_texture().get_image()
		if not frame or frame.is_empty():
			bar.show()
			queue_redraw()
			return
		reference = ImageTexture.create_from_image(frame)
	_set_mode(false,true)

func move(delta: float) -> void:
	ratio = clampf(ratio+delta,0.06,0.94)
	queue_redraw()

func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		match event.keycode if event.keycode else event.physical_keycode:
			KEY_LEFT, KEY_RIGHT:
				if split: move(-0.025 if event.keycode==KEY_LEFT or event.physical_keycode==KEY_LEFT else 0.025)
			KEY_ESCAPE, KEY_F5:
				if not event.echo: closed.emit()
			KEY_S:
				if not event.echo: toggle_split()
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
				if not event.echo: toggle()
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A: toggle()
			JOY_BUTTON_X: toggle_split()
			JOY_BUTTON_B, JOY_BUTTON_Y, JOY_BUTTON_START: closed.emit()
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
				if split: move(-0.05 if event.button_index==JOY_BUTTON_DPAD_LEFT else 0.05)
	elif event is InputEventScreenTouch or event is InputEventMouseButton:
		if event is InputEventMouseButton and event.button_index!=MOUSE_BUTTON_LEFT: return
		var id: int = event.index if event is InputEventScreenTouch else -2
		if not event.pressed:
			if pointer==id: pointer = -1
			return
		if pointer!=-1 or not bar.visible: return
		for button in bar.get_children():
			if button.get_global_rect().has_point(event.position):
				button.pressed.emit()
				return
		if split:
			pointer = id
			move(event.position.x/size.x-ratio)
	elif (event is InputEventMouseMotion and pointer==-2) or (event is InputEventScreenDrag and event.index==pointer):
		move(event.position.x/size.x-ratio)

func _badge(text: String, x: float, color: Color) -> void:
	var pos := Vector2(x,safe.position.y+22)
	draw_rect(Rect2(pos,Vector2(116,40)),color)
	draw_string(Fonts.font(true),pos+Vector2(0,28),text,HORIZONTAL_ALIGNMENT_CENTER,116,22,INK)

func _draw() -> void:
	if not bar.visible: return
	if split and reference:
		var x := roundf(size.x*ratio)
		var mid := Vector2(x,roundf(size.y*.5))
		draw_texture_rect_region(reference,Rect2(0,0,x,size.y),Rect2(Vector2.ZERO,reference.get_size()*Vector2(x/size.x,1)))
		draw_rect(Rect2(x-3,0,6,size.y),INK)
		draw_rect(Rect2(x-1,0,2,size.y),ORANGE)
		draw_circle(mid,28,INK,true,-1,true)
		draw_circle(mid,24,ORANGE,true,-1,true)
		for sign_x in [-1,1]:
			var p := mid+Vector2(6*sign_x,0)
			draw_polyline([p+Vector2.UP*7,p+Vector2(7*sign_x,0),p+Vector2.DOWN*7],INK,3,true)
	if split or before: _badge("ДО",safe.position.x+22,PAPER)
	if split or not before: _badge("ПОСЛЕ",safe.end.x-138,ORANGE)
