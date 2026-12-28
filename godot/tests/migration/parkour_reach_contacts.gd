extends SceneTree
## Actual physics queries on generated boxes. Hand positions are controlled test
## observations, not the result of a running player's jump. Second half checks
## the production skin and a deliberately re-surfaced test skin independently.
const SENSOR=preload("res://game/player/air_grip_sensor.gd")
const HANDS=preload("res://game/player/native_ledge_grip.gd")
const CONTACT=preload("res://game/player/native_air_contact.gd")
class HandsFixture extends Node3D:
	var data:Array=[]
	func get_air_grip_chains()->Array:return data
class ActorFixture extends CharacterBody3D:
	var rig:HandsFixture
	func _ray(a:Vector3,b:Vector3)->Dictionary:
		var q:=PhysicsRayQueryParameters3D.create(a,b,1,[get_rid()])
		return get_world_3d().direct_space_state.intersect_ray(q)
var stage:=Node3D.new()
var checks:=0
var failures:Array[String]=[]

func check(condition:bool,label:String)->void:
	checks+=1
	if not condition:failures.append(label);printerr("FAIL "+label)
func box(origin:Vector3,size:Vector3)->void:
	var body:=StaticBody3D.new();body.position=origin;stage.add_child(body)
	var child:=CollisionShape3D.new();var shape:=BoxShape3D.new();shape.size=size
	child.shape=shape;body.add_child(child)
func observations(offset:Vector3,dx:float,h:float,skin_samples:bool=true,arm:float=.91)->Array:
	var result:Array=[]
	for i in 2:
		var x:=(-1. if i==0 else 1.)*.183
		var point:=offset+Vector3(x+dx,h,-.517)
		result.append({"shoulder":offset+Vector3(x,1.36,0.),"length":arm,"hand":point,
			"pads":PackedVector3Array([point]) if skin_samples else PackedVector3Array()})
	return result
func _initialize()->void:call_deferred("run")
func run()->void:
	root.add_child(stage)
	var p:=ActorFixture.new();p.rig=HandsFixture.new();p.add_child(p.rig);stage.add_child(p)
	for origin in [Vector3.ZERO,Vector3(10,4,0)]:
		box(origin+Vector3(0,.9575,-.88),Vector3(3.,1.915,.8))
	var sensor:=SENSOR.new();sensor.meter=true
	await physics_frame;await physics_frame
	for off:Vector3 in [Vector3.ZERO,Vector3(10,4,0)]:
		p.position=off
		for yaw in [-.29,0.,.29]:
			for dx in [-.16,0.,.16]:
				p.rig.data=observations(off,dx,1.915)
				var found:=sensor.scan(p,Vector3.FORWARD.rotated(Vector3.UP,yaw))
				var label:="%s yaw=%.2f palms x=%.2f"%[off,yaw,dx]
				check(found.get("can_grip",false),"current physical contact at "+label)
				if found.get("can_grip",false):
					check(absf(float(found.point.x)-off.x-dx)<.012,"correct ledge subregion at "+label)
		p.rig.data=observations(off,0.,1.957)
		check(not sensor.scan(p,Vector3.FORWARD).get("can_grip",false),"hands 42mm above lip do not grip")
		p.rig.data=observations(off,0.,1.915,false)
		check(not sensor.scan(p,Vector3.FORWARD).get("can_grip",false),"joint proxy alone cannot grip")
		p.rig.data=observations(off,0.,1.915,true,.4)
		check(not sensor.scan(p,Vector3.FORWARD).get("can_grip",false),"unreachable shoulder cannot grip")
		p.rig.data=observations(off,0.,1.915);p.rig.data[1].pads=PackedVector3Array([off+Vector3(.183,2.1,-.517)])
		check(not sensor.scan(p,Vector3.FORWARD).get("can_grip",false),"one hand cannot grant a bilateral catch")
	# Replay one observed pass across the contact strip at different temporal
	# sampling rates. Actual contact must occur, not a projected future apex.
	p.position=Vector3.ZERO
	for hz in [20,30,60,120]:
		var entered:=false;var earliest:=INF
		for n in range(ceili(float(hz)*.20)+1):
			var t:=float(n)/float(hz)
			p.rig.data=observations(Vector3.ZERO,.16,1.84+.75*t)
			if sensor.scan(p,Vector3.FORWARD).get("can_grip",false):
				entered=true;earliest=minf(earliest,t)
		check(entered and earliest>=.079 and earliest<=.11,"no predictive catch at %d samples/s"%hz)
	print("PARKOUR_TEST fixed geometry scans=",sensor.scans," total rays=",sensor.broad_rays+sensor.narrow_rays)
	test_skins()
	print("PARKOUR CONTACTS ",checks-failures.size(),"/",checks," failures=",failures)
	stage.free();quit(0 if failures.is_empty() else 1)

