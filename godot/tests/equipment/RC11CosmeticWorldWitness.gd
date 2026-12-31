extends SceneTree
## Actual viewport touch, existing non-functional game presentation actions only.
## No targeting, damage, physical projectiles or real-world weapon mechanics.
const W=preload("res://game/World.tscn")
var w:Node3D
var p:CharacterBody3D
var ui:Control
var out:FileAccess
var events:FileAccess
var summary:FileAccess
var render_out:FileAccess
var render_count:=0
var final_fx:Dictionary={}
class RenderProbe extends Node:
 var witness:SceneTree
 func _ready():process_priority=900
 func _process(_dt):witness.render_sample()
var tick:=0
var segment:="start"
var notes:Array[String]=[]
var action_events:Array=[]
var change_events:Array=[]
var out_dir:=""
var skin:Skeleton3D
var displays:Node
var phase_events:=0
var failures:=0
func _initialize():run.call_deferred()
func v(x:Vector3)->Array:return [x.x,x.y,x.z]
func t(x:Transform3D)->Array:return [v(x.basis.x),v(x.basis.y),v(x.basis.z),v(x.origin)]
func ck(x:bool,m:String):
 if not x:notes.append(m);failures+=1;printerr("COSMETIC FAIL ",m)
func raw(id:int,at:Vector2,down:bool,cancel:=false):
 var e:=InputEventScreenTouch.new();e.index=id;e.position=at;e.pressed=down;e.canceled=cancel;root.push_input(e,true)
func step(n:int,record:=true):
 for i in n:
  await physics_frame
  tick+=1
  if record:sample()
 await process_frame
func tap(name:String,id:=2):
 var pos:Vector2=ui.buttons[name];raw(id,pos,true);await step(2);raw(id,pos,false);await step(2)
func select_next(mode:int):
 await tap("weapon",3);await step(24)
 ck(p.weapon_mode==mode,"actual raw UI selection %d"%mode)
 var count:=0
 for n in p.rig.props:
  if n.is_visible_in_tree() and n.get_child_count()>0:count+=1
 ck(count==(0 if mode==0 else 1),"settled one cosmetic item %d, saw %d"%[mode,count])
func on_action(mode:int):
 action_events.append({"tick":tick,"segment":segment,"mode":mode});events.store_line(JSON.stringify(action_events.back()))
func on_change(mode:int):change_events.append({"tick":tick,"segment":segment,"mode":mode})
func fx_debug()->Dictionary:
 var node:=p.get_node_or_null("EquipmentPresentation")
 return node.get_debug_state() if is_instance_valid(node) else {}
func render_sample():
 if not is_instance_valid(p) or not is_instance_valid(skin) or not render_out or not render_out.is_open():return
 var fx:=fx_debug()
 var visible:Array=[]
 for i in range(1,p.rig.props.size()):
  var pp:Node3D=p.rig.props[i]
  if pp.is_visible_in_tree():
   var m:=pp.get_node_or_null("VisualAccent") as Node3D
   visible.append({"mode":i,"item_pose":t(pp.global_transform),"accent":t(m.global_transform) if m else []})
 var bones:Array=[]
 for i in skin.get_bone_count():bones.append(t(skin.get_bone_global_pose(i)))
 render_out.store_line(JSON.stringify({"frame":render_count,"tick":tick,"segment":segment,"visible":visible,"fx":fx,"bones":bones,"p":v(p.global_position),"cam":t(p.camera.global_transform),"rig_state":p.rig._state_key,"phase":p.attack_phase}))
 render_count+=1
func sample():
 var prop:Array=[];var n_visible:=0;var mesh_count:=0;var body_count:=0
 for i in range(1,p.rig.props.size()):
  var n:Node3D=p.rig.props[i];var visible:=n.is_visible_in_tree()
  if visible:n_visible+=1
  var meshes:Array=[]
  for mi in n.find_children("*","MeshInstance3D",true,false):
   if visible:mesh_count+=1
   var m:Mesh=mi.mesh
   meshes.append({"visible":mi.is_visible_in_tree(),"surface_count":m.get_surface_count() if m else 0,"finite_pose":mi.global_transform.is_finite(),"pose":t(mi.global_transform)})
   if not mi.global_transform.is_finite():failures+=1
  body_count+=n.find_children("*","CollisionObject3D",true,false).size()
  prop.append({"mode":i,"visible":visible,"pose":t(n.global_transform),"meshes":meshes})
 var bones:Array=[]
 for i in skin.get_bone_count():
  var pose:=skin.get_bone_global_pose(i);bones.append(t(pose))
  if not pose.is_finite() or pose.basis.determinant()<=0:failures+=1
 out.store_line(JSON.stringify({"tick":tick,"segment":segment,"p":v(p.global_position),"v":v(p.velocity),"basis":t(p.global_transform),"cam":t(p.camera.global_transform),"grounded":p.grounded,"action":p.action,"mode":p.weapon_mode,"phase":p.attack_phase,"rig_state":p.rig._state_key,"visual_items":n_visible,"visible_meshes":mesh_count,"collision_object_count":body_count,"bones":bones,"props":prop,"fx":fx_debug()}))
 if n_visible>1 or body_count!=0:failures+=1
