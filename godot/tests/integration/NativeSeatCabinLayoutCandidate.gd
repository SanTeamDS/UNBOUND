extends RefCounted
## Sport97 real cabin geometry measured from the shipped model:
## driver carpet top y .300; sill marker .350; cushion top .474-.489
## about seat marker z+.24..+.36; dashboard skirt y .60 above footwell.
## This layout is expressed relative to that profile's actual anchors, not
## coordinates in the world or old limb dimensions. Other vehicles still
## require their own measured seat profile; no generic fit is asserted.
var d:RefCounted
var seat:=Vector3.ZERO
var sill:=Vector3.ZERO
var wheel:=Vector3.ZERO
var foot_floor:=0.
var cushion:=0.
var ankle:=[.13,.13]
var final_targets:Array[Vector3]=[]
var leg_lengths:Array[float]=[]
var shoe_yaw:Array[float]=[deg_to_rad(10.),deg_to_rad(10.)]
var shoe_pitch:Array[float]=[deg_to_rad(-9.),deg_to_rad(-9.)]
var sole_basis:Array[Basis]=[]
var hip_target:=Vector3.ZERO
var ready:=false

func setup(driver:RefCounted)->void:
	d=driver
	seat=d.car.to_local(d.car.get_anchor("seat_driver").origin)
	sill=d.car.to_local(d.car.get_anchor("sill_left").origin)
	wheel=d.car.to_local((d.car.get_anchor("wheel_grip_l").origin+d.car.get_anchor("wheel_grip_r").origin)*.5)
	if not seat.is_finite() or not sill.is_finite() or not wheel.is_finite():return
	# These measured supports belong to the actually enabled Sport97 profile.
	foot_floor=sill.y-.050
	cushion=seat.y-.101
	# Use the actual currently loaded skin and bone chain. Sole-to-ankle
	# dimensions are not fixed 105mm or copied from the old mannequin.
	var hip_width:float=d.world("LeftUpperLeg").distance_to(d.world("RightUpperLeg"))
	var spread:=clampf(hip_width*.47,.075,.115)
	for side in 2:
		var name:="Left" if side==0 else "Right"
		var a:Vector3=d.world(name+"UpperLeg")
		var k:Vector3=d.world(name+"LowerLeg")
		var f:Vector3=d.world(name+"Foot")
		var length:=a.distance_to(k)+k.distance_to(f)
		leg_lengths.append(length)
		var low:=sole_min(side)
		if is_finite(low):ankle[side]=clampf(f.y-low,.055,.20)
		# Available Sport footwell is behind the pedal plane and in front
		# of the cushion's front lip. Toe/heel skin goes under the dash.
		# The real pedal/under-dash surfaces begin at z ~= wheel.z-.43
		# above the floor, so avoid putting the ELEVATED portion of the
		# actual shoe through them. A low toe can sit beneath the pedal.
		var high_span:=upper_shoe_forward_span(side,f)
		# Calibrated by exact triangle search of imported Sport97 carpet/
		# pedal/shell geometry (not the older foot-position guesses).
		# Larger shoe uppers retreat, never push into the actual pedals.
		var z:=wheel.z+(-.290 if side==0 else -.246)+maxf(0.,high_span-.18)*.5
		var lateral:=clampf(hip_width*(.72 if side==0 else .44),.015,.135)
		var x:=seat.x+(-lateral if side==0 else lateral)
		final_targets.append(Vector3(x,foot_floor+float(ankle[side])+.035,z))
		# Capture actual avatar's shoe bind/frame in an anatomical actor
		# coordinate system. Normalize heading without guessing bone axes.
		var foot_id:int=d.ids[name+"Foot"]
		var actor_basis:Basis=d.p.global_basis.orthonormalized()
		var rel:Basis=(actor_basis.inverse()*d.sk.global_basis*d.sk.get_bone_global_pose(foot_id).basis).orthonormalized()
		var toe:Vector3=actor_basis.inverse()*(d.world(name+"Toes")-f)
		toe.y=0.;toe=toe.normalized()
		var theta:=atan2(Vector3.UP.dot(toe.cross(Vector3.FORWARD)),clampf(toe.dot(Vector3.FORWARD),-1.,1.))
		sole_basis.append(Basis(Vector3.UP,theta)*rel)
	# Existing seat anchor is approximately anatomical pelvis; settle a few
	# cm deeper on the cushion, short of the true backrest at z+.42..+.48.
	hip_target=seat+Vector3(0,.005,.080)
	ready=true

