extends SceneTree
## Actual input only. Step from upper platform into an unrelated lower lip,
## then hold and let go. A second approach via a running jump proves a thin
## ledge can hold, cannot magically support the whole capsule, and can be
## released. No scripted teleport, injected sensor results or target writes.
const PLAYER=preload("res://game/player/player_controller.gd")
const RIG=preload("res://game/player/native_humanoid.gd")
var stage:=Node3D.new()
func _initialize()->void:call_deferred("run")
func box(at:Vector3,size:Vector3,layer:int=1)->StaticBody3D:
	var b:=StaticBody3D.new();b.position=at;b.collision_layer=layer
	var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c);stage.add_child(b);return b
func run()->void:
	root.add_child(stage);box(Vector3(0,-.5,0),Vector3(26,1,26))
	var baseline:Dictionary=await scenario(0.,0.,false)
	print("RUN_TO_NARROW ",baseline)
	var fall_fixture:Dictionary={}
	for y in [4.1,3.8,3.5,3.3,4.35]:
		for z in [1.32,1.08,1.56,1.80]:
			var result:=await scenario(y,z,false)
			print("DROP_TO_NARROW ",result)
			if result.held and float(result.stored)>float(result.release_y)+.10:
				fall_fixture=result;break
		if not fall_fixture.is_empty():break
	var retry:Dictionary=await scenario(0.,0.,true)
	print("NARROW_RETRY ",retry)
	var basic:bool=baseline.held and baseline.released and baseline.landed
	var drop_ok:bool=not fall_fixture.is_empty() and fall_fixture.released and fall_fixture.landed
	var fresh:bool=drop_ok and absf(float(fall_fixture.reported)-float(fall_fixture.real_drop))<=.04
	var climbed:bool=retry.held and retry.retry_success
	print("PARKOUR HANG basic=",basic," measured_higher_origin=",drop_ok," fresh_apex=",fresh," retry=",climbed)
	stage.free();quit(0 if basic and fresh and climbed else 1)

func scenario(deck:float,edge_z:float,retry:bool)->Dictionary:
	# A broad platform with the top occupied by a removable obstruction for
	# retry; a 16 cm-deep freestanding ledge otherwise. Both have z=0 front.
	var d:=2.40 if retry else .16
	var h:=2.88
	var obstacle:=box(Vector3(0,h*.5,-d*.5),Vector3(5.,h,d))
	var stopper:StaticBody3D
	if retry:stopper=box(Vector3(0,h+.66,-.91),Vector3(4.,1.22,1.38),8)
	var upper:StaticBody3D
	if deck>0.:upper=box(Vector3(0,deck-.09,edge_z+2.),Vector3(3.,.18,4.))
	var p=PLAYER.new()
	p.position=Vector3(0,deck+.055,(edge_z+.90) if deck>0. else 3.70);stage.add_child(p);p.setup(RIG.new())
	for n in 14:await physics_frame
	var held:=false;var released:=false;var retry_success:=false;var landed:=false;var jump:=false
	var held_ticks:=0;var release_y:=0.;var high_after:=-INF;var stored:=-INF;var err:=99.;var min_tip:=99.
	var wall_max:=0.;var max_tip_dt:=0.;var largest_dt_tick:=-1;var last_tip:Array[Vector3]=[]
	var before_phase:=0.;var next_phase:=0.;var land_y:=0.;var monitored:=0
	var sh:Skeleton3D=p.rig.skeleton;var support=p.rig._air_contact
	for t in 185:
		var stick:=Vector2(0,-.42) if deck>0. else Vector2(0,-1.)
		var press:=false
		if not held and deck<=0. and not jump and p.position.z<=1.28:press=true;jump=true
		if p._air_hanging:
			held=true;held_ticks+=1
			if held_ticks==1:
				stored=p._fall_apex;err=p._air_grip.tip_error
			if held_ticks<14:stick=Vector2.ZERO
			elif retry:
				if held_ticks==14 and is_instance_valid(stopper):stopper.queue_free()
				stick=Vector2.ZERO
				if held_ticks==18:press=true;before_phase=p.parkour_progress
			else:
				stick=Vector2(0,1.);release_y=p.position.y;high_after=release_y
		elif held:
			stick=Vector2.ZERO
			if not retry and not released:released=true
			if retry and not p._parkour_points.is_empty() and next_phase==0.:next_phase=p.parkour_progress
		p.set_controls(stick,Vector2.ZERO,deck<=0.,press,false,false,false,0)
		await physics_frame
		if not p._air_grip.is_empty():min_tip=minf(min_tip,float(p._air_grip.tip_error))
		if held:
			var ends:Array[Vector3]=[]
			for id in ["LeftMiddleDistal","RightMiddleDistal"]:
				ends.append(p.to_local(sh.to_global(sh.get_bone_global_pose(sh.find_bone(id)).origin)))
			if last_tip.size()==2:
				var step:=maxf(last_tip[0].distance_to(ends[0]),last_tip[1].distance_to(ends[1]))
				if step>max_tip_dt:max_tip_dt=step;largest_dt_tick=t
			last_tip=ends
			if monitored<54:
				monitored+=1
				var xs:Array[Transform3D]=[]
				for b in sh.get_bone_count():xs.append(sh.global_transform*sh.get_bone_global_pose(b))
				for i in range(support._starts.size()-1):
					var v:=Vector3.ZERO
					for j in range(support._starts[i],support._starts[i+1]):
						v+=(xs[support._bind_ids[j]]*support._local_points[j])*support._weights[j]
					var pen:=minf(minf(2.5-absf(v.x),minf(v.y,h-v.y)),minf(-v.z,d+v.z))
					wall_max=maxf(wall_max,pen)
		if held and not retry and not p._air_hanging:
			released=true;high_after=maxf(high_after,p.position.y)
			if p.grounded:
				landed=true;land_y=p.position.y;break
		if held and retry and next_phase>0. and p._parkour_points.is_empty() and p.position.y>h-.08:
			retry_success=true;break
		if not held and t>75 and p.grounded:break
	var result:={"deck":deck,"edge_z":edge_z,"held":held,"held_ticks":held_ticks,"released":released,"landed":landed,
		"stored":snappedf(stored,.001) if stored>-INF else 0.,"release_y":snappedf(release_y,.001),
		"reported":snappedf(p._last_drop,.001),"real_drop":snappedf(high_after-land_y,.001) if landed else 0.,
		"variant":p._landing_variant,"grip_error":snappedf(err,.0001),"closest":snappedf(min_tip,.0001),
		"local_tip_step":snappedf(max_tip_dt,.001),"tip_step_tick":largest_dt_tick,"max_skin_inside":snappedf(wall_max,.001),"skin_frames":monitored,"retry_start":snappedf(before_phase,.001),
		"retry_next":snappedf(next_phase,.001),"retry_success":retry_success}
	p.queue_free();obstacle.queue_free()
	if is_instance_valid(upper):upper.queue_free()
	if is_instance_valid(stopper) and not stopper.is_queued_for_deletion():stopper.queue_free()
	await physics_frame;await physics_frame
	return result

