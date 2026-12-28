extends RefCounted
## R4 candidate, isolated from game scripts. Correct only the externally
## planted shoe, never the character root/capsule. Local skin support
## candidates are selected once across the original boot/foot geometry.
const DIRECTIONS=[Vector3(-1,-1,-1),Vector3(-1,-1,0),Vector3(-1,-1,1),Vector3(-1,0,-1),Vector3(-1,0,0),Vector3(-1,0,1),Vector3(-1,1,-1),Vector3(-1,1,0),Vector3(-1,1,1),Vector3(0,-1,-1),Vector3(0,-1,0),Vector3(0,-1,1),Vector3(0,0,-1),Vector3(0,0,1),Vector3(0,1,-1),Vector3(0,1,0),Vector3(0,1,1),Vector3(1,-1,-1),Vector3(1,-1,0),Vector3(1,-1,1),Vector3(1,0,-1),Vector3(1,0,0),Vector3(1,0,1),Vector3(1,1,-1),Vector3(1,1,0),Vector3(1,1,1)]
var points:Array=[[],[]]
var sk:Skeleton3D
var floor_y:=INF

func setup(rig:Node3D)->void:
	sk=rig.skeleton
	var mesh:MeshInstance3D=rig.character_mesh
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
			var bucket:=clampi(int(max_w*10.),0,10)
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
	print("R4 seat support candidates ",points[0].size(),"/",points[1].size())

func begin(actor:CharacterBody3D)->void:
	# Character enters from the session-validated, already standing capsule.
	floor_y=actor.global_position.y

func correct(driver:RefCounted,t:float,exiting:bool)->void:
	if t>=.34 or not is_instance_valid(sk) or not is_finite(floor_y):return
	var surface_y:float=driver.exit_floor_world.y-.018 if exiting and driver.exit_floor_world.is_finite() else floor_y
	# All extra clearance is smoothly removed before either shoe enters the
	# actual aperture. No internal seat/floor height correction.
	var weight:=smoothstep(0.,.023,t)*(1.-smoothstep(.275,.34,t))
	if weight<.00001:return
	var xforms:Dictionary={}
	for side in 2:
		var low:=INF
		for row in points[side]:
			var p:=Vector3.ZERO
			for inf in row:
				var id:int=inf[0]
				if not xforms.has(id):xforms[id]=sk.global_transform*sk.get_bone_global_pose(id)
				p+=(xforms[id]*Vector3(inf[1]))*float(inf[2])
			low=minf(low,p.y)
		var lift:=clampf(surface_y+.004-low,0.,.065)*weight
		if lift<.00003:continue
		var name:="Left" if side==0 else "Right"
		var target:Vector3=driver.world(name+"Foot")+Vector3.UP*lift
		var bend:Vector3=driver.world(name+"LowerLeg")-driver.world(name+"UpperLeg")
		driver.chain(name,true,target,bend,1.)
		xforms.clear()
