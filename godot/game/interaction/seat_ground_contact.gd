extends RefCounted
## R4 candidate, isolated from game scripts. Correct only the externally
## planted shoe, never the character root/capsule. Local skin support
## candidates are selected once across the original boot/foot geometry.
const DIRECTIONS=[Vector3.RIGHT,Vector3.LEFT,Vector3.UP,Vector3.DOWN,Vector3.BACK,Vector3.FORWARD,Vector3(-1,-1,-1),Vector3(-1,-1,1),Vector3(-1,1,-1),Vector3(-1,1,1),Vector3(1,-1,-1),Vector3(1,-1,1),Vector3(1,1,-1),Vector3(1,1,1)]
var points:Array=[[],[]]
var sk:Skeleton3D
var floor_y:=INF
var flat_fixture:=false # explicit isolated QA only; production requires real support
var setup_usec:=0
var correction_usec:=0
var max_usec:=0
var calls:=0
var contacts:=0

func setup(rig:Node3D)->void:
	setup_mesh(rig.skeleton,rig.character_mesh)

func setup_mesh(skeleton:Skeleton3D,mesh:MeshInstance3D)->void:
	var started:=Time.get_ticks_usec()
	points=[[],[]]
	sk=skeleton
	var skin:Skin=mesh.skin
	var bones:=PackedInt32Array()
	for i in skin.get_bind_count():
		var id:=sk.find_bone(skin.get_bind_name(i))
		bones.append(skin.get_bind_bone(i) if id<0 else id)
	var chosen:Dictionary={}
	for surf in mesh.mesh.get_surface_count():
		var arr:Array=mesh.mesh.surface_get_arrays(surf)
		if arr[Mesh.ARRAY_VERTEX]==null:continue
		var vs:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
		var bs:PackedInt32Array=arr[Mesh.ARRAY_BONES];var ws:PackedFloat32Array=arr[Mesh.ARRAY_WEIGHTS]
		var n:int=int(float(bs.size())/maxi(vs.size(),1))
		for i in vs.size():
			var rows:Array=[]
			var major:=-1
			var max_w:=0.
			var foot_weights:=Vector2.ZERO
			for k in n:
				var bind:=bs[i*n+k];var weight:=ws[i*n+k]
				if weight<=0.000001 or bind<0 or bind>=bones.size() or bones[bind]<0:continue
				var bone:=bones[bind];var name:=String(sk.get_bone_name(bone))
				if name.contains("Foot") or name.contains("Toes"):
					if name.begins_with("Left"):foot_weights.x+=weight
					else:foot_weights.y+=weight
				if weight>max_w:major=bone;max_w=weight
				rows.append([bone,skin.get_bind_pose(bind)*vs[i],weight])
			if major<0 or foot_weights.length_squared()<.000001:continue
			var side:=0 if foot_weights.x>foot_weights.y else 1
			var rest:Transform3D=sk.get_bone_global_rest(major)
			var pos:=rest.affine_inverse()*vs[i]
			# Separate blended toe/ankle edge strips from solidly attached
			# vertices; their extremal points change with toe articulation.
			var bucket:=clampi(int(max_w*4.),0,4)
			for axis in DIRECTIONS.size():
				var key:=Vector3i(major,bucket,axis)
				var projection:float=pos.dot(DIRECTIONS[axis])
				if not chosen.has(key) or projection<chosen[key][0]:
					chosen[key]=[projection,surf,i,side,rows]
	var unique:Dictionary={}
	for v in chosen.values():
		var key:=Vector2i(v[1],v[2])
		if not unique.has(key):
			unique[key]=true;points[v[3]].append(v[4])
	setup_usec=Time.get_ticks_usec()-started
	print("R4 seat support candidates ",points[0].size(),"/",points[1].size(),"; setup ",setup_usec,"us")

func begin(actor:CharacterBody3D)->void:
	# Character enters from the session-validated, already standing capsule.
	floor_y=actor.global_position.y

