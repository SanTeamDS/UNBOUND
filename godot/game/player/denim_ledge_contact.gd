extends RefCounted
## Display only: never drives sensors, character movement or reach.
const GRIP = preload("res://game/player/native_ledge_grip.gd")
const LOW_PROBES=preload("res://game/player/denim_low_wall_probes.gd")
var driver
var player
var session
var dst = GRIP.new()
var ready := false
var palm:Array=[[],[]]
var leg_slots:=PackedInt32Array()
var leg_joints:=PackedInt32Array()
var leg_local:=PackedVector3Array()
var leg_weights:=PackedFloat32Array()
var leg_starts:=PackedInt32Array()
var leg_transforms:Array[Transform3D]=[]
var low_leg_retreat:=0.
var hip_id:=-1
func configure(display, rig, p, vehicle_session)->void:
	driver = rig
	player = p
	session = vehicle_session
	var body:=display.find_child("Body",true,false) as MeshInstance3D
	if not is_instance_valid(body):return
	dst.configure(display.skeleton,body)
	ready = dst.chains.size()==2
	if ready:
		_bind_palms(body)
		hip_id=dst.sk.find_bone("Hips")
		for row in LOW_PROBES.DATA:
			leg_starts.append(leg_slots.size())
			for k in range(0,row.size(),5):
				var joint:int=dst.sk.find_bone(LOW_PROBES.NAMES[int(row[k])])
				if joint<0:leg_starts.clear();return
				if not leg_joints.has(joint):leg_joints.append(joint)
				leg_slots.append(leg_joints.find(joint))
				leg_local.append(Vector3(float(row[k+1]),float(row[k+2]),float(row[k+3])))
				leg_weights.append(float(row[k+4]))
		leg_starts.append(leg_slots.size());leg_transforms.resize(leg_joints.size())
func reset()->void:low_leg_retreat=0. # Never retain a rejected-lip retreat across ownership.
func active()->bool:
	return ready and (driver._park_active or player._air_hanging or (driver._leaving_parkour and driver._blend_elapsed<driver._blend_duration))
func apply_wall_guard(dt:float)->void:
	# Call after ground/jump presentation, never after active parkour or boarding.
	if not ready or active():low_leg_retreat=0.;return
	if is_instance_valid(session) and session.state!="foot":low_leg_retreat=0.;return
	if player._landing_variant=="brace" and (player._land_remaining>0. or driver._landing_visual):return
	if "_near_floor_release" in driver and driver._near_floor_release and not player._air_hanging:
		if _low_release_clear():return
	var face:Dictionary=player.get_native_wall_contact()
	if face.is_empty():
		var fresh:=_fresh_low_face()
		if fresh.is_empty():low_leg_retreat=0.
		else:_low_leg_clearance(dt,fresh)
		return
	_low_leg_clearance(dt,face)
	for i in 2:
		var n:Vector3=-face.into
		var point:Vector3=face.point
		var wrist:Vector3=dst._bone(dst.chains[i].Hand).origin
		# Maximum distance of a visible hand vertex from its wrist is < 0.26 m.
		if wrist.y>point.y+.27 or (wrist-point).dot(n)>.27:continue
		var pts:=_palm_points(i) if absf(wrist.y-point.y)<.22 else PackedVector3Array()
		var witness:=_witness(i,point,n,pts)
		if not witness.is_finite():continue
		var centre:=witness-n*(witness-point).dot(n)
		centre.y=minf(centre.y,point.y-.008)
		if not _current_face(centre,n,point):continue
		dst._clear_hand(i,point,n)
		if not pts.is_empty():_clear_palm(i,point,n)

# The old wall hint expires before a descending jump reaches the same
# low obstacle. Only for a rejected low approach, re-query the real face and
# its actual top; never manufacture a plane from history.
func _fresh_low_face()->Dictionary:
	if not player._jump_active or player.last_parkour_reason!="no supported, clear top-out":return {}
	var root:Vector3=player.global_position
	var f:Vector3=(-player.global_basis.z).slide(Vector3.UP).normalized()
	if f.length_squared()<.9:return {}
	for height:float in [.08,-.24]:
		var origin:=root+Vector3.UP*height
		var wall:Dictionary=player._ray(origin,origin+f*.67)
		if wall.is_empty() or absf(Vector3(wall.normal).y)>.30 or Vector3(wall.normal).dot(f)>-.70:continue
		var into:Vector3=-Vector3(wall.normal)
		var probe:=Vector3(wall.position)+into*.025
		var top:Dictionary=player._ray(probe+Vector3.UP*1.55,probe-Vector3.UP*.15)
		if top.is_empty() or top.collider!=wall.collider or Vector3(top.normal).y<.85:continue
		return {"point":Vector3(wall.position.x,top.position.y,wall.position.z),"into":into}
	return {}

