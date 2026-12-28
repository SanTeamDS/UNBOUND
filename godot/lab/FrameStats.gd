extends Label

# Wall-clock intervals include presentation waits, unlike physics delta.
var last_us := 0
var elapsed_us := 0
var frames := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(24,22)
	add_theme_stylebox_override("normal", preload("res://lab/Hud.gd").box(Color("101923eb")))
	add_theme_font_size_override("font_size", 18)
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	custom_minimum_size = Vector2(0, 52)
	visibility_changed.connect(_restart)
	_restart()

func _restart() -> void:
	set_process(is_visible_in_tree())
	last_us = Time.get_ticks_usec()
	elapsed_us = 0
	frames = 0
	text = "   FPS …   "

func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	elapsed_us += now - last_us
	last_us = now
	frames += 1
	if elapsed_us >= 1000000:
		var ms := elapsed_us / (1000.0 * frames)
		text = "   %d FPS   ·   %.1f мс   ·   %d%%   " % [roundi(1000.0 / ms), ms, roundi(get_viewport().scaling_3d_scale * 100.0)]
		frames = 0
		elapsed_us = 0