## Sample the actual support layer (road + curb/tread); never query a
## vehicle, movable prop or character as a foot support.
func support(driver:RefCounted,point:Vector3)->Dictionary:
	var skip:Array[RID]=[driver.p.get_rid()]
	if driver.car.has_method("get_rid"):skip.append(driver.car.get_rid())
	var q:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.18,point+Vector3.DOWN*.28,32,skip)
	var hit:Dictionary=driver.p.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or Vector3(hit.normal).y<.78:return {}
	return hit

func correct(driver:RefCounted,t:float,exiting:bool)->void:
	if t>=.74 or not is_instance_valid(sk) or not is_finite(floor_y):return
	var surface_y:float=driver.exit_floor_world.y-.018 if exiting and driver.exit_floor_world.is_finite() else floor_y
	# All extra clearance is smoothly removed before either shoe enters the
	# actual aperture. No internal seat/floor height correction.
	var weight:=smoothstep(0.,.023,t)
	if weight<.00001:return
	var started:=Time.get_ticks_usec()
	var xforms:Dictionary={}
	var sill:Vector3=driver.car.to_local(driver.car.get_anchor("sill_left").origin)
	for side in 2:
		var name:="Left" if side==0 else "Right"
		var shoe_world:Vector3=driver.world(name+"Foot")
		var shoe:Vector3=driver.car.to_local(shoe_world)
		var external:=smoothstep(.05,.20,sill.x-shoe.x)
		if external<.00001:continue
		var toe:Vector3=driver.world(name+"Toes")
		var supports:Array[Dictionary]=[]
		if not flat_fixture:
			for anchor in [shoe_world,toe]:
				var hit:=support(driver,anchor)
				if not hit.is_empty():supports.append(hit)
			# Geometric clearance bound: a foot with both anchor rays
			# missing and more than a complete boot-span off the known
			# external floor cannot be in contact.
			if supports.is_empty() and minf(shoe_world.y,toe.y)>surface_y+.38:continue
		var low_point:=Vector3.INF
		var presented:=PackedVector3Array()
		for row in points[side]:
			var p:=Vector3.ZERO
			for inf in row:
				var id:int=inf[0]
				if not xforms.has(id):xforms[id]=sk.global_transform*sk.get_bone_global_pose(id)
				p+=(xforms[id]*Vector3(inf[1]))*float(inf[2])
			if p.y<low_point.y:low_point=p
			presented.append(p)
		if presented.is_empty():continue
		var depth:=0.
		if flat_fixture:
			depth=surface_y+.004-low_point.y
		else:
			var foot_hit:=support(driver,low_point)
			if not foot_hit.is_empty():supports.append(foot_hit)
			if supports.is_empty():continue
			contacts+=1
			var same_plane:=true
			var h0:Vector3=supports[0].position
			var n0:Vector3=supports[0].normal
			for hit in supports:
				var dv:=Vector3(hit.position)-h0
				if absf(dv.dot(n0))>.003 or n0.dot(Vector3(hit.normal))<.998:same_plane=false;break
			if same_plane:
				for p in presented:depth=maxf(depth,.002-(p-h0).dot(n0)/n0.y)
			else:
				for p in presented:
					var nearest:Dictionary={}
					var best:=INF
					for hit in supports:
						var v:Vector3=p-Vector3(hit.position)
						var d2:=v.x*v.x+v.z*v.z
						if d2<best:nearest=hit;best=d2
					if nearest.is_empty() or best>.09:continue
					var n:Vector3=nearest.normal
					var d:Vector3=p-Vector3(nearest.position)
					# Correct only actual penetration, not a harmless sole gap.
					depth=maxf(depth,.002-d.dot(n)/n.y)
		var lift:=clampf(depth,0.,.14)*weight*external
		if lift<.00003:continue
		var target:Vector3=driver.world(name+"Foot")+Vector3.UP*lift
		var bend:Vector3=driver.world(name+"LowerLeg")-driver.world(name+"UpperLeg")
		driver.chain(name,true,target,bend,1.)
		xforms.clear()
	var used:=Time.get_ticks_usec()-started
	correction_usec+=used
	max_usec=maxi(max_usec,used)
	calls+=1
