extends RefCounted
## Broad queries only find candidate geometry. A higher future jump position or
## the floor under a wall is never an input to grip permission.
const SKIN_EPS:=.026
const CONTACT_EPS:=.015
const ARM_PREVIEW:=.43
const SCAN_RADIUS:=1.00
var _broad_query:PhysicsShapeQueryParameters3D
var meter:=false # optional QA instrumentation; no timing calls in shipping
var broad_rays:=0
var narrow_rays:=0
var overlap_queries:=0
var scans:=0
var sample_us:Array[int]=[]
var sample_q:Array[int]=[]
# Sensor clients can be any physical actor implementing its original probe
# contract, not just PlayerController. Door semantics belong to the hit node.
static func _is_door_parkour_surface(collider: Variant) -> bool:
	return collider is Node and is_instance_valid(collider) and (collider.is_in_group("push_door_leaf") or collider.is_in_group("door_parkour_excluded"))

func _probe(p,a:Vector3,b:Vector3,broad:bool=false)->Dictionary:
	if meter:
		if broad:broad_rays+=1
		else:narrow_rays+=1
	return p._ray(a,b)
func scan(p,dir:Vector3)->Dictionary:
	if not meter:return _scan(p,dir)
	var ts:=Time.get_ticks_usec()
	var before:=broad_rays+narrow_rays+overlap_queries
	var result:=_scan(p,dir)
	scans+=1
	sample_us.append(Time.get_ticks_usec()-ts)
	sample_q.append(broad_rays+narrow_rays+overlap_queries-before)
	return result
# Cheap necessary condition before probing a second ledge on a corner.
# A weighted fingertip has to be within the same lateral/depth envelope
# as the physical strip used below. Height, obstacles and top still get
# checked by the full narrow phase. Never grants contact by itself.
func _pads_can_meet_pair(chains:Array,edge:Vector3,into:Vector3,lat:Vector3)->bool:
	for half in [.183,.12]:
		var both:=true
		for i in 2:
			var target:=edge+lat*float(half)*(-1. if i==0 else 1.)+into*.037
			var possible:=false
			var pads:PackedVector3Array=chains[i].get("pads",PackedVector3Array())
			for v:Vector3 in pads:
				if not v.is_finite():continue
				var offset:=v-target
				# Lip can shift by <=.08 m along into after the face test.
				var depth:=offset.dot(into)
				if absf(offset.dot(lat))<=.055+CONTACT_EPS+.001 and depth>=-.037-.08-CONTACT_EPS and depth<=.04+.08+CONTACT_EPS:
					possible=true;break
			if not possible:both=false;break
		if both:return true
	return false

