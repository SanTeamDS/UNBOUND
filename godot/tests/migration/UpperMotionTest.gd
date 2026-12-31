extends SceneTree
## Drive the real R4 pose pipeline with repeatable turns and speed ramps.
const PLAYER = preload("res://game/player/player_controller.gd")
const RIG = preload("res://game/player/native_humanoid.gd")
var actor := PLAYER.new()
var rig := RIG.new()
var failed := false
var dt := 1.0/60.0

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	if not ok:
		failed = true
		printerr("FAIL ", label)

func step(speed: float, turn := 0.0):
	actor.rotation.y += turn*dt
	rig.update_pose(dt, Vector3.FORWARD*speed, true, "idle" if speed==0 else "free", 0, 0.)

# Compare actual joint rotations against the same clip phase without additives.
func offset(slot: int, speed: float, turn := 0.) -> Vector3:
	var motion = rig._upper_motion
	var frame: Quaternion = motion.frames[slot]
	var bone: int = motion.ids[slot]
	var base: Quaternion = rig._gait.sample(0., Vector3.FORWARD*speed, false, turn).rotations[bone]
	var actual := rig.skeleton.get_bone_pose_rotation(bone)
	return (frame*actual*base.inverse()*frame.inverse()).normalized().get_euler()*180./PI

func run():
	root.add_child(actor)
	actor.setup(rig)
	for rate in [30,60,120]:
		dt=1./rate
		for i in rate: step(0.)
		var chest := offset(1,0.).x
		var shoulder := offset(4,0.).z
		for i in 2*rate: step(0.)
		check(absf(chest-offset(1,0.).x)>.12 or absf(shoulder-offset(4,0.).z)>.12,"breath cycle")
		for i in range(1,rate+1): step(6.2*i/rate)
		var launch := offset(0,6.2).x
		check(launch>.4,"launch forward")
		for direction in [1,-1]:
			for i in rate: step(6.2,direction*2.)
			var roll := offset(1,6.2,direction*2.).z
			var head := offset(3,6.2,direction*2.).y
			check(roll*direction < -1. and head*direction > 2.,"bank and look into turn")
		for i in range(rate-1,-1,-1): step(6.2*i/rate)
		var brake := offset(0,0.).x
		check(brake<-.4,"brake backward")
		var peak: float = rig._upper_motion.effort
		for i in rate*4: step(0.)
		check(peak>.6 and rig._upper_motion.effort<.3,"recover from sprint")
		actor._aim=true
		step(0.)
		check(rig._upper_motion.weight==0.,"aim guard")
		actor._aim=false
		print("Hz ",rate," extra spine pitch (deg) ",launch," / ",brake," recovery ",peak," -> ",rig._upper_motion.effort)
	print("UPPER MOTION ",not failed)
	quit(int(failed))