# The native capsule is authoritative; protect the thicker visible Denim
# knee/jeans only on a real, rejected low lip while airborne. Never affect
# ordinary jumps, taller holds, active top-outs or already planted hands.
func _low_leg_clearance(dt:float,face:Dictionary)->void:
	if hip_id<0 or leg_starts.size()<2 or not player._jump_active or player.last_parkour_reason!="no supported, clear top-out":
		low_leg_retreat=0.;return
	var n:Vector3=-Vector3(face.into);var front:Vector3=face.point
	var root:Vector3=player.global_position
	if n.length_squared()<.9 or (root-front).dot(n)>.62:
		low_leg_retreat=0.;return
	var floor_hit:Dictionary=player._ray(root+Vector3.UP*.13,root-Vector3.UP*1.35)
	if floor_hit.is_empty() or Vector3(floor_hit.normal).y<.85 or front.y-float(floor_hit.position.y)>1.91:
		low_leg_retreat=0.;return
	# Confirm a real face at its lip; a stale sightline or empty side is
	# never a contact plane. Only the sampled weighted leg skin can trigger.
	if not _current_face(front-Vector3.UP*.045,n,front):
		low_leg_retreat=0.;return
	for j in leg_joints.size():leg_transforms[j]=dst._bone(leg_joints[j])
	var need:=0.;var deepest:=Vector3.ZERO
	for i in leg_starts.size()-1:
		var point:=Vector3.ZERO
		for k in range(leg_starts[i],leg_starts[i+1]):
			var t:=leg_transforms[leg_slots[k]]
			point+=t.basis*leg_local[k]+t.origin*leg_weights[k]
		if point.y>front.y+.002 or point.y<float(floor_hit.position.y):continue
		var d:=-(point-front).dot(n)+.003
		if d>need:need=d;deepest=point
	if need>.001:
		var centre:=deepest-n*(deepest-front).dot(n);centre.y=minf(centre.y,front.y-.008)
		if not _current_face(centre,n,front):need=0.
	low_leg_retreat=minf(.080,maxf(need,move_toward(low_leg_retreat,0.,maxf(dt,0.)*1.8)))
	if low_leg_retreat<=.0001:return
	var sk:Skeleton3D=dst.sk;var parent_id:=sk.get_bone_parent(hip_id)
	var basis:=sk.global_basis*sk.get_bone_global_pose(parent_id).basis
	var shift:=n*low_leg_retreat
	sk.set_bone_pose_position(hip_id,sk.get_bone_pose_position(hip_id)+basis.inverse()*shift)
	# If actual reach is already requested, restore the original wrist
	# targets with genuine two-bone IK (no stretching, no fake new contact).
	if driver._ledge_grip.requested>.001:
		for i in 2:dst._nudge(i,-shift)

func apply(_dt:float)->void:
	if not active():return
	if "_near_floor_hang" in driver and driver._near_floor_hang and not player._air_hanging:
		if _low_release_clear():return
	var src=driver._ledge_grip
	var front:Vector3=src.ledge_front
	var n:Vector3=src.outward
	if src.requested < .0001:
		if driver._park_active and not player._native_anchor_kind.is_empty() and not player._parkour_points.is_empty():
			# Only on existing planner-authorized paths. Ignore a departing hand
			# beyond the middle of the measured slab; its near face no longer applies.
			front=player._parkour_contact_world
			n=-Vector3(player._parkour_facing)
			if not front.is_finite() or n.length_squared()<.8:return
			for i in 2:
				var pos:Vector3=dst._bone(dst.chains[i].Hand).origin
				if (pos-front).dot(-n)<=player._parkour_depth*.5:dst._clear_hand(i,front,n)
			return
		var face:Dictionary=player.get_native_wall_contact()
		if face.is_empty():return
		front=face.point;n=-Vector3(face.into)
	if not front.is_finite() or n.length_squared()<.8:return
	for i in 2:
		var w:=smoothstep(0.,.65,src.weight)
		if w>.001:
			var oldtip:Vector3=src._tip(i,src.chains[i])
			var newtip:Vector3=dst._tip(i,dst.chains[i])
			dst._nudge(i,(oldtip-newtip)*w)
			if src.caught:
				# Do not lock the first hand once the native motion unloads it.
				var shelf:=1.-smoothstep(.525 if i==1 else .59,.58 if i==1 else .66,driver._park_progress)
				if shelf>.001:
					var v:=_seat_delta(i,front,n)
					dst._nudge(i,v.limit_length(.048)*shelf*w)
		dst._clear_hand(i,front,n)
