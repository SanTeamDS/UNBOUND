extends OptionButton
## OptionButton retains the profile's stable indices. Only supported steps appear on the rail.
const INK := Color("141310")
const PAPER := Color("fff0df")
const ORANGE := Color("ff4815")
const PAD := 25.0
const MAX_VISUAL_MARKS := 13
var binary := false
var caption: Label
var _position := -1.0
var _slide: Tween
var _lit := 0.0
var _highlight: Tween

func _reset() -> void:
	if _slide and _slide.is_valid(): _slide.kill()
	if _highlight and _highlight.is_valid(): _highlight.kill()
	_position = -1.0
	_lit = 0.0
	queue_redraw()

func _move(index: int) -> void:
	var values := steps()
	var target := float(values.find(index))/maxi(values.size()-1,1)
	if _slide and _slide.is_valid(): _slide.kill()
	if _position < 0 or not is_visible_in_tree():
		_position = target
		return
	_slide = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.tween_method(_travel,_position,target,0.16 if binary else 0.105)

func _travel(value: float) -> void:
	_position = value
	queue_redraw()

func _focus() -> void:
	if _highlight and _highlight.is_valid(): _highlight.kill()
	var active := not disabled and (has_focus() or is_hovered())
	_highlight = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_highlight.tween_method(_light,_lit,1.0 if active else 0.0,0.14)

func _light(value: float) -> void:
	_lit = value
	queue_redraw()

func configure(label: Label, toggle: bool) -> void:
	caption = label
	binary = toggle
	fit_to_longest_item = false
	custom_minimum_size = Vector2(260,56)
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_icon_override("arrow",ImageTexture.new())
	for slot in ["normal","hover","pressed","hover_pressed","focus","disabled"]:
		add_theme_stylebox_override(slot,StyleBoxEmpty.new())
	for suffix in ["","_focus","_hover","_pressed","_hover_pressed","_disabled"]:
		add_theme_color_override("font"+suffix+"_color",Color.TRANSPARENT)
	focus_entered.connect(_focus)
	focus_exited.connect(_focus)
	mouse_entered.connect(_focus)
	mouse_exited.connect(_focus)
	visibility_changed.connect(_reset)
	item_selected.connect(_move)

func steps() -> Array[int]:
	var result: Array[int] = []
	for i in item_count:
		if not is_item_disabled(i): result.append(i)
	return result

func step(delta: int) -> void:
	var values := steps()
	if disabled or values.is_empty(): return
	choose(values[clampi(values.find(selected)+delta,0,values.size()-1)])

func choose(index: int) -> void:
	if disabled or index == selected or is_item_disabled(index): return
	select(index)
	item_selected.emit(index)
	queue_redraw()

# Only the rail captures a mouse drag. The two end arrows move one step.
func tap(global_x: float) -> bool:
	if binary:
		choose(1-selected)
		return false
	var local_x := global_x-global_position.x
	if local_x < 16 or local_x > size.x-16:
		step(-1 if local_x < 16 else 1)
		return false
	point(global_x)
	return true

func point(global_x: float) -> void:
	var values := steps()
	if values.is_empty(): return
	var t := clampf((global_x-global_position.x-PAD)/(size.x-PAD*2),0,1)
	choose(values[roundi(t*(values.size()-1))])

func _draw() -> void:
	if selected < 0 or not caption: return
	var hot := not disabled and (has_focus() or is_hovered())
	var fg := Color("85796e") if disabled else INK
	var mark := ORANGE if not disabled else Color("968c81")
	var start := caption.global_position.x-global_position.x
	var bounds := Rect2(start,0,size.x-start,size.y)
	if _lit>0.001:
		draw_rect(bounds,Color(ORANGE,.17*_lit))
		draw_rect(Rect2(start,size.y*(1-_lit)*.5,4,size.y*_lit),ORANGE)
	var values := steps()
	var target := float(maxi(0,values.find(selected)))/maxi(1,values.size()-1)
	if not _slide or not _slide.is_valid(): _position = target
	draw_line(Vector2(start,size.y-1),size-Vector2.DOWN,Color("14131035"),1)
	var font := get_theme_font("font")
	var title := get_item_text(selected)
	var y := roundf(size.y*.5)
	if binary:
		var on := selected==1
		var b := Vector2(size.x-PAD-14,y)
		var a := b-Vector2(30,0)
		var color := Color("756b61").lerp(mark,_position)
		var track := Rect2(a-Vector2(16,14),Vector2(62,28))
		draw_rect(track,color)
		var thumb := a.lerp(b,_position)
		draw_rect(Rect2(thumb-Vector2(12,10),Vector2(24,20)),INK if on else PAPER)
		for i in [-2,2]:
			draw_line(thumb+Vector2(i,-5),thumb+Vector2(i,5),PAPER if on else INK,1)
		draw_string(font,Vector2(0,y+6),title,HORIZONTAL_ALIGNMENT_RIGHT,a.x-28,17,fg)
		return
	var rail := size.x-2*PAD
	var x := roundf(PAD+_position*rail)
	var h := size.y-14
	draw_string(font,Vector2(PAD,23),title,HORIZONTAL_ALIGNMENT_CENTER,rail,17,fg)
	# Keep the visual rail readable even when the value has hundreds of steps.
	# The value resolution remains unchanged; only tick marks are normalized.
	draw_rect(Rect2(PAD+2,h-3,rail-4,6),Color("cbbbac"))
	if x > PAD+2:
		draw_rect(Rect2(PAD+2,h-3,minf(rail-4,x-PAD-2),6),mark)
	var mark_count := mini(MAX_VISUAL_MARKS, values.size())
	var mark_spacing := rail/maxi(1,mark_count-1)
	for i in mark_count:
		var at := Vector2(roundf(PAD+i*mark_spacing),h)
		draw_line(at-Vector2(0,5),at+Vector2(0,5),fg,1)
	draw_rect(Rect2(x-7,h-9,14,18),fg)
	draw_line(Vector2(x,h-5),Vector2(x,h+5),PAPER,2)
	if hot:
		for sign_x in [-1,1]:
			var center := Vector2(size.x*.5+sign_x*(rail*.5+14),h)
			var dx := Vector2(3*sign_x,0)
			draw_polyline([center-dx+Vector2.UP*5,center+dx,center-dx+Vector2.DOWN*5],fg,2,true)
