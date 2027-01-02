extends RefCounted

const ART := preload("res://game/ui/shell/Breakout.png")
const INK := Color("141310")
const PAPER := Color("fff0df")
const ORANGE := Color("ff4815")
const Fonts := preload("res://game/ui/shell/BreakoutStyle.gd")

static func group_title(title: String) -> Label:
	var label := Label.new()
	label.text = title.to_upper()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.custom_minimum_size.y = 36
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font",Fonts.font(true))
	label.add_theme_font_size_override("font_size",19)
	label.add_theme_color_override("font_color",PAPER)
	var strip := StyleBoxFlat.new()
	strip.bg_color = INK
	strip.border_width_left = 7
	strip.border_color = ORANGE
	strip.content_margin_left = 21
	label.add_theme_stylebox_override("normal",strip)
	return label

static func brand() -> TextureRect:
	var logo := TextureRect.new()
	var stamp := AtlasTexture.new()
	stamp.atlas = ART
	stamp.region = Rect2(17,61,189,152)
	logo.texture = stamp
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.custom_minimum_size = Vector2(62,49)
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return logo

static func tab_style(tab: Button) -> void:
	tab.add_theme_font_override("font",Fonts.font(true))
	tab.add_theme_font_size_override("font_size",20)
	for state in ["normal","hover","pressed","hover_pressed"]:
		var skin := StyleBoxFlat.new()
		skin.set_content_margin_all(4)
		var selected: bool = state in ["pressed","hover_pressed"]
		skin.bg_color = INK if selected else (Color("ff481522") if state=="hover" else Color.TRANSPARENT)
		skin.border_width_bottom = 4 if selected else 2
		skin.border_color = ORANGE if state!="normal" else Color("1413104f")
		tab.add_theme_stylebox_override(state,skin)
	for suffix in ["","_hover","_pressed","_hover_pressed"]:
		tab.add_theme_color_override("font"+suffix+"_color",PAPER if suffix.ends_with("pressed") else INK)

static func outline(button: Button) -> void:
	var border := StyleBoxFlat.new()
	border.set_border_width_all(2)
	border.set_content_margin_all(7)
	border.bg_color = Color.TRANSPARENT
	border.border_color = INK
	button.add_theme_stylebox_override("normal",border)
	button.add_theme_color_override("font_color",INK)

static func plate(canvas: Control) -> void:
	var w := canvas.size.x
	var h := canvas.size.y
	if w < 1 or h < 1: return
	# Keep the original poster lettering outside the crop.
	var scale_factor := maxf(w/710.0,h/790.0)
	var src := canvas.size/scale_factor
	var left := clampf(1185-src.x*.5,872,1585-src.x)
	canvas.draw_texture_rect_region(ART,Rect2(Vector2.ZERO,canvas.size),Rect2(Vector2(left,0),src))
	var offset := w*.13
	canvas.draw_colored_polygon([Vector2.ZERO,Vector2(offset,0),Vector2(0,h*.78)],PAPER)
	canvas.draw_line(Vector2(offset+3,0),Vector2(3,h*.78),ORANGE,5,true)
	var width := minf(224,w*.68)
	var height := width*.16
	var y := h-height-28
	canvas.draw_colored_polygon([Vector2(0,y+7),Vector2(w,y-7),canvas.size,Vector2(0,h)],INK)
	canvas.draw_texture_rect_region(ART,Rect2((w-width)*.5,y+15,width,height),Rect2(486,847,616,104))

static func help_icon(canvas: Label) -> void:
	var c := Vector2(34,roundf(canvas.size.y*.5))
	canvas.draw_circle(c,16,ORANGE,true,-1,true)
	canvas.draw_string(Fonts.font(true),c+Vector2(-12,8),"i",HORIZONTAL_ALIGNMENT_CENTER,24,24,INK)

static func stripes(canvas: Control) -> void:
	canvas.draw_texture_rect_region(ART,Rect2(0,0,115,20),Rect2(201,82,662,121))
	canvas.draw_line(Vector2(130,10),Vector2(canvas.size.x-82,10),INK,2)
	for i in 5:
		var x := canvas.size.x-65+i*12
		canvas.draw_line(Vector2(x,17),Vector2(x+6,3),INK,6,true)

static func grain(canvas: ColorRect) -> void:
	# The unprinted strip under the original masthead is our paper stock.
	var patch := Rect2(14,218,402,46)
	for y in range(0,ceili(canvas.size.y),46):
		for x in range(0,ceili(canvas.size.x),402):
			canvas.draw_texture_rect_region(ART,Rect2(Vector2(x,y),patch.size),patch,Color(1,1,1,.42))

# Secondary actions share the same focus treatment as the binding column.
static func action_style(button: Button, secondary := false) -> void:
	for state: String in ["normal","hover","pressed","hover_pressed","focus"]:
		var skin := StyleBoxFlat.new()
		skin.set_content_margin_all(5)
		var focus := state == "focus"
		var active := state.ends_with("pressed")
		skin.bg_color = Color.TRANSPARENT if secondary else Color(INK,.065)
		skin.border_width_bottom = 1 if secondary else 2
		skin.border_color = Color(INK,.24)
		if focus:
			skin.bg_color = Color.TRANSPARENT
			skin.border_color = ORANGE
			skin.set_border_width_all(2)
		elif active or state == "hover":
			skin.bg_color = ORANGE if active else INK
			skin.border_color = ORANGE
		button.add_theme_stylebox_override(state,skin)
		var suffix := "" if state == "normal" else "_"+state
		button.add_theme_color_override("font"+suffix+"_color",PAPER if state=="hover" else INK)
	button.add_theme_font_size_override("font_size",15 if secondary else 17)

static func slider_style(slider: HSlider) -> void:
	slider.custom_minimum_size.y = 44
	for state in ["slider","grabber_area","grabber_area_highlight"]:
		var track := StyleBoxFlat.new()
		track.bg_color = Color(INK,.22) if state=="slider" else ORANGE
		track.content_margin_top = 3
		track.content_margin_bottom = 3
		slider.add_theme_stylebox_override(state,track)
	for state in ["grabber","grabber_highlight"]:
		var thumb := GradientTexture2D.new()
		thumb.width = 16
		thumb.height = 24
		thumb.gradient = Gradient.new()
		var tone := INK if state=="grabber" else ORANGE
		thumb.gradient.colors = PackedColorArray([tone,tone])
		slider.add_theme_icon_override(state,thumb)