# On release from the near-floor hang, both palms must retract OUT of
# the actual former lip. The rising full-height source arm can otherwise
# rotate fingertips through the ledge during the first release frame.
func _low_release_clear()->bool:
	var face:Dictionary=player._release_face
	if face.is_empty() or not is_instance_valid(face.get("owner")):return false
	var front:Vector3=face.point;var n:Vector3=-Vector3(face.into)
	if n.length_squared()<.9:return false
	var hit:Dictionary=player._ray(front-Vector3.UP*.045+n*.065,front-Vector3.UP*.045-n*.07)
	if hit.is_empty() or hit.collider!=face.owner or Vector3(hit.normal).dot(n)<.97:return false
	for i in 2:
		for pass_id in 2:
			var need:=0.
			for group in dst.probes[i]:
				var t:Transform3D=dst._bone(group[0])
				for v:Vector3 in group[1]:
					var point:=t*v
					if point.y>=front.y+.002:continue
					var d:=-(point-front).dot(n)+.003
					if d>0.:need=maxf(need,d)
			for point in _palm_points(i):
				if point.y<front.y+.002:need=maxf(need,-(point-front).dot(n)+.003)
			if need<=.001:break
			dst._nudge(i,n*minf(need,.18))
	return true

func _seat_delta(side:int,front:Vector3,n:Vector3)->Vector3:
	var shortest:=.05*.05
	var move:=Vector3.ZERO
	for group in dst.probes[side]:
		var t:Transform3D=dst._bone(group[0])
		for local:Vector3 in group[1]:
			var p:=t*local
			var dx:=maxf(0.,(p-front).dot(n)-.001)
			var dy:=maxf(0.,p.y-front.y-.001)
			var d:=dx*dx+dy*dy
			if d<shortest:
				shortest=d;move=-(n*dx+Vector3.UP*dy)
	return move

# Diagonal crossings at the wrist can pass between six rigid cardinal extrema.
# Include actual blended wrist/forearm vertices, coarsened once in bind space.
func _bind_palms(body:MeshInstance3D)->void:
	var sk:Skeleton3D=dst.sk
	var bid:=PackedInt32Array()
	for b in body.skin.get_bind_count():
		var id:=sk.find_bone(body.skin.get_bind_name(b))
		bid.append(id if id>=0 else body.skin.get_bind_bone(b))
	var selected:Array=[{},{}]
	for s in body.mesh.get_surface_count():
		var a:=body.mesh.surface_get_arrays(s)
		var v:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		var ids:PackedInt32Array=a[Mesh.ARRAY_BONES];var w:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
		if v.is_empty() or ids.size()!=w.size():continue
		@warning_ignore("integer_division")
		var k:int=ids.size()/v.size()
		for j in v.size():
			var first:=j*k;var best:=first
			for i in range(1,k):
				if w[first+i]>w[best]:best=first+i
			var id:=bid[ids[best]]
			var side:=0 if id==dst.chains[0].Hand else 1
			if id!=dst.chains[side].Hand:continue
			var cell:=Vector3i((v[j]/.022).floor())
			var error:=v[j].distance_squared_to((Vector3(cell)+Vector3.ONE*.5)*.022)
			if selected[side].has(cell) and selected[side][cell][0]<=error:continue
			var bone:=PackedInt32Array();var weights:=PackedFloat32Array();var local:=PackedVector3Array()
			for i in k:
				if w[first+i]<=.0001:continue
				var bind:=ids[first+i]
				bone.append(bid[bind]);weights.append(w[first+i])
				local.append(body.skin.get_bind_pose(bind)*v[j])
			selected[side][cell]=[error,bone,weights,local]
	for i in 2:palm[i]=selected[i].values()

func _palm_points(i:int)->PackedVector3Array:
	var pts:=PackedVector3Array();var bones:Dictionary={}
	for p in palm[i]:
		var v:=Vector3.ZERO
		for j in p[1].size():
			var id:int=p[1][j]
			if not bones.has(id):bones[id]=dst._bone(id)
			v+=(bones[id]*p[3][j])*p[2][j]
		pts.append(v)
	return pts

func _witness(side:int,front:Vector3,n:Vector3,pts:PackedVector3Array)->Vector3:
	for p in pts:
		if p.y<front.y+.002 and (p-front).dot(n)<.002:return p
	for group in dst.probes[side]:
		var t:Transform3D=dst._bone(group[0])
		for q:Vector3 in group[1]:
			var p:=t*q
			if p.y<front.y+.002 and (p-front).dot(n)<.002:return p
	return Vector3.INF

func _clear_palm(i:int,front:Vector3,n:Vector3)->void:
	var dx:=0.;var dy:=0.;var dd:=0.
	for p in _palm_points(i):
		var x:=-(p-front).dot(n)+.003;var y:=front.y-p.y+.003
		if x<=0. or y<=0.:continue
		dx=maxf(dx,x);dy=maxf(dy,y);dd=maxf(dd,minf(x,y))
	if dx<=.001:return
	var move:=n*dx if dx<dy else Vector3.UP*dy
	if dd*1.414214<move.length():move=(n+Vector3.UP)*dd
	dst._nudge(i,move)

func _current_face(centre:Vector3,n:Vector3,point:Vector3)->bool:
	var hit:Dictionary=player._ray(centre+n*.06,centre-n*.06)
	return not hit.is_empty() and Vector3(hit.normal).dot(n)>=.97 and absf((Vector3(hit.position)-point).dot(n))<=.008