func surface(mesh:ArrayMesh,bind:int,start:float,n:int)->void:
	var a:=[];a.resize(Mesh.ARRAY_MAX)
	var vertices:=PackedVector3Array();var bones:=PackedInt32Array();var weights:=PackedFloat32Array()
	for i in n:
		vertices.append(Vector3(start+.02*i,.025*(i%3),.015*((i+1)%3)))
		bones.append_array(PackedInt32Array([bind,0,0,0]));weights.append_array(PackedFloat32Array([1.,0.,0.,0.]))
	a[Mesh.ARRAY_VERTEX]=vertices;a[Mesh.ARRAY_BONES]=bones;a[Mesh.ARRAY_WEIGHTS]=weights
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
func test_skins()->void:
	var scene=load("res://native_assets/native_body.scn")
	check(scene!=null,"native body available")
	if scene==null:return
	var body:Node3D=scene.instantiate();stage.add_child(body)
	var sk:Skeleton3D=body.get_node("GeneralSkeleton");var native:MeshInstance3D=sk.get_node("HumanM_BodyMesh")
	var stamp:=HashingContext.new();stamp.start(HashingContext.HASH_SHA256)
	for surf in native.mesh.get_surface_count():
		var arr:=native.mesh.surface_get_arrays(surf);var vs:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
		stamp.update(vs.to_byte_array())
	print("PARKOUR_TEST native mesh vertex SHA256=",stamp.finish().hex_encode())
	var grip:=HANDS.new();grip.configure(sk,native)
	var first:=grip.get_chains();check(first.size()==2,"production skeleton supplies bilateral reach")
	if first.size()!=2:return
	var n0:int=first[0].pads.size();var n1:int=first[1].pads.size()
	check(n0>0 and n1>0,"weighted production pads both hands")
	grip.set_contact(Vector3.ZERO,Vector3.ONE,Vector3.BACK,1.,true,Vector3.ZERO)
	grip.configure(sk,native);var again:=grip.get_chains()
	check(again.size()==2 and not grip.engaged and not grip.caught,"rebind clears stale contact and chains")
	if again.size()==2:check(again[0].pads.size()==n0 and again[1].pads.size()==n1,"rebind does not duplicate pads")
	var model:=MeshInstance3D.new();var mesh:=ArrayMesh.new();var skin:=Skin.new()
	skin.add_bind(sk.find_bone("LeftMiddleDistal"),Transform3D.IDENTITY)
	skin.add_bind(sk.find_bone("RightMiddleDistal"),Transform3D.IDENTITY)
	surface(mesh,0,-.07,3);surface(mesh,0,.03,6);surface(mesh,1,0.,3)
	model.mesh=mesh;model.skin=skin;sk.add_child(model)
	grip.configure(sk,model)
	var got_second:=false
	for pad in grip.pad_samples[0]:
		if int(pad[3])==1 and int(pad[4])==5:got_second=true
	check(got_second,"left finger extrema keep local surface ID and local vertex index")
	check(grip.pad_samples[1].size()>0,"numeric skin binding on second hand")
	var contact:=CONTACT.new()
	check(contact.configure(sk,native),"original body contact support preserved")
	contact.correction(stage,sk,Vector3(0,100,0),Vector3.RIGHT,1./60.)
	print("PARKOUR_TEST native weighted supports=",contact.last_sample_count)
	check(contact.configure(sk,model),"new topology has contact support without source indices")
	var fix:=contact.correction(stage,sk,Vector3(-1.,100.,0.),Vector3.RIGHT,1./60.)
	check(contact.last_sample_count>0 and contact.last_sample_count<=12 and fix.x<-.001,"generated weighted contact on changed skin")

