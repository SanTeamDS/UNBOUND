extends SceneTree
## Isolated real player scene/route: no lab, car controller, legacy district or settings dependency.
const PLAYER=preload("res://game/player/player_controller.gd")
const RIG=preload("res://game/player/native_humanoid.gd")
const HUD=preload("res://game/ui/mobile_controls.gd")
var actor:CharacterBody3D
var ui:Control
var stage:Node3D
var failures:Array[String]=[]
var count:=0

func _initialize()->void:call_deferred("run")
func check(ok:bool,label:String)->void:
 count+=1
 if not ok:failures.append(label);printerr("FAIL ",label)
func frames(n:int)->void:
 for i in n:await physics_frame
 await process_frame
func box(at:Vector3,size:Vector3,layer:int)->StaticBody3D:
 var body:=StaticBody3D.new();body.collision_layer=layer;body.collision_mask=0;stage.add_child(body);body.position=at
 var collider:=CollisionShape3D.new();var shape:=BoxShape3D.new();shape.size=size;collider.shape=shape;body.add_child(collider)
 return body
func touch(id:int,at:Vector2,value:bool)->void:
 var e:=InputEventScreenTouch.new();e.index=id;e.position=at;e.pressed=value;Input.parse_input_event(e)
func drag(id:int,to:Vector2,relative:Vector2)->void:
 var e:=InputEventScreenDrag.new();e.index=id;e.position=to;e.relative=relative;Input.parse_input_event(e)
func feed()->void:
 if is_instance_valid(actor) and is_instance_valid(ui):
  var c=ui.sample_controls()
  actor.set_controls(c.move,c.look_delta,c.sprint,c.jump_pressed,c.parkour_pressed,c.aim,c.attack_pressed,c.weapon_mode)
  ui.set_jump_context(actor.get_jump_context())
func pace()->float:return Vector2(actor.velocity.x,actor.velocity.z).length()
func run()->void:
 root.size=Vector2i(1280,720);stage=Node3D.new();root.add_child(stage)
 box(Vector3(0,-.5,0),Vector3(32,1,32),1|32)
 actor=PLAYER.new();actor.position=Vector3(0,.12,3);stage.add_child(actor);actor.setup(RIG.new())
 var canvas:=CanvasLayer.new();stage.add_child(canvas);ui=HUD.new();canvas.add_child(ui);ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 var engine_name:=str(ProjectSettings.get_setting("physics/3d/physics_engine"))
 print("SMOKE engine:",Engine.get_version_info().string," physics:",engine_name)
 process_frame.connect(feed);await frames(40)
 var report:Dictionary=actor.rig.get_rig_report()
 print("RIG ",report," exported motion clips:",actor.rig._clip_map.size())
 check(actor.is_on_floor() and actor.grounded,"settle on road static layer")
 check(report.bones==55 and report.surfaces==6 and report.triangles==28840,"exact character topology")
 check(report.gap.is_empty() and actor.rig._clip_map.size()==20,"native libraries registered without gaps")
 check(actor.collision_layer==2 and actor.collision_mask==25 and actor._camera_query.collision_mask==25 and actor._body_query.collision_mask==25,"new physical mask contract")
 var joy:=Vector2(132,ui.size.y-131)
 touch(0,joy,true);await process_frame;drag(0,joy+Vector2(0,-.2)*ui.RADIUS,Vector2(0,-.2)*ui.RADIUS);await frames(60)
 check(absf(pace()-1.52)<.06,"screen drag fixed gait")
 drag(0,joy+Vector2(0,-1)*ui.RADIUS,Vector2(0,-.8)*ui.RADIUS);await frames(30)
 check(pace()>5.7,"screen drag running transition")
 touch(0,joy,false);await frames(45);check(pace()<.1,"touch release stop")
 # Isolated fixtures, created after motion so no effect on gait. Props and cars
 # are actual shape-query blockers, but cannot supply a static parkour wall ray.
 for layer in [8,16]:
  var at:=Vector3(8,1,0) if layer==8 else Vector3(-8,1,0)
  var blocker:=box(at,Vector3(1,2,1),layer);await frames(3)
  check(not actor._free_at(at-Vector3.UP*.94),"clearance blocks layer "+str(layer))
  check(actor._ray(at+Vector3(0,0,2),at-Vector3(0,0,2)).is_empty(),"parkour surface excludes layer "+str(layer))
  var q:=PhysicsShapeQueryParameters3D.new();q.shape=actor.camera_shape;q.collision_mask=actor._camera_query.collision_mask;q.transform=Transform3D(Basis.IDENTITY,at)
  check(not actor.get_world_3d().direct_space_state.intersect_shape(q,1).is_empty(),"camera detects layer "+str(layer))
  blocker.queue_free();await frames(3)
  check(actor._free_at(at-Vector3.UP*.94),"clearance opens after removal layer "+str(layer))
 process_frame.disconnect(feed)
 print("CHARACTER MODULE SMOKE ",count-failures.size(),"/",count," failures ",failures)
 quit(0 if failures.is_empty() else 1)