func _scan(p,dir:Vector3)->Dictionary:
	dir.y=0.;dir=dir.normalized()
	if dir.length_squared()<.5:return {}
	var pos:Vector3=p.global_position
	# One pooled overlap, no skeletal reads or directional ray fan in
	# empty air. The ball contains all three directions in the actual
	# shoulder/ledge interaction envelope, not the entire city.
	if _broad_query==null:
		var s:=SphereShape3D.new();s.radius=1.02
		_broad_query=PhysicsShapeQueryParameters3D.new()
		_broad_query.shape=s;_broad_query.collision_mask=1;_broad_query.exclude=[p.get_rid()]
		_broad_query.collide_with_areas=false;_broad_query.margin=.025
	_broad_query.transform=Transform3D(Basis.IDENTITY,pos+Vector3.UP*1.52+dir*.39)
	if meter:overlap_queries+=1
	if p.get_world_3d().direct_space_state.intersect_shape(_broad_query,1).is_empty():return {}
	var planes:Array[Vector4]=[]
	var chains:Array=[]
	var scanned_chains:=false
	var best:Dictionary={}
	for angle in [0.,-.58,.58]:
		var aim:=dir.rotated(Vector3.UP,float(angle))
		var face:Dictionary={}
		for h in [1.32,.93,1.76]:
			var o:=pos+Vector3.UP*float(h)
			var r:Dictionary=_probe(p,o,o+aim*SCAN_RADIUS,true)
			if not r.is_empty() and not _is_door_parkour_surface(r.get("collider")) and absf(r.normal.y)<.43 and r.normal.dot(aim)<-.26:face=r;break
		if face.is_empty():
			# Thin shelves need not have an uninterrupted chest-height wall.
			for d in [.43,.70]:
				var s:=pos+aim*float(d)
				var lid:Dictionary=_probe(p,s+Vector3.UP*2.52,s+Vector3.UP*.80,true)
				if lid.is_empty() or _is_door_parkour_surface(lid.get("collider")) or lid.normal.y<.75:continue
				var o:=Vector3(pos.x,lid.position.y-.035,pos.z)
				var r:Dictionary=_probe(p,o,o+aim*(float(d)+.03),true)
				if not r.is_empty() and not _is_door_parkour_surface(r.get("collider")) and absf(r.normal.y)<.43 and r.normal.dot(aim)<-.26:face=r;break
		if face.is_empty():continue
		if not scanned_chains:
			if is_instance_valid(p.rig) and p.rig.has_method("get_air_grip_chains"):chains=p.rig.get_air_grip_chains()
			if chains.size()!=2:return {} # no real bilateral rig observations => no grip
			scanned_chains=true
		var into:=Vector3(-face.normal.x,0.,-face.normal.z).normalized()
		var lateral:=Vector3(-into.z,0,into.x)
		var dist:float=(face.position-pos).dot(into)
		if dist<.15 or dist>SCAN_RADIUS:continue
		var visited:=false
		for old:Vector4 in planes:
			if Vector3(old.x,old.y,old.z).dot(into)>.999 and absf(old.w-dist)<.018:visited=true;break
		if visited:continue
		planes.append(Vector4(into.x,into.y,into.z,dist))
		var surface:=pos+into*dist
		var highest:=minf(chains[0].shoulder.y+chains[0].length,chains[1].shoulder.y+chains[1].length)+ARM_PREVIEW
		for shift in [0.,.16,-.16]:
			var edge:=surface+lateral*float(shift)
			if not best.is_empty() and not _pads_can_meet_pair(chains,edge,into,lateral):continue
			var probe:=edge+into*.055
			var top:Dictionary=_probe(p,Vector3(probe.x,highest+.10,probe.z),Vector3(probe.x,pos.y+.72,probe.z))
			if top.is_empty() or _is_door_parkour_surface(top.get("collider")) or top.normal.y<.74 or top.position.y+.02<face.position.y:continue
			edge.y=top.position.y
			# Require a real front at the same lip. A chest-height face must
			# not authorize a roof/setback ledge that doesn't join that face.
			var lip:Dictionary=_probe(p,edge-into*.10-Vector3.UP*.04,edge+into*.11-Vector3.UP*.04)
			if lip.is_empty() or _is_door_parkour_surface(lip.get("collider")) or lip.normal.dot(into)>-.7:continue
			if absf((lip.position-edge).dot(into))>.08:continue
			edge+=into*(lip.position-edge).dot(into)
			if lip.rid!=top.rid:
				# Separate trim/cap colliders may form one actual lip. Verify
				# continuous front at the top, rather than accepting a gap.
				var seam:=_probe(p,edge-into*.075-Vector3.UP*.009,edge+into*.065-Vector3.UP*.009)
				if seam.is_empty() or _is_door_parkour_surface(seam.get("collider")) or seam.normal.dot(into)>-.55 or absf((seam.position-edge).dot(into))>.028:continue
			var anchors:Array[Vector3]=[]
			var anchor_owners:Array=[]
			var anchor_shapes:Array[int]=[]
			for half in [.183,.12]:
				anchors.clear();anchor_owners.clear();anchor_shapes.clear()
				for sign_x in [-1.,1.]:
					var a:=edge+lateral*(float(half)*float(sign_x))+into*.037
					var t:Dictionary=_probe(p,a+Vector3.UP*.125,a-Vector3.UP*.085)
					if t.is_empty() or _is_door_parkour_surface(t.get("collider")) or t.normal.y<.74 or absf(t.position.y-edge.y)>.055:break
					if t.rid!=top.rid:
						var at_lip:=a-into*.037
						var f:=_probe(p,at_lip-into*.075-Vector3.UP*.025,at_lip+into*.085-Vector3.UP*.025)
						if f.is_empty() or _is_door_parkour_surface(f.get("collider")) or f.normal.dot(into)>-.55 or absf((f.position-at_lip).dot(into))>.055:break
					a.y=t.position.y+.009
					# Reject a railing/overhang lying directly in the hand path.
					var sh:Vector3=chains[anchors.size()].shoulder
					var via:=a-into*.055+Vector3.UP*.035
					var block:Dictionary=_probe(p,sh,via)
					if not block.is_empty():break
					anchors.append(a);anchor_owners.append(t.collider);anchor_shapes.append(int(t.shape))
				if anchors.size()==2:break
			if anchors.size()!=2:continue
			var slack:=INF
			var tip_dist:=0.0
			var witness:Array[Vector3]=[]
			for i in 2:
				var s:Vector3=chains[i].shoulder
				slack=minf(slack,float(chains[i].length)-s.distance_to(anchors[i]))
				var samples:PackedVector3Array=chains[i].get("pads",PackedVector3Array())
				# No weighted skin samples means preview only, not a fictional contact at a joint.
				var closest:=INF;var mark:=anchors[i]
				# Grip surface != the single interior IK goal. Measure the
				# nearest skinned fingertip against a small physical top strip
				# at this hand's edge (NOT arbitrary air around the hand).
				for pad:Vector3 in samples:
					if not pad.is_finite():continue
					var rel:=pad-anchors[i]
					var q:=anchors[i]-Vector3.UP*.009+into*clampf(rel.dot(into),-.037,.04)+lateral*clampf(rel.dot(lateral),-.055,.055)
					var gap:=pad.distance_squared_to(q)
					if gap<closest:closest=gap;mark=q
				witness.append(mark);tip_dist=maxf(tip_dist,sqrt(closest))
			if slack < -ARM_PREVIEW:continue
			var contact:=slack>=-SKIN_EPS and tip_dist<=CONTACT_EPS
			if contact:
				for i in 2:
					# At the frontmost boundary, offset the ray by only 5mm
					# onto the top so a grazing normal can't miss a real rim.
					var m:=witness[i]+into*.005
					var actual:=_probe(p,m+Vector3.UP*.045,m-Vector3.UP*.045)
					if actual.is_empty() or _is_door_parkour_surface(actual.get("collider")) or actual.normal.y<.74 or absf(actual.position.y-m.y)>.020:
						contact=false;break
			var weight:=smoothstep(-ARM_PREVIEW,-.045,slack)
			# Central preview remains the stable target on a straight wall. A
			# real catch on an adjacent offset/face ALWAYS beats that preview.
			# Do not reserve an option for a future frame or raise the arms' reach.
			if best.is_empty() or contact:
				best={"point":edge,"into":into,"left":anchors[0],"right":anchors[1],"margin":slack,"tip_error":tip_dist,"weight":weight,"caught":false,"distance":dist,"height":edge.y-pos.y,"owner":top.collider,"owner_shape":int(top.shape),"anchor_owners":anchor_owners.duplicate(),"anchor_shapes":anchor_shapes.duplicate(),"face_owner":lip.collider,"face_shape":int(lip.shape),"can_grip":contact}
				if contact:return best
	return best
