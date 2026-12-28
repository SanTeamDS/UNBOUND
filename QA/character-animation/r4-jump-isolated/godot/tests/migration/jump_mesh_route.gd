extends SceneTree
# Private motion regression. Captures derived geometry minima and joint angles,
# never serializes a commercial source clip or skin.
const P=preload("res://game/player/player_controller.gd")
const R=preload("res://game/player/native_humanoid.gd")
var actor:CharacterBody3D
var sk:Skeleton3D
var stage:Node3D
var mesh:MeshInstance3D
var bones:=PackedInt32Array()
var bind_pose:Array[Transform3D]=[]
var pose:Array[Transform3D]=[]
var points:=PackedVector3Array()
var groups:=PackedInt32Array()
var starts:=PackedInt32Array()
var sample_ids:=PackedInt32Array()
var weights:=PackedFloat32Array()
var job:FileAccess
var frame:=0
var hz:=60
var section:=""
var failures:=0
var max_delta:=0.0

func _initialize()->void:
	call_deferred("run")

func check(ok:bool,what:String)->void:
	if not ok:
		failures+=1
		printerr("FAIL ",what)

func box(at:Vector3,size:Vector3)->void:
	var b:=StaticBody3D.new();b.collision_layer=33
	var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c);b.position=at;stage.add_child(b)

func skin_groups()->void:
	for id in mesh.skin.get_bind_count():
		var b:=sk.find_bone(mesh.skin.get_bind_name(id))
		if b<0:b=mesh.skin.get_bind_bone(id)
		bones.append(b);bind_pose.append(mesh.skin.get_bind_pose(id));pose.append(Transform3D.IDENTITY)
	for s in mesh.mesh.get_surface_count():
		var a:Array=mesh.mesh.surface_get_arrays(s)
		var v:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		var ids:PackedInt32Array=a[Mesh.ARRAY_BONES];var w:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
		var count:=int(ids.size()/float(v.size()))
		for i in v.size():
			var base:=i*count;var best:=base
			for j in count:
				if w[base+j]>w[best]:best=base+j
			var n:=String(sk.get_bone_name(bones[ids[best]]))
			var group:=-1
			if n.begins_with("Left") and ("Foot" in n or "Toe" in n):group=0
			elif n.begins_with("Right") and ("Foot" in n or "Toe" in n):group=1
			elif n.begins_with("Left") and ("Hand" in n or "Thumb" in n or "Index" in n or "Middle" in n or "Ring" in n or "Little" in n):group=2
			elif n.begins_with("Right") and ("Hand" in n or "Thumb" in n or "Index" in n or "Middle" in n or "Ring" in n or "Little" in n):group=3
			elif n=="Head":group=4
			elif (n in ["Chest","Spine","LeftShoulder","RightShoulder","LeftUpperArm","RightUpperArm"]) and v[i].y>1.285:group=5
			if group<0:continue
			points.append(v[i]);groups.append(group);starts.append(sample_ids.size())
			for j in count:
				if w[base+j]<=.00001:continue
				sample_ids.append(ids[base+j]);weights.append(w[base+j])
	starts.append(sample_ids.size())
	print("skin points ",points.size()," weighted binds ",weights.size())

func extrema()->Array[float]:
	var out:Array[float]=[INF,INF,INF,INF,INF,INF]
	for i in pose.size():pose[i]=sk.global_transform*sk.get_bone_global_pose(bones[i])*bind_pose[i]
	for i in points.size():
		var p:=Vector3.ZERO
		for j in range(starts[i],starts[i+1]):p+=(pose[sample_ids[j]]*points[i])*weights[j]
		out[groups[i]]=minf(out[groups[i]],p.y)
	return out

func point(name:String)->Vector3:
	var t:=sk.get_bone_global_pose(sk.find_bone(name))
	return actor.to_local(sk.to_global(t.origin))

