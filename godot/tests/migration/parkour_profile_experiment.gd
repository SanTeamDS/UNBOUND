extends SceneTree
## Opt-in developer A/B: never changes the shipping controller or other files.
## Compile an in-memory copy with the candidate profile hook and run actual
## capsule sweeps/skin deformation. Local native animation packs are required.
const PLAYER=preload("res://game/player/player_controller.gd")
const RIG=preload("res://game/player/native_humanoid.gd")
const PROFILE=preload("res://game/player/native_parkour_profile.gd")
var stage:=Node3D.new()
var checks:=0
var bad:Array[String]=[]

func check(c:bool,label:String)->void:
	checks+=1
	if not c:bad.append(label);printerr("FAIL "+label)
func candidate()->GDScript:
	var src:String=PLAYER.source_code
	if src.contains("GROUND_TRAVERSE.standing_kind"):return PLAYER
	var h:=src.find("func _native_kind(");var i:=src.find("\n",h);var j:=src.find("\nfunc _native_length",i)
	if h<0 or j<=i:return null
	src=src.left(i)+"\n\treturn GROUND_TRAVERSE.standing_kind(rise,depth,MAX_LEDGE,bool(rig.call(\"has_native_clip\",\"vault\")),bool(rig.call(\"has_native_clip\",\"mantle\")),bool(rig.call(\"has_native_clip\",\"climb\")))\n"+src.substr(j)
	var old:="\tif kind!=\"climb\" and absf(absolute_rise-base_height)>.15:return false\n\tif not airborne and kind==\"climb\" and (absolute_rise<1.80 or absolute_rise>MAX_LEDGE):return false"
	if not src.contains(old):return null
	src=src.replace(old,"\tif not airborne and _native_kind(absolute_rise,depth)!=kind:return false\n\tvar adapt_ground:=not airborne and GROUND_TRAVERSE.adapted_ground(kind,absolute_rise)")
	src=src.replace("const TERRAIN_PRESENTATION","const GROUND_TRAVERSE=preload(\"res://game/player/native_parkour_profile.gd\")\nconst TERRAIN_PRESENTATION")
	src=src.replace("var dur:=_native_length(kind)","var dur:=_native_length(kind)\n\tif adapt_ground:dur+=minf(.20,absf(absolute_rise-base_height)*.35)")
	src=src.replace("if height_adapted and not smooth","if (height_adapted or adapt_ground) and not smooth")
	src=src.replace("var origin_y:=_native_anchor_floor+_native_entry_floor_offset*alignment","var origin_y:=_native_anchor_floor+_native_entry_floor_offset*alignment\n\tif not _parkour_airborne:origin_y+=GROUND_TRAVERSE.root_y(_native_anchor_kind,_parkour_height,p,_native_entry_phase)")
	var code:=GDScript.new();code.source_code=src
	return code if code.reload()==OK else null
func box(at:Vector3,size:Vector3)->StaticBody3D:
	var b:=StaticBody3D.new();b.position=at;b.collision_layer=1
	var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c);stage.add_child(b);return b
func _initialize()->void:call_deferred("run")
func run()->void:
	root.add_child(stage);box(Vector3(0,-.5,0),Vector3(24,1,24))
	var variant:=candidate()
	if variant==null:printerr("No matching checkpoint/controller");quit(2);return
	var rows:=[
		[1.10,.55,.0,"vault",false],[1.,2.,.22,"mantle",false],[2.,2.,-.22,"climb",false],
		[.72,.55,-.24,"vault",false],[1.30,2.,.24,"mantle",false],[1.62,2.,.0,"climb",false],
		[1.30,2.,.0,"",true],[1.62,.30,.0,"",false],[3.5,2.,.0,"",false]]
	for i in rows.size():
		var r:Array=rows[i]
		var before:Dictionary=await scenario(PLAYER,r)
		var after:Dictionary=await scenario(variant,r)
		var label:="h=%.2f d=%.2f yaw=%.2f block=%s"%[r[0],r[1],r[2],r[4]]
		print("PARKOUR_AB ",label," base=",before," candidate=",after)
		check(after.kind==r[3],"expected checked selection "+label)
		if after.kind!="":
			check(after.completed and after.blocked=="","physical path to end "+label)
			check(after.pen<=maxf(.045,float(before.pen)+.006),"max sampled skin penetration within baseline +6mm or floor 45mm "+label)
			check(after.ground>=minf(-.03,float(before.ground)-.01),"launch/exit support within baseline "+label)
		if i<3 and before.kind==after.kind:
			check(before.completed==after.completed and absf(before.pen-after.pen)<.006,"accepted route matched "+label)
	print("PARKOUR EXPERIMENT ",checks-bad.size(),"/",checks," failures=",bad)
	stage.free();quit(0 if bad.is_empty() else 1)

func scenario(script:GDScript,r:Array)->Dictionary:
	var h:float=r[0];var depth:float=r[1];var at:=Vector3(0,.5*h,-1.03-depth*.5)
	var obstacle:=box(at,Vector3(3.,h,depth))
	var block:StaticBody3D
	if r[4]:block=box(Vector3(0,h+.64,-1.96),Vector3(2.,1.25,1.3))
	var p=script.new();p.position=Vector3(0,.05,0);stage.add_child(p);p.setup(RIG.new())
	for n in 12:await physics_frame
	var rig=p.rig
	var skin=rig._air_contact
	var sk:Skeleton3D=rig.skeleton
	var ok:bool=p._begin_parkour(Vector3.FORWARD.rotated(Vector3.UP,r[2]))
	var kind:String=p._parkour_kind if ok else ""
	var worst:=0.;var floor_y:=INF;var ticks:=0;var block_reason:="";var complete:=false
	if ok:
		for n in 150:
			await physics_frame;ticks+=1
			var transforms:Array[Transform3D]=[]
			for b in sk.get_bone_count():transforms.append(sk.global_transform*sk.get_bone_global_pose(b))
			for idx in range(skin._starts.size()-1):
				var point:=Vector3.ZERO
				for j in range(skin._starts[idx],skin._starts[idx+1]):point+=(transforms[skin._bind_ids[j]]*skin._local_points[j])*skin._weights[j]
				var q:=point-at
				var pen:=minf(1.5-absf(q.x),minf(h*.5-absf(q.y),depth*.5-absf(q.z)))
				worst=maxf(worst,pen);floor_y=minf(floor_y,point.y)
			if p._parkour_points.is_empty():
				complete=String(p.action)=="land" or String(p.action)=="idle"
				block_reason=p.last_parkour_reason if not complete else "";break
	p.queue_free();obstacle.queue_free()
	if block:block.queue_free()
	await physics_frame;await physics_frame
	return {"kind":kind,"completed":complete,"blocked":block_reason,"pen":snappedf(worst,.0001),"ground":snappedf(floor_y,.0001) if floor_y<INF else 0.,"ticks":ticks}

