extends SceneTree
## Runtime test against the same source animation and 55-bone local skeleton as
## the game. It does not import, distribute or modify the source asset banks.
const Selector=preload("res://game/player/jump_clip_state.gd")
var bad:=0
var checks:=0
var comparisons:=0
var peak_degrees:=0.0
var max_overrun:=0.0

func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:
		bad+=1
		if bad<=12:push_error(label)

func _initialize()->void:
	call_deferred("_run")

func capture(rig:Skeleton3D,clip:Animation,t:float)->Array[Quaternion]:
	var out:Array[Quaternion]=[]
	for i in rig.get_bone_count():out.append(rig.get_bone_rest(i).basis.get_rotation_quaternion())
	for track in clip.get_track_count():
		if clip.track_get_type(track)!=Animation.TYPE_ROTATION_3D:continue
		var path:=clip.track_get_path(track)
		if path.get_subname_count()==0:continue
		var i:=rig.find_bone(path.get_subname(0))
		if i>=0:out[i]=clip.rotation_track_interpolate(track,t).normalized()
	return out

func lead_fixture(selector)->void:
	var sk:=Skeleton3D.new()
	for n in [&"LeftFoot",&"RightFoot"]:
		sk.add_bone(n)
		var b:=sk.find_bone(n)
		sk.set_bone_rest(b,Transform3D.IDENTITY)
		sk.reset_bone_pose(b)
	root.add_child(sk)
	selector.configure_rig(sk)
	for sign_value in [-1.,1.]:
		sk.set_bone_pose_position(0,Vector3(0.,0.,sign_value*.15))
		sk.set_bone_pose_position(1,Vector3(0.,0.,-sign_value*.15))
		selector.reset()
		var launch:Dictionary=selector.choose("jump","run",.12,3.,4.7,false)
		check(is_equal_approx(float(launch.lead_leg),sign_value),"support lead")
		sk.set_bone_pose_position(0,Vector3(0.,0.,-sign_value*.30))
		var mid:Dictionary=selector.choose("jump","run",.34,2.,4.7,false)
		check(is_equal_approx(float(mid.lead_leg),sign_value),"lead changed mid-flight")
	sk.free()

# Exercise different render and physics tick combinations, not just equal rates.
func flat_cross_rate(selector)->void:
	for physics_hz in [20,30,60,120]:
		for render_hz in [20,30,60,120]:
			for offset in [0.,.35,.75]:
				for impulse in [5.35,5.95]:
					var kind:="run" if impulse>5.5 else "stand"
					selector.reset()
					var v:float=impulse
					var h:=0.
					var ticks:=0
					var tick:=1./float(physics_hz)
					var frame:=1./float(render_hz)
					for i in render_hz*2:
						var now:float=(float(i)+float(offset))*frame
						while float(ticks+1)*tick<=now+0.00000001 and (ticks==0 or h>0.):
							if ticks>0:v-=15.*tick
							h+=v*tick;ticks+=1
						if ticks==0:continue
						if h<=0.:break
						var phase:=minf(1.,float(ticks)*tick/(2.*float(impulse)/15.))
						var c:Dictionary=selector.choose("jump" if v>0.12 else "fall",kind,phase,v,3.,false,frame)
						check(c.clip=="jump_full","false falling transition over flat ground at %d/%d"%[physics_hz,render_hz])

