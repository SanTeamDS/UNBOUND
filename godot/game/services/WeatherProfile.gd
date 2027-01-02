extends RefCounted
## Indices 0..3 are part of the original settings file format.
enum { CLEAR, WET, RAIN, DOWNPOUR, OVERCAST, HAZE, FOG, DRIZZLE, STORM }
const LABELS := ["Сухо","После дождя","Дождь","Ливень","Пасмурно","Дымка","Туман","Морось","Гроза"]
const START := [0.0,180.0,75.0,125.0,40.0,21.0,266.0,60.0,137.0]
const PERIOD := 300.0
# Cloud opacity, suspended moisture, wind strength, electrical activity.
const AIR := [
	Vector4.ZERO, Vector4(.34,.17,.22,0), Vector4(.78,.13,.55,0), Vector4(1,.18,1,0),
	Vector4(.94,.06,.42,0), Vector4(.18,.48,.06,0), Vector4(.82,1,.04,0),
	Vector4(.86,.40,.19,0), Vector4(1,.29,1,1),
]
const FRONTS := [CLEAR,HAZE,OVERCAST,DRIZZLE,RAIN,DOWNPOUR,STORM,WET,FOG,CLEAR]

var cloud := 0.0
var mist := 0.0
var wind := 0.0
var storm := 0.0

func sample(mode: int, clock := -1.0) -> void:
	var air: Vector4 = AIR[mode]
	if clock >= 0.0:
		for i in range(1, FRONTS.size()):
			var a: int = FRONTS[i-1]
			var b: int = FRONTS[i]
			var end: float = PERIOD if b == CLEAR else START[b]
			if clock <= end:
				air = AIR[a].lerp(AIR[b],smoothstep(START[a],end,clock))
				break
	cloud = air.x
	mist = air.y
	wind = air.z
	storm = air.w

# The same curve drives manual presets and the cycle, so starting a front
# never changes the road film applied to the tyres.
static func rates(mode: int) -> Vector2:
	return cycle_water(START[mode])

static func cycle_water(t: float) -> Vector2:
	var rain := .48*smoothstep(45,75,t) + .52*smoothstep(95,125,t) - smoothstep(145,180,t)
	var water := .65*smoothstep(45,75,t) + .35*smoothstep(95,125,t)
	water -= .15*smoothstep(155,180,t) + .85*smoothstep(180,PERIOD,t)
	return Vector2(clampf(rain,0,1),clampf(water,0,1))
