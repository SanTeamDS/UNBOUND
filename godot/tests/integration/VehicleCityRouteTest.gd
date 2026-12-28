extends SceneTree
## Actual world-agent route rerun through the driver ownership adapter.
const ADAPTER=preload("res://game/interaction/VehicleAdapter.gd")
var adapter:Node3D
var owner:Node
var scene:Node3D
var actor:CharacterBody3D
var w:Node3D
var car:RigidBody3D
var fail:=0
var checks:=0
var max_height:=0.
var moved:=0.
var distance:=0.
var ground_samples:=0
var bad_support:=0
var trace:Array=[]
var loop:Array[Vector2]=[
	Vector2(4,12),Vector2(17,12.25),Vector2(19.2,12.25),Vector2(21.3,11.55),Vector2(22.8,9.7),Vector2(23.4,7.2),
	Vector2(23.4,-14.5),Vector2(22.7,-17.4),Vector2(20.8,-19.45),Vector2(18.2,-20.3),Vector2(-18.2,-20.3),
	Vector2(-20.9,-19.55),Vector2(-22.8,-17.5),Vector2(-23.4,-14.7),Vector2(-23.4,8.6),Vector2(-22.7,11.1),
	Vector2(-20.9,12.65),Vector2(-18.4,13.4),Vector2(-3,13.4)]
func _initialize()->void:call_deferred("go")
func ticks(n:int)->void:
	for i in range(n):await physics_frame
func check(label:String,o:bool,value:Variant)->void:
	checks+=1;fail+=int(not o);print("PASS " if o else "FAIL ",label," ",value)
func choose(pos:Vector2,ix:int)->int:
	while ix<loop.size()-1:
		var a:=loop[ix-1];var b:=loop[ix];var ab:=b-a
		if (pos-a).dot(ab)/ab.length_squared()>=.97 or pos.distance_to(b)<.70:ix+=1
		else:break
	return ix
func guide(pos:Vector2,ix:int,r:float)->Vector2:
	var a:=loop[ix-1];var b:=loop[ix];var t:=clampf((pos-a).dot(b-a)/(b-a).length_squared(),0,1)
	var v:=a.lerp(b,t);var remain:=r
	for j in range(ix,loop.size()):
		var len:=v.distance_to(loop[j])
		if remain<=len:return v.lerp(loop[j],remain/maxf(len,.001))
		remain-=len;v=loop[j]
	return loop.back()
func go()->void:
	scene=Node3D.new();root.add_child(scene)
	actor=CharacterBody3D.new();scene.add_child(actor)
	w=load("res://game/world/native_test_world.gd").new();scene.add_child(w);w.setup(actor)
	car=load("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.transform=w.get_vehicle_spawn();ADAPTER.configure_body(car);scene.add_child(car)
	adapter=ADAPTER.new();car.add_child(adapter);adapter.bind(car)
	owner=Node.new();scene.add_child(owner)
	w.set_stream_focus(car)
	var wet:bool="--rain" in OS.get_cmdline_user_args()
	if wet:
		w.set_weather_state(true,.7,.65,2);car.set_road_wetness(.65)
	await ticks(90)
	check("claim actual parked vehicle",adapter.claim_driver(owner) and adapter.submit_drive_command(owner,0,0,0,0),car.global_position)
	var cone:RigidBody3D=w.district.get_node("cone_03");var c0:=cone.global_position
	var i:=1;var last_i:=0;var last:=car.global_position
	check("new actual wheels use dedicated road mask",car.road_mask==32,car.road_mask)
	var all_grounded:=true
	for wheel in car.wheels:all_grounded=all_grounded and wheel.grounded and wheel.surface==("wet" if wet else "dry")
	check("4 grounded, correct city pavement",all_grounded,car.get_telemetry())
	for n in range(4000):
		var pos:=Vector2(car.global_position.x,car.global_position.z)
		i=choose(pos,i)
		if i!=last_i:print("WAYPOINT ",i," ",car.global_position);last_i=i
		if i==loop.size()-1 and pos.distance_to(loop.back())<1.6:break
		var goal:=guide(pos,i,3.8);var v2:=goal-pos
		if v2.length()<.05:break
		var angle:=atan2(-v2.x,-v2.y)
		var err:=angle_difference(car.global_rotation.y,angle)
		var wanted:=5.6 if absf(err)<.30 else 4.0
		if i==loop.size()-1 and pos.distance_to(loop.back())<4.:wanted=2.8
		var speed:=car.linear_velocity.length()
		var steer:=clampf(-err*1.6,-1.0,1.0)
		var gas:=clampf((wanted-speed)*.32,0.0,.62)
		var brake:=clampf((speed-wanted)*.18,0.0,.55)
		adapter.submit_drive_command(owner,steer,gas,brake,0)
		await physics_frame
		distance+=car.global_position.distance_to(last);last=car.global_position
		max_height=maxf(max_height,car.global_position.y);moved=maxf(moved,cone.global_position.distance_to(c0))
		for wheel in car.wheels:
			if wheel.grounded:
				ground_samples+=1
				if wheel.surface not in ["dry","wet"]:bad_support+=1
		if n%300==0:trace.append([pos.x,pos.y,i,speed,car.rotation.y])
		if not car.global_transform.is_finite():break
	check("actual base Sport district loop",i==loop.size()-1 and distance>105 and Vector2(last.x,last.z).distance_to(loop.back())<3,[i,distance,last])
	check("movable cone reacts to actual chassis",moved>.2,moved)
	check("road support not props",bad_support==0,[ground_samples,bad_support])
	check("no large launch",max_height<.35,max_height)
	adapter.submit_drive_command(owner,0,0,1,0);await ticks(120)
	check("service brake complete",car.linear_velocity.length()<.32,car.linear_velocity.length())
	check("driver release and park",adapter.release_driver(owner),adapter.is_occupied())
	print("TRACE ",JSON.stringify(trace));print("TOTAL=",checks," FAIL=",fail);quit(1 if fail else 0)