func _run()->void:
	var selector=Selector.new()
	lead_fixture(selector)
	flat_cross_rate(selector)
	var packed:=load("res://native_assets/native_body.scn") as PackedScene
	var bank:=load("res://native_assets/jump_native.res") as AnimationLibrary
	var land:=load("res://native_assets/landing_motion.res") as AnimationLibrary
	if packed==null or bank==null or land==null:
		push_error("Jump QA requires the private runtime rig and banks");quit(2);return
	var model:=packed.instantiate()
	root.add_child(model)
	var rig:=model.get_node("GeneralSkeleton") as Skeleton3D
	check(rig.get_bone_count()==55,"native bone count")
	selector.configure_rig(rig)
	var clip:=bank.get_animation(&"jump_full")
	var ids:=PackedInt32Array()
	for n in Selector.AIR_BONES:ids.append(rig.find_bone(n))
	for hz in [20,30,60,120]:
		var dt:=1./float(hz)
		for speed in [0.,1.45,3.,5.8]:
			selector.reset()
			var previous:=-1.
			for i in range(hz+1):
				var p:=float(i)/float(hz)
				var row:Dictionary=selector.choose("jump" if p<.5 else "fall","run" if speed>1.25 else "stand",p,lerpf(5.35,-5.35,p),speed,false,dt)
				if row.clip=="fall":continue
				check(float(row.time)+.0001>=previous,"native clock ran backwards")
				previous=float(row.time)
				var native:=capture(rig,clip,row.time)
				var modified:=native.duplicate()
				selector.adapt_sample({"rotations":modified},row)
				var masked:=native.duplicate()
				selector.adapt_sample({"rotations":masked},row,0.)
				if absf(p-.5)<.00001:
					for direction in [Vector3.BACK,Vector3.LEFT,Vector3.RIGHT,Vector3.ZERO]:
						var sideways:=native.duplicate()
						selector.adapt_sample({"rotations":sideways},row,1.,direction)
						check(sideways==native,"forward stride used for stationary/strafe/reverse")
				for j in rig.get_bone_count():
					comparisons+=1
					var a:Quaternion=modified[j]
					var b:Quaternion=native[j]
					var angle:=rad_to_deg(a.angle_to(b))
					peak_degrees=maxf(peak_degrees,angle)
					check(a.is_finite() and a.is_normalized(),"invalid quaternion")
					check(angle<12.15,"rotation cap")
					check(masked[j]==native[j],"wall reach was overridden")
					if not ids.has(j) or speed==0. or p<=.10 or p>=.84:
						check(a==b,"unexpected edited channel/phase")
				if absf(p-.5)<.00001:
					if speed==0.:check(is_zero_approx(float(row.stride_air)),"idle pose changed")
					if speed>4.:check(float(row.stride_air)>.99,"sprint not differentiated")
		# Terminal source contact cannot stall for the old 140 ms after
		# the trajectory has already crossed the same-level landing plane.
		selector.reset();selector.choose("fall","run",.96,-5.7,5.,false,dt)
		var held:=0.
		for i in 12:
			var c:Dictionary=selector.choose("fall","run",1.,-7.5,5.,false,dt)
			if c.clip=="fall":break
			held+=dt
		max_overrun=maxf(max_overrun,held)
		check(held<=.0251,"overextended flight held")
		# Both raised-platform and ordinary floor contacts must be continuous.
		for p in [.64,.986]:
			selector.reset();selector.choose("fall","run",p,-4.,5.,false,dt)
			var c:Dictionary=selector.choose("land","run",1.,-4.8,5.,true,dt)
			check(c.clip=="jump_full" and c.contact_blend==(p<.9),"contact crossfade selection")
			var c2:Dictionary=selector.choose("land","run",1.,-4.8,5.,true,dt)
			check(c2.contact_blend==c.contact_blend,"contact key changed twice")
		for variant in ["normal","brace","roll"]:
			selector.reset();selector.choose("fall","stand",0.,-8.,0.,false,dt)
			var last:=-1.
			for i in int(ceil(1.13/dt)):
				var c:Dictionary=selector.choose("land" if i<2 else "free","stand",1.,-9.,2.,true,dt,variant)
				if c.is_empty():break
				var lib:=bank if variant=="normal" else land
				check(lib.has_animation(c.clip),"missing landing source")
				check(float(c.recovery_progress)>=last,"recovery restarted")
				last=float(c.recovery_progress)
				check(not c.has("stride_air"),"contact hand/roll pose changed")
			check(last>.94,"recovery did not complete")
		# Harder hand-braced impacts leave the initial authored palm event
		# on-time but take longer to stand. The roll stays synced to physics.
		var brace_times:Array[float]=[]
		for impact in [-6.25,-10.5]:
			selector.reset();selector.choose("fall","stand",0.,impact,2.,false,dt)
			for i in range(roundi(.60/dt)+1):
				var c:Dictionary=selector.choose("land","stand",1.,impact,2.,true,dt,"brace")
				if float(i)*dt<=.34:check(absf(float(c.time)-float(i)*dt)<.00001,"hand plant retimed")
				if i==roundi(.60/dt):brace_times.append(c.time)
		check(brace_times[0]>brace_times[1]+.025,"impact strength did not modulate recovery")
		selector.reset();selector.choose("jump","run",.4,1.8,5.,false,dt)
		check(selector.choose("climb","run",.41,1.6,5.,false,dt).is_empty(),"jump overrode parkour")
		# The renderer can miss the intervening physics climb/release step.
		# An unpowered drop must NEVER rewind a previous powered jump.
		for phase in [.34,.64,.98]:
			selector.reset();selector.choose("jump" if phase<.5 else "fall","run",phase,2.,5.,false,dt)
			var released:Dictionary=selector.choose("fall","run",0.,-.35,0.,false,dt)
			check(released.clip=="fall" and not released.has("stride_air"),"stale powered jump leaked after grip release")
			var c:Dictionary=selector.choose("land","stand",1.,-6.,0.,true,dt)
			check(c.clip=="jump_land","released ledge fall used powered touchdown")
		# Distinct physical launch IDs prevent jump_full T=0 from being
		# played under the same animation key as a preceding T>contact pose.
		selector.reset()
		var last_epoch:=-1
		for attempt in 4:
			var start:Dictionary=selector.choose("jump","run",.021,5.95,5.6,false,dt)
			var epoch:=int(start.get("flight_epoch",-1))
			check(epoch>last_epoch,"powered jump epoch reused on immediate re-launch")
			last_epoch=epoch
			for phase in [.34,.65,.986]:
				var c:Dictionary=selector.choose("jump" if phase<.5 else "fall","run",phase,2.,5.6,false,dt)
				check(int(c.get("flight_epoch",-1))==epoch,"flight epoch changed midjump")
			var c:Dictionary=selector.choose("land","run",1.,-5.8,5.6,true,dt)
			check(int(c.get("flight_epoch",-1))==epoch and not c.contact_blend,"same-floor contact broke continuity")
		selector.reset();selector.choose("jump","run",.94,-5.7,5.6,false,dt)
		var long_drop:Dictionary=selector.choose("fall","run",1.,-7.8,5.6,false,dt)
		check(long_drop.clip=="fall" and not long_drop.has("flight_epoch"),"epoch leaked into long drop")
		check(selector.choose("climb","run",1.,-7.8,5.6,false,dt).is_empty(),"epoch displaced actual catch")
		var released:Dictionary=selector.choose("fall","run",0.,-.35,0.,false,dt)
		check(released.clip=="fall" and not released.has("flight_epoch"),"epoch leaked into grip release")

	print("PROCEDURAL JUMP ",("PASS" if bad==0 else "FAIL")," checks=",checks," compared_joints=",comparisons," peak_delta_deg=",snappedf(peak_degrees,.01)," max_overrun_seconds=",snappedf(max_overrun,.001)," fail=",bad)
	model.free()
	quit(0 if bad==0 else 1)
