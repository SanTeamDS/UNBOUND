extends SceneTree
## State/route QA with real target Sport, real 55-bone actor & old on-foot HUD.
## Geometry-independent fixture profile/pose tests logic only. Production profile
## must pass separately; initial no-profile test proves there is NO fake seating.
const SESSION = preload("res://game/interaction/VehicleSession.gd")
const PLAYER = preload("res://game/player/player_controller.gd")
const RIG = preload("res://game/player/native_humanoid.gd")
const CONTROLS = preload("res://game/ui/mobile_controls.gd")
class TestWorld extends Node3D:
	func get_vehicle_spawn() -> Transform3D:
		return Transform3D(Basis.IDENTITY, Vector3(0,0.12,0))
class FixtureProfile extends RefCounted:
	## Strictly synthetic markers to exercise state machine, never used in game.
	var ratio := 0.0
	func bind(_body:RigidBody3D) -> bool:return true
	func is_ready()->bool:return true
	func approach_points()->Array[Vector3]:
		return [Vector3(-1.6,0,2.65),Vector3(-1.6,0,-2.65),Vector3(1.6,0,2.65),Vector3(1.6,0,-2.65)]
	func get_door_sweep()->Dictionary:return {"center":Vector3(-1.45,0.74,0.0),"size":Vector3(1.12,0.85,1.55)}
	func get_anchor(k:StringName)->Transform3D:
		var positions := {"approach_left":Vector3(-1.72,0.0,0.55),"exit_left":Vector3(-1.72,0.0,0.55),"handle_left":Vector3(-0.88,0.84,0.58),"camera_focus":Vector3(0,0.9,0),"seat_driver":Vector3(-0.4,0.68,0.0)}
		return Transform3D(Basis.IDENTITY, positions.get(k,Vector3.ZERO))
	func set_door_ratio(q:float)->void:ratio=q
class FixturePose extends RefCounted:
	var p:CharacterBody3D
	var car:Node3D
	var base:Dictionary={}
	var began:=false
	func setup(actor:CharacterBody3D,adapter:Node3D)->void:p=actor;car=adapter
	func begin()->void:
		began=true
		var gait=preload("res://game/player/native_gait.gd").new()
		gait.configure(p.rig.skeleton,p.rig.GROUND_BANK);base=gait.sample(0.0,Vector3.ZERO)
	func door(t:float)->float:return smoothstep(0.1,0.3,t)*(1.0-smoothstep(0.76,1.0,t))
	func apply(_t:float,_exiting:bool)->void:pass

var checks:=0
var failures:=0
var scene:Node3D
var actor:CharacterBody3D
var hud:Control
var session:Node3D
var body:RigidBody3D
func _initialize()->void:call_deferred("run")
func check(ok:bool,label:String)->void:
	checks+=1;print(("PASS " if ok else "FAIL "),label)
	if not ok:failures+=1
func ticks(count:int,c:Dictionary={})->void:
	for i in count:
		await physics_frame
		if not c.is_empty():session.submit(c)
func command(vehicle:=false,move:=Vector2.ZERO,jump:=false,gas:=0.0,brake:=0.0)->Dictionary:
	return {"vehicle_press":vehicle,"move":move,"look_delta":Vector2.ZERO,"sprint":false,"jump_pressed":jump,"parkour_pressed":false,"aim":false,"attack_pressed":false,"weapon_mode":0,"gas":gas,"brake":brake,"steer":0.0}
func prop(local:Vector3)->StaticBody3D:
	var blocker:=StaticBody3D.new();blocker.collision_layer=8;blocker.collision_mask=0
	blocker.position=body.to_global(local)
	var shape:=CollisionShape3D.new();shape.shape=BoxShape3D.new();shape.shape.size=Vector3(0.5,0.6,0.5)
	blocker.add_child(shape);scene.add_child(blocker)
	return blocker
