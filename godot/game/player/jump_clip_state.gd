extends RefCounted
## Kevin Iglesias - Human Basic Motions 2.4 FREE; native source exact imported
## joint keys. Select an animation and source time from real physics events.
## No scripted joint poses, IK, or synthesized keys. The only offset is a
## source-measured whole-character support correction after Root extraction.
## The publisher supplies one jump style, not two. Both actual physics
## stand/run jumps use the same authored clip (different duration/momentum).
const SOURCE_APEX := 0.5000
const SOURCE_CONTACT := 0.933333333333333
const SOURCE_END := 1.533333333333333
const FALL_LEN := 1.0
const LAND_CONTACT := 0.0666666666666667
const LAND_END := 0.666666666666667
const SOURCE_RATE := 60.0
const FULL_SOLE = [0.0003, -0.2012, -0.3483, -0.4078, -0.4155, -0.4075, -0.3932, -0.3678, -0.3295, -0.2953, -0.2533, -0.2188, -0.1823, -0.1517, -0.1204, -0.0865, -0.0517, -0.016, 0.0209, 0.0565, 0.0931, 0.1258, 0.1591, 0.1862, 0.2137, 0.2333, 0.2531, 0.2646, 0.2762, 0.2799, 0.2835, 0.281, 0.2785, 0.2707, 0.263, 0.2497, 0.2368, 0.2186, 0.2012, 0.1796, 0.1591, 0.136, 0.1143, 0.0917, 0.0708, 0.0503, 0.0315, 0.014, -0.0018, -0.0149, -0.0256, -0.0354, -0.0429, -0.0626, -0.0762, -0.0445, 0.0003, -0.0126, 0.0003, -0.0096, 0.0003, -0.0002, 0.0003, 0.0002, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0002, 0.0003, 0.0001, 0.0003, 0.0001, 0.0003, 0.0, 0.0003, 0.0, 0.0003, 0.0, 0.0003, 0.0001, 0.0003, -0.0001, 0.0003, -0.0008, 0.0003, -0.0011, 0.0003, 0.0, 0.0003]
const LAND_SOLE = [-0.0429, -0.0626, -0.0763, -0.0445, 0.0003, -0.0126, 0.0003, -0.0096, 0.0003, -0.0002, 0.0003, 0.0002, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0002, 0.0003, 0.0001, 0.0003, 0.0001, 0.0003, 0.0, 0.0003, -0.0, 0.0003, 0.0, 0.0003, 0.0001, 0.0003, -0.0001, 0.0003, -0.0008, 0.0003, -0.0011, 0.0003, 0.0, 0.0003]
var _land_variant := "normal"
var _mode := "none"
var _land_elapsed := 0.0
var _fall_elapsed := 0.0
var _land_duration := .23
var _land_from_full := false
var _last_action := ""
var _flight_overrun := 0.0

func reset() -> void:
	_mode="none"
	_land_elapsed=0.0
	_fall_elapsed=0.0
	_last_action=""
	_flight_overrun=0.0

## Sample a published source at its native time base. Calibration is measured
## on the actual normalized Kevin skin at 60Hz, after removing Root position.
func _sole_at(table:Array,t:float)->float:
	var frame:=clampf(t*SOURCE_RATE,0.0,float(table.size()-1))
	var a:=floori(frame)
	return lerpf(float(table[a]),float(table[mini(a+1,table.size()-1)]),frame-float(a))

func choose(action:String,kind:String,phase:float,vy:float,takeoff_speed:float,grounded:bool,dt:float=1.0/60.0,variant:String="normal")->Dictionary:
	var delta:=clampf(dt,0.,.10)
	var p:=clampf(phase,0.,1.)
	if action in ["climb","mantle","vault"]:
		reset()
		return {}
	if not grounded and action in ["jump","fall"]:
		# Controller phase is monotone across a real ballistic jump and 0
		# for an unpowered ledge fall. An extended drop outlasts the clip.
		if action=="jump" or p>0.0 or _mode=="jump_full":
			# Retain the authored contact phase for the normal collision-frame
			# rounding error. Only a genuinely prolonged descent selects Fall.
			if p<.985:_flight_overrun=0.0
			else:_flight_overrun+=delta
			if p<.985 or (_mode=="jump_full" and _flight_overrun<.14):
				_mode="jump_full"
				var t:=lerpf(0.0,SOURCE_APEX,p*2.0) if p<=.5 else lerpf(SOURCE_APEX,SOURCE_CONTACT,(p-.5)/.5)
				# Physical root follows the collision body, not the clip's root.
				# Normalized source sole is negative during the first push-off.
				# Only the minimum support offset needed to avoid floor clipping
				# is returned, preserving all authored bones and their motion.
				var impulse:=5.95 if kind=="run" else 5.35
				var ballistic_height:=maxf(0.0,4.0*(impulse*impulse/30.0)*p*(1.0-p))
				var offset:=maxf(0.0,-_sole_at(FULL_SOLE,t)-ballistic_height+.008)
				_last_action=action
				return {"clip":"jump_full","time":t,"root_offset_y":offset}
		if _mode!="fall":_fall_elapsed=0.0
		_mode="fall"
		_fall_elapsed+=delta
		_last_action=action
		return {"clip":"fall","time":fposmod(_fall_elapsed,FALL_LEN),"root_offset_y":0.0}
	if grounded and ((action=="land" and _mode in ["jump_full","fall","land"]) or (_mode=="land" and _land_elapsed<_land_duration)):
		if _mode=="land" and _land_variant=="roll" and variant!="roll":
			reset();return {}
		if _mode!="land":
			_land_variant=variant
			_land_from_full=_mode=="jump_full"
			_land_elapsed=0.0
			# Recovery continues visually after the short physical contact
			# window, without imposing a movement lock. Blend to native gait
			# during this interval, rather than playing 0.60s at triple speed.
			_land_duration=clampf(.55+maxf(0.0,absf(vy)-4.5)*.025,.55,.65)
			if variant=="brace":_land_duration=.82
			elif variant=="roll":_land_duration=1.08
		else:_land_elapsed+=delta
		_mode="land"
		var w:=clampf(_land_elapsed/maxf(_land_duration,.001),0.,1.)
		if _land_variant in ["brace","roll"]:
			return {"clip":"land_"+_land_variant,"time":w*_land_duration,"root_offset_y":0.0,"recovery_progress":w,"impact_variant":_land_variant}
		var clip:="jump_full" if _land_from_full else "jump_land"
		var t:=lerpf(SOURCE_CONTACT,SOURCE_END,w) if _land_from_full else lerpf(LAND_CONTACT,LAND_END,w)
		var offset:=maxf(0.0,-_sole_at(FULL_SOLE if _land_from_full else LAND_SOLE,t)+.002)
		_last_action=action
		return {"clip":clip,"time":t,"root_offset_y":offset,"recovery_progress":w}
	# Parkour's own authored recovery is not replaced by a jump landing.
	reset()
	return {}