func run():
 root.size=Vector2i(1280,720);out_dir=OS.get_cmdline_user_args()[0];DirAccess.make_dir_recursive_absolute(out_dir)
 out=FileAccess.open(out_dir+"/world.jsonl",FileAccess.WRITE);events=FileAccess.open(out_dir+"/actions.jsonl",FileAccess.WRITE);summary=FileAccess.open(out_dir+"/summary.json",FileAccess.WRITE);render_out=FileAccess.open(out_dir+"/render.jsonl",FileAccess.WRITE)
 set_meta("resume_map",2);w=W.instantiate();root.add_child(w);await step(130,false)
 p=w.player;ui=w.controls;w.driver.force_touch=true;w.driver.hide_touch_with_pad=false;w.driver._refresh();ui.visible=true
 ck(p.reset_to(Vector3(-2.2,0,9.0)),"actual clear initial World pose")
 p.set_camera_angles(PI,.20);await step(40,false)
 displays=p.rig.body.get_node_or_null("DenimDisplay");skin=displays.skeleton
 var bound_skin_count:=0
 for mi in displays.find_children("*","MeshInstance3D",true,false):
  if mi.skin!=null:bound_skin_count+=1
 ck(skin.get_bone_count()==55 and not p.rig.character_mesh.visible and bound_skin_count==9,"single actual Denim skin 9 bound meshes")
 p.attack_started.connect(on_action);p.weapon_changed.connect(on_change)
 tick=0
 var watcher:=RenderProbe.new();watcher.witness=self;root.add_child(watcher)
 segment="neutral";await step(20)
 for mode in [0,1,2,3]:
  segment="select_%d"%mode
  if mode>0:await select_next(mode)
  segment="idle_%d"%mode;await step(16)
  segment="gesture_%d"%mode;var prior:int=action_events.size();await tap("attack");await step(64)
  ck(action_events.size()==prior+1,"one existing presentation action event %d"%mode)
  ck(p.attack_phase==0.,"action recovery %d"%mode)
  if mode in [1,2]:
   # Existing input toggle for cosmetic display; no target or scene hit test added.
   segment="display_%d"%mode;await tap("aim");await step(18);await tap("aim");await step(16)
  segment="rapid_%d"%mode;prior=action_events.size();await tap("attack");await tap("attack");await step(66)
  ck(action_events.size()==prior+1,"duplicate touch during ongoing action suppressed %d"%mode)
  segment="cancel_modal_%d"%mode;prior=action_events.size();w.pause_game(true);await step(4);await tap("attack");await step(4);ck(action_events.size()==prior,"modal owns raw action %d"%mode)
  # Existing modal resume path (actual control), not synthetic player operations.
  w.pause_game(false);w.driver.force_touch=true;w.driver._refresh();ui.visible=true;await step(5)
 segment="select_0";await select_next(0);segment="neutral_end";await step(35)
 final_fx=fx_debug()
 if not final_fx.is_empty():
  ck(final_fx.accepted==6 and final_fx.presented==6 and final_fx.sound_count==6 and final_fx.flash_count==4 and final_fx.suppressed==0,"accepted existing actions exactly one cosmetic presentation and sound")
  ck(final_fx.pending_mode==-1 and final_fx.active_mode==-1 and not final_fx.visual.active,"all cosmetic visual slots idle after recovery")
  ck(final_fx.visual.mesh_instances==2 and final_fx.visual.dynamic_lights==0 and final_fx.visual.physics_objects==0 and int(final_fx.get("pooled_mesh_instances",2))<=4,"bounded visual pool no physics/dynamic lights")
 summary.store_string(JSON.stringify({"fx_final":final_fx,"actual_render_count":render_count,"failures":failures,"notes":notes,"action_events":action_events,"change_events":change_events,"recorded_ticks":tick,"bone_count":skin.get_bone_count(),"actual_Denim_mesh_count":bound_skin_count,"all_display_mesh_nodes":displays.find_children("*","MeshInstance3D",true,false).size()}))
 watcher.set_process(false);watcher.queue_free();render_out.close();out.close();events.close();summary.close();print("RC11 COSMETIC WORLD ",failures," failures ticks ",tick," action events ",action_events.size());w.vehicle_audio.bind_vehicle(null);w.queue_free();await step(8,false);quit(int(failures>0))
