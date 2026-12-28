extends SceneTree
## R3: test the actual skinned seam in four gameplay families. Original jeans
## positions/weights are byte-identical between the source and frozen R2.
const RIG := preload("res://game/player/native_humanoid.gd")
const BODY := preload("res://native_assets/native_body.scn")
const SEAT := preload("res://game/interaction/vehicle_seat_pose.gd")
const PROFILE := preload("res://game/interaction/SportSeatProfile.gd")
const TIPS := [3508,3382]
const TWINS := [3510,3383]
const RINGS := [[3503,3502,3511,3507,3498,3495,3494],[3248,3384,3247,3507,3381,3495,3319]]
class Actor extends CharacterBody3D:
	var rig: Node3D
class Car extends Node3D:
	var profile = PROFILE.new()
	func get_anchor(key: StringName) -> Transform3D:
		return global_transform * profile.get_anchor(key)

var player: Actor
var sk: Skeleton3D
var node: MeshInstance3D
var original: PackedVector3Array
var fitted: PackedVector3Array
var baseline_normals: PackedVector3Array
var bones: PackedInt32Array
var weights: PackedFloat32Array
var binds: Array[int] = []
var failures := PackedStringArray()
var frames := 0
var worst := {}
var best_gain := 1.0
var max_seam_gap := 0.0
var max_rest_depth := 0.0

func _initialize() -> void: call_deferred("_test")
func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		if failures.size()<12: printerr("FAIL ",label)
func matrices() -> Array[Transform3D]:
	sk.force_update_all_bone_transforms()
	var m: Array[Transform3D] = []
	for b in binds.size():
		m.append(sk.get_bone_global_pose(binds[b]) * node.skin.get_bind_pose(b))
	return m
func point(v:Vector3, idx:int, m:Array[Transform3D])->Vector3:
	var x := Vector3.ZERO
	for b in 4:
		var j:=4*idx+b
		x+=(m[bones[j]]*v)*weights[j]
	return x

func audit(name:String, capture:bool=false)->void:
	var m := matrices()
	var rec: Array = worst.get(name, [0.0,0.0,1.0])
	for k in 2:
		var a:=point(original[TIPS[k]],TIPS[k],m)
		var b:=point(fitted[TIPS[k]],TIPS[k],m)
		var old_ring:=Vector3.ZERO
		var new_ring:=Vector3.ZERO
		for i in RINGS[k]:
			old_ring+=point(original[i],i,m)
			new_ring+=point(fitted[i],i,m)
		old_ring/=RINGS[k].size()
		new_ring/=RINGS[k].size()
		var old_gap:=a.distance_to(old_ring)
		var new_gap:=b.distance_to(new_ring)
		var improvement:=1.0-new_gap/maxf(.0001,old_gap)
		rec[0]=maxf(rec[0],old_gap);rec[1]=maxf(rec[1],new_gap);rec[2]=minf(rec[2],improvement)
		best_gain=minf(best_gain,improvement)
		var seam:=b.distance_to(point(fitted[TWINS[k]],TWINS[k],m))
		max_seam_gap=maxf(max_seam_gap,seam)
		check(new_gap < .056 and improvement>.40, name+" retains a denim spike")
		check(seam<.00015,name+" UV twins separate")
		if name=="rest":max_rest_depth=maxf(max_rest_depth,absf(new_ring.y-b.y))
	worst[name]=rec;frames+=1
	if capture:
		dump_pose(name,m)

func dump_pose(name:String,m:Array[Transform3D])->void:
	var dir:=OS.get_environment("UNBOUND_DENIM_OUT")
	if dir.is_empty():return
	for before in [false,true]:
		var f:=FileAccess.open(dir.path_join("denim_"+name+("_before.bin" if before else "_after.bin")),FileAccess.WRITE)
		if not f:return
		f.store_32(node.mesh.get_surface_count())
		for s in node.mesh.get_surface_count():
			var a:=node.mesh.surface_get_arrays(s)
			var mat:=node.mesh.surface_get_material(s) as BaseMaterial3D
			f.store_pascal_string(mat.albedo_texture.resource_path)
			var v:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var n:PackedVector3Array=a[Mesh.ARRAY_NORMAL]
			var bi:PackedInt32Array=a[Mesh.ARRAY_BONES];var bw:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
			if before and s==1:
				# This contiguous CC0 UV component is JUST the trousers. The
				# R2 jacket, materials, playing clip and camera remain identical.
				for i in range(2823,3794):
					v[i]=original[i];n[i]=baseline_normals[i]
			for i in v.size():
				var p:=Vector3.ZERO;var nn:=Vector3.ZERO
				for j in 4:
					var wi:=i*4+j;var w:=bw[wi]
					if w>0.00001:
						p+=(m[bi[wi]]*v[i])*w; nn+=(m[bi[wi]].basis*n[i])*w
				v[i]=p;n[i]=nn.normalized()
			for bytes in [v.to_byte_array(),n.to_byte_array(),a[Mesh.ARRAY_TEX_UV].to_byte_array(),a[Mesh.ARRAY_INDEX].to_byte_array()]:
				f.store_32(bytes.size());f.store_buffer(bytes)
		f.close()

func _test()->void:
	player=Actor.new();player.rig=RIG.new();player.add_child(player.rig);root.add_child(player)
	sk=player.rig.skeleton;node=player.rig.character_mesh
	var pristine:=BODY.instantiate();var base_node:MeshInstance3D=pristine.get_node("GeneralSkeleton/HumanM_BodyMesh")
	var a0:=base_node.mesh.surface_get_arrays(1);var a1:=node.mesh.surface_get_arrays(1)
	original=a0[Mesh.ARRAY_VERTEX];baseline_normals=a0[Mesh.ARRAY_NORMAL]
	fitted=a1[Mesh.ARRAY_VERTEX];bones=a1[Mesh.ARRAY_BONES];weights=a1[Mesh.ARRAY_WEIGHTS]
	for b in node.skin.get_bind_count():
		var idx:=sk.find_bone(node.skin.get_bind_name(b))
		if idx<0:idx=node.skin.get_bind_bone(b)
		binds.append(idx)
	sk.reset_bone_poses();audit("rest")
	check(max_rest_depth<.021,"rest seam >21mm from ring")
	for i in 12:
		player.rig.gait_apply(player.rig._gait.sample(1.0/30,Vector3.ZERO))
		audit("idle",i==7)
	for i in 36:
		player.rig.gait_apply(player.rig._gait.sample(1.0/30,Vector3(0,0,-4.8)))
		audit("stride",i==11)
	check(player.rig.has_native_clip("land_brace"),"actual crouched landing clip exists")
	if player.rig.has_native_clip("land_brace"):
		var duration:float=player.rig.native_clip_length("land_brace")
		for i in 25:
			player.rig.gait_apply(player.rig._sample_clip("land_brace",duration*i/24.0))
			audit("crouch",i==8)
	var car:=Car.new();root.add_child(car)
	player.global_position=car.to_global(Vector3(-1.5,0,.7))
	var driver=SEAT.new();driver.setup(player,car);driver.begin()
	for i in 22:
		driver.apply(i/21.0,false);audit("seat",i==21)
	for name in worst:
		var a:Array=worst[name]
		print("DENIM ",name," peak old/new radial mm=",1000*a[0],"/",1000*a[1]," min improvement=",100*a[2],"%")
	print("DENIM actual_pose_frames=",frames," max UV seam separation mm=",1000*max_seam_gap," rest vertical gap mm=",1000*max_rest_depth," failures=",failures.size())
	pristine.free();player.free();car.free()
	quit(0 if failures.is_empty() else 1)