func record()->void:
	frame+=1
	var y:=extrema()
	var arms:Array=[]
	var legs:Array=[]
	var rig=actor.rig
	for side in ["Left","Right"]:
		var ar:=point(side+"UpperArm");var el:=point(side+"LowerArm");var hand:=point(side+"Hand")
		var hip:=point(side+"UpperLeg");var knee:=point(side+"LowerLeg");var ankle:=point(side+"Foot")
		arms.append([el.y-ar.y,el.z-ar.z,hand.y-ar.y,hand.z-ar.z,absf(hand.x-ar.x)])
		var angle:=rad_to_deg((hip-knee).normalized().angle_to((ankle-knee).normalized()))
		legs.append([knee.y-hip.y,knee.z-hip.z,ankle.y-hip.y,ankle.z-hip.z,angle])
	var c:Dictionary={"f":frame,"group":section,"state":rig._state_key,"clip":rig.current_clip,"t":rig.current_clip_time,"phase":rig._jump_phase,"ground":actor.grounded,"height":actor.position.y,"impact":actor._jump_impact,"vy":actor.velocity.y,"speed":Vector2(actor.velocity.x,actor.velocity.z).length(),"variant":actor._landing_variant,"sole":[y[0],y[1]],"hand":[y[2],y[3]],"head":y[4],"shoulder":y[5],"body_y":rig.body.position.y,"arms":arms,"legs":legs}
	if job:job.store_line(JSON.stringify(c))
	if rig.current_gap!="":check(false,"missing source: "+rig.current_gap)

func frames(n:int,observe:bool=true)->void:
	for i in n:
		await physics_frame
		if observe:record()

func control(move:Vector2,jump:bool=false)->void:
	actor.set_controls(move,Vector2.ZERO,move.length()>.8,jump,false,false,false,0)

func restart(at:Vector3)->void:
	actor.clear_controls();check(actor.reset_to(at),"reset route")

func run()->void:
	if OS.get_cmdline_user_args().size()>1:hz=int(OS.get_cmdline_user_args()[1])
	Engine.physics_ticks_per_second=hz
	job=FileAccess.open(OS.get_cmdline_user_args()[0],FileAccess.WRITE)
	if job==null:quit(3);return
	stage=Node3D.new();root.add_child(stage);box(Vector3(0,-.5,0),Vector3(120,1,160))
	actor=P.new();actor.position=Vector3(0,.12,3);stage.add_child(actor);actor.setup(R.new())
	sk=actor.rig.skeleton;mesh=actor.rig.character_mesh;skin_groups()
	await frames(int(hz*.65),false)
	section="stand";control(Vector2.ZERO,true);await frames(1);control(Vector2.ZERO);await frames(int(hz*1.35))
	check(actor.grounded,"standing jump grounded")
	section="run";restart(Vector3(2,.05,30));control(Vector2.UP);await frames(int(hz*1.2),false)
	control(Vector2.UP,true);await frames(1);control(Vector2.UP);await frames(int(hz*1.30))
	check(actor.grounded,"running jump grounded")
	for row in [["normal",.8,false],["brace",2.4,false],["roll",3.8,true]]:
		section=row[0];restart(Vector3(-5,float(row[1]),30));control(Vector2.UP if row[2] else Vector2.ZERO)
		await frames(int(hz*2.15))
		check(actor.grounded and actor._landing_variant==row[0],"physics chooses "+String(row[0]))
	section="repeat";restart(Vector3(6,.03,30));control(Vector2.UP);await frames(int(hz*.80),false)
	for i in 3:
		control(Vector2.UP,true);await frames(1);control(Vector2.UP)
		for j in range(int(hz*1.40)):
			await frames(1)
			if actor.grounded and j>int(hz*.45):break
		check(actor.grounded,"repeat contact "+str(i))
		await frames(2)
	await frames(int(hz*.65))
	job.close();print("JUMP_MESH_ROUTE ",("PASS" if failures==0 else "FAIL")," frames=",frame," hz=",hz," failures=",failures)
	quit(0 if failures==0 else 1)