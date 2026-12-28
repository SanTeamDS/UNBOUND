extends RefCounted
## Purely visual hand-off for rigid inventory models. The game changes mode
## immediately; a gesture or aim cancels this layer in the same frame.
const LOWER_TIME := 0.090
const LIFT_TIME := 0.145
var selected := -1
var displayed := -1
var elapsed := 0.0
var dip := 0.0
var start_dip := 0.0
var running := false
var suspended := false

func reset(mode:int)->void:
	selected = mode
	displayed = mode
	elapsed = 0.0
	dip = 0.0
	start_dip = 0.0
	running = false
	suspended = false

func suspend(mode:int)->float:
	# Traversal has exclusive use of the hands. On ordinary landing or
	# return to foot mode, draw again instead of popping in mid-crossfade.
	reset(mode)
	displayed = 0
	suspended = true
	return 0.0

func advance(mode:int, delta:float, urgent:bool)->float:
	if selected < 0 or urgent:
		reset(mode)
		return 0.0
	if suspended:
		reset(0)
	if selected != mode:
		selected = mode
		start_dip = dip
		elapsed = 0.0
		running = true
	if not running:
		return 0.0
	elapsed += maxf(delta,0.0)
	if elapsed < LOWER_TIME:
		dip = lerpf(start_dip,1.0,smoothstep(0.0,LOWER_TIME,elapsed))
	else:
		displayed = selected
		dip = 1.0 - smoothstep(LOWER_TIME,LOWER_TIME+LIFT_TIME,elapsed)
		if elapsed >= LOWER_TIME + LIFT_TIME:
			running = false
	return dip