func run()->void:
	print("engine=",Engine.get_version_info().string," physics=",ProjectSettings.get_setting("physics/3d/physics_engine"))
	scene=Node3D.new();root.add_child(scene)
	var world:=TestWorld.new();scene.add_child(world)
	var floor:=StaticBody3D.new();floor.collision_layer=33;floor.collision_mask=0;floor.set_meta("surface","dry")
	floor.position.y=-0.5
	var shape:=CollisionShape3D.new();shape.shape=BoxShape3D.new();shape.shape.size=Vector3(100,1,100);floor.add_child(shape);world.add_child(floor)
	actor=PLAYER.new();actor.position=Vector3(-1.72,0.02,0.56);scene.add_child(actor)
	actor.setup(RIG.new())
	var canvas:=CanvasLayer.new();scene.add_child(canvas)
	hud=CONTROLS.new();canvas.add_child(hud)
	session=SESSION.new();scene.add_child(session);session.setup(scene,actor,hud,world,null,null,SESSION.SPORT,false)
	body=session.body
	await ticks(60,command())
	check(actor.grounded and actor.rig.skeleton.get_bone_count()==55,"real character grounded with 55 bones")
	check(body is RigidBody3D and is_instance_valid(session.view) and body.get_node_or_null("VisualBody/Shell")!=null,"real new Sport and target VehicleView")
	check(not session.can_board() and not session.near_door() and not session.submit_drive_command(0,1,0),"without real profile there is no entry/drive prompt")
	check(session.stream_focus()==actor,"stream focus on pedestrian")
	session.submit(command(true));await ticks(30,command(false,Vector2(0,1)))
	check(session.state=="foot" and absf(session.car.get_speed_mps())<0.03 and actor.global_position.z>0.6,"foot control works and car remains parked")
	# Fixture only: test route/ownership/obstruction without inventing door fit.
	actor.global_position=Vector3(-1.72,0.018,0.55);actor.velocity=Vector3.ZERO
	var fixture:=FixtureProfile.new()
	var pose:=FixturePose.new()
	check(session.car.install_profile(fixture),"test-only fixture installation")
	session.pose=pose;pose.setup(actor,session.car)
	await ticks(10,command())
	check(session.near_door() and session.door_clear() and session.exit_floor().is_finite(),"fixture context actual physics clear")
	var blocker:=prop(Vector3(-1.45,0.74,0.0))
	await ticks(2)
	check(not session.door_clear() and not session.route_to_door(),"real prop blocks door sweep")
	blocker.queue_free();await ticks(3)
	check(session.route_to_door(),"clear route returns after removal")
	actor.global_position=Vector3(1.65,0.018,0.55);actor.velocity=Vector3.ZERO;await ticks(8,command())
	check(session.near_door() and session.route_to_door() and session.route.size()>=3,"passenger-side path routes around actual chassis")
	actor.global_position=Vector3(-1.72,0.018,0.55);actor.velocity=Vector3.ZERO;await ticks(8,command())
	check(session.route_to_door(),"driver side route restored")
	session.change("approach");session.submit(command(false,Vector2.ZERO,true))
	check(session.state=="foot","approach cancels on jump")
	await ticks(100,command())
	actor.global_position=Vector3(-1.72,0.018,0.55);actor.velocity=Vector3.ZERO;await ticks(15,command())
	session.enter()
	check(session.state=="enter" and actor.collision_layer==0 and actor.collision_mask==0 and pose.began,"entry clears capsule and starts pose")
	var moving_obstruction:=prop(Vector3(-1.45,0.74,0.0));await ticks(5)
	var held_phase:float=session.phase
	await ticks(20,command())
	check(is_equal_approx(held_phase,session.phase),"new obstacle prevents progression")
	moving_obstruction.queue_free();await ticks(190,command())
	check(session.state=="drive" and session.car.is_occupied() and session.car.get_driver_owner()==session,"fixture transition claims actual vehicle")
	check(session.stream_focus()==body,"stream focus changes to vehicle")
	session.set_modal(true);check(not session.submit_drive_command(0,1,0),"modal blocks drive command")
	session.set_modal(false);check(not session.submit_drive_command(0,1,0),"resume requires neutral")
	session.submit_drive_command(0,0,0);session.submit_drive_command(0,1,0);await ticks(50)
	session.try_exit();check(session.state=="drive","exit rejected while rolling")
	session.submit_drive_command(0,0,1);await ticks(160)
	var exit_obstruction:=prop(Vector3(-1.45,0.74,0.0));await ticks(2)
	session.try_exit();check(session.state=="drive","exit rejected with blocked door")
	exit_obstruction.queue_free();await ticks(3)
	session.try_exit();check(session.state=="exit" and not session.car.is_occupied(),"exit releases ownership and parks")
	await ticks(180,command())
	check(session.state=="foot" and actor.collision_layer==2 and actor.collision_mask==25 and actor.is_physics_processing(),"exit restores real capsule and controls")
	check(session.stream_focus()==actor,"exit restores pedestrian streaming focus")
	session.reset_session();await ticks(50,command())
	check(session.state=="foot" and not session.car.is_occupied(),"reset retains safe foot ownership")
	print("VehicleSession checks ",checks,", failures ",failures," (fixture markers/pose; geometric fit NOT evaluated)")
	quit(failures)