func upper_shoe_forward_span(side:int,ankle_world:Vector3)->float:
	var span:=0.
	var frames:Dictionary={}
	var forward:Vector3=-d.p.global_basis.z.normalized()
	for row in d._sole_contact.points[side]:
		var v:=Vector3.ZERO
		for influence in row:
			var id:int=influence[0]
			if not frames.has(id):frames[id]=d.sk.global_transform*d.sk.get_bone_global_pose(id)
			v+=(frames[id]*Vector3(influence[1]))*float(influence[2])
		if v.y-ankle_world.y>-.06:
			span=maxf(span,(v-ankle_world).dot(forward))
	return clampf(span,.065,.26)

func sole_min(side:int)->float:
	var low:=INF
	var frames:Dictionary={}
	for row in d._sole_contact.points[side]:
		var v:=Vector3.ZERO
		for influence in row:
			var id:int=influence[0]
			if not frames.has(id):frames[id]=d.sk.global_transform*d.sk.get_bone_global_pose(id)
			v+=(frames[id]*Vector3(influence[1]))*float(influence[2])
		low=minf(low,v.y)
	return low

func path(side:int,t:float)->Vector3:
	var h:float=ankle[side]
	var target:=final_targets[side]
	# Route the shoe forward while still outside. It crosses the sill in
	# front of the cushion, not over the driver's seat edge. The two
	# feet enter in sequence, then settle on the actual carpet.
	var a:=sill+Vector3(-.69,.13-sill.y,.67)
	var b:=sill+Vector3(-.64,.13-sill.y,.64)
	var front:=wheel.z-.075
	var over:=sill.y+h+.035
	var rows:Array
	if side==0:
		rows=[a,a,b,sill+Vector3(-.69,.13-sill.y,.35),sill+Vector3(-.64,.13-sill.y,.30),
			Vector3(sill.x-.34,over,sill.z+.13),Vector3(sill.x+.16,over,front-.025),
			target,target]
	else:
		rows=[a+Vector3(.05,0,.35),a+Vector3(.05,0,.35),b+Vector3(.09,0,.27),
			Vector3(sill.x-.32,over,front+.14),Vector3(sill.x-.055,over,front-.015),
			target,target,target,target]
	return d.key(t,rows)

func knee_pole(side:int,target:Vector3,phase:float)->Vector3:
	var name:="Left" if side==0 else "Right"
	var a:Vector3=d.world(name+"UpperLeg")
	var k:Vector3=d.world(name+"LowerLeg")
	var f:Vector3=d.world(name+"Foot")
	var l1:=a.distance_to(k);var l2:=k.distance_to(f)
	var delta:=target-a
	if delta.length_squared()<.00001:return d.car.global_basis.z
	var axis:=delta.normalized()
	var dist:=clampf(delta.length(),absf(l1-l2)+.002,l1+l2-.002)
	var u:=(l1*l1-l2*l2+dist*dist)/(2.*dist)
	var radius:=sqrt(maxf(.000001,l1*l1-u*u))
	var middle:=a+axis*u
	var up:Vector3=d.car.global_basis.y.normalized().slide(axis).normalized()
	var out:Vector3=d.car.global_basis.x.normalized()*(-1. if side==0 else 1.)
	var lateral:=out.slide(axis).slide(up).normalized()
	if lateral.length_squared()<.001:lateral=axis.cross(up).normalized()
	if lateral.dot(out)<0.:lateral=-lateral
	# A sitting knee can rise slightly above the hip joint, but not into
	# the chest. Limit the arc from the actual two segment lengths, then
	# let the knee bend toward its own side instead of crossing the torso.
	# Constrain the knee within the real driver-side lateral corridor.
	# In a low sports coupe a modest raised knee is natural; forcing both
	# knees below pelvis was what swung them into door and center console.
	var allowed_local_x:=seat.x+(-.205 if side==0 else .185)
	var desired_x:float=d.car.to_global(Vector3(allowed_local_x,0,0)).dot(d.car.global_basis.x.normalized())
	var middle_x:=middle.dot(d.car.global_basis.x.normalized())
	var lx:=lateral.dot(d.car.global_basis.x.normalized())
	var side_mix:=clampf((desired_x-middle_x)/maxf(.001,radius*absf(lx)),0.0,.62)
	if lx<0.:side_mix=clampf((middle_x-desired_x)/maxf(.001,radius*absf(lx)),0.,.62)
	var lift:=sqrt(1.-side_mix*side_mix)
	return (up*lift+lateral*side_mix).normalized()
