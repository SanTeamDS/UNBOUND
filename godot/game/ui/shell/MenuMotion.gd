extends Control
## Painted feedback only. Never move a hit target or defer its action.
const PAPER := Color("fff0df")
const INK := Color("141310")
const CHANNEL := &"_breakout_reveal"
var sweep := 1.0
var punch := 0.0
var _shine: Tween
var _impact: Tween
var _paint := StyleBoxFlat.new()

func attach(button: BaseButton) -> void:
	name = "Motion"
	mouse_filter = MOUSE_FILTER_IGNORE
	button.add_child(self)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	button.theme_changed.connect(_sync_shape)
	_sync_shape()
	button.focus_entered.connect(highlight)
	button.mouse_entered.connect(highlight)
	button.button_down.connect(press)
	button.pressed.connect(press)

func _sync_shape() -> void:
	var button := get_parent() as BaseButton
	var face := button.get_theme_stylebox("pressed") as StyleBoxFlat
	_paint.skew = face.skew if face else Vector2.ZERO
	# Skewed StyleBoxFlat corners extend outside the rectangular hit area.
	clip_contents = _paint.skew == Vector2.ZERO
	queue_redraw()

static func replace_tween(node: Control) -> Tween:
	var previous: Tween = node.get_meta(CHANNEL) if node.has_meta(CHANNEL) else null
	if previous and previous.is_valid(): previous.kill()
	var tween := node.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	node.set_meta(CHANNEL,tween)
	return tween

static func fade(node: Control, duration := 0.16, start := 0.4) -> void:
	var tween := replace_tween(node)
	node.modulate.a = start
	tween.tween_property(node,"modulate:a",1.0,duration)

static func cascade(page: Control) -> void:
	var tween := replace_tween(page).set_parallel()
	for i in mini(9,page.get_child_count()):
		var row := page.get_child(i) as Control
		row.modulate.a = 0.22
		tween.tween_property(row,"modulate:a",1.0,0.16).set_delay(i*0.016)

func highlight() -> void:
	if get_parent().disabled or not is_visible_in_tree(): return
	if _shine and _shine.is_valid(): _shine.kill()
	_shine = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_shine.tween_method(_shine_frame,0.0,1.0,0.32)

func press() -> void:
	if not is_visible_in_tree(): return
	if _impact and _impact.is_valid(): _impact.kill()
	_impact = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_impact.tween_method(_press_frame,punch,1.0,0.045)
	_impact.tween_method(_press_frame,1.0,0.0,0.19)

func _shine_frame(t: float) -> void:
	sweep = t
	queue_redraw()

func _press_frame(t: float) -> void:
	punch = t
	queue_redraw()

func _band(x: float, width: float, color: Color) -> void:
	var left := maxf(x,0)
	var right := minf(x+width,size.x)
	if right <= left: return
	_paint.bg_color = color
	draw_style_box(_paint,Rect2(left,0,right-left,size.y))

func _draw() -> void:
	if sweep < 1 and not clip_contents:
		var width := size.x*.22
		var offset := lerpf(-width,size.x+width*.14,sweep)
		_band(offset,width,Color(PAPER,.23))
		_band(offset-width*.14,3,Color(PAPER,.46))
	elif sweep < 1:
		var w := size.x*.22
		var x := lerpf(-w,size.x+size.y,sweep)
		var d := Vector2(-size.y*.46,size.y)
		var p := Vector2(x,0)
		var edge := Vector2(w,0)
		draw_colored_polygon([p,p+edge,p+edge+d,p+d],Color(PAPER,.23))
		draw_line(p-edge*.14,p-edge*.14+d,Color(PAPER,.46),3,true)
	if punch > 0.001:
		# Keep the theme's single focus border. Pulse inside the same silhouette.
		var width := size.x*punch
		_band((size.x-width)*.5,width,Color(INK,punch*.16))

