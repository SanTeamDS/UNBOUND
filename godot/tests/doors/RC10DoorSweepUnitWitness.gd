extends SceneTree
## Isolated physics witness: real CharacterBody3D capsule slides into the
## same production PushDoor.gd and actual wall/frame boxes. No game project
## mutation, synthetic opening requests, or transform writes after approach.
const DOOR=preload("res://game/interaction/PushDoor.gd")
class Pusher extends CharacterBody3D:
 var desired:=Vector3.ZERO
 var calls:=0
 var accepted:=0
 func _ready():
  collision_layer=2;collision_mask=1|8|16;safe_margin=.004;floor_snap_length=.08
  var c=CollisionShape3D.new();var sh=CapsuleShape3D.new();sh.radius=.32;sh.height=1.8;c.shape=sh;c.position.y=.9;add_child(c)
 func _physics_process(dt:float):
  velocity.x=desired.x;velocity.z=desired.z;velocity.y=velocity.y-dt*15. if not is_on_floor() else -.1
  var incoming=desired
  move_and_slide()
  for i in get_slide_collision_count():
   var h=get_slide_collision(i)
   for j in h.get_collision_count():
    var d=h.get_collider(j)
    if is_instance_valid(d) and d.has_method("receive_player_push"):
     calls+=1
     if d.receive_player_push(self,h.get_position(j),incoming,h.get_normal(j),dt):accepted+=1
var stage:Node3D
var actor:Pusher
var actor2:Pusher
var doors:Array=[]
var crate:RigidBody3D
var out:FileAccess
var blockers:Array=[]
func _initialize():run.call_deferred()
func ticks(n:int):
 for i in n:await physics_frame
func box(name:String,at:Vector3,size:Vector3,layer:int=1)->StaticBody3D:
 var b=StaticBody3D.new();b.name=name;b.position=at;b.collision_layer=layer;b.collision_mask=0;var c=CollisionShape3D.new();var sh=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c);stage.add_child(b);return b
func leaf(at:Vector3,mirror:bool=false):
 var d=DOOR.new();d.name="Leaf"+str(doors.size());d.position=at;d.rotation.y=PI if mirror else 0.;stage.add_child(d);doors.append(d);return d
func frame(width:float):
 box("Floor",Vector3(0,-.25,0),Vector3(14,.5,14))
 box("JambL",Vector3(-width*.5-.05,1.05,0),Vector3(.1,2.1,.16));box("JambR",Vector3(width*.5+.05,1.05,0),Vector3(.1,2.1,.16));box("Head",Vector3(0,2.15,0),Vector3(width+.2,.10,.16))
 box("WallL",Vector3(-width*.5-2.1,1.05,0),Vector3(4.,2.1,.16));box("WallR",Vector3(width*.5+2.1,1.05,0),Vector3(4.,2.1,.16))
func create_crate(at:Vector3):
 crate=RigidBody3D.new();crate.name="Blocker";crate.position=at;crate.collision_layer=8;crate.collision_mask=1|2|8|16;crate.mass=7.8;crate.freeze=true
 var c=CollisionShape3D.new();var s=BoxShape3D.new();s.size=Vector3(.24,.50,.24);c.shape=s;crate.add_child(c);stage.add_child(crate)
func v(x:Vector3):return [x.x,x.y,x.z]
func overlap_actor(d, body:Pusher)->float:
 var p:Vector3=d.to_local(body.global_position+Vector3.UP*.9)
 # The vertical cylindrical part covers the full leaf slab on ground.
 var dx:=maxf(0.,absf(p.x-.45)-.45);var dz:=maxf(0.,absf(p.z)-.024)
 return maxf(0.,.32-sqrt(dx*dx+dz*dz)) if p.y>-.36 and p.y<2.4 else 0.
func run_case(label:String,side:float,speed:float,double_leaf:bool=false,obstacle:String="none"):
 stage=Node3D.new();root.add_child(stage);doors=[];crate=null;actor2=null;frame(1.88 if double_leaf else .96)
 if double_leaf:leaf(Vector3(-.91,0,0));leaf(Vector3(.91,0,0),true)
 else:leaf(Vector3(-.45,0,0))
 actor=Pusher.new();actor.position=Vector3(0,.01,side*1.6);stage.add_child(actor)
 if obstacle=="opening":create_crate(Vector3(.1,.25,-side*.61))
 if obstacle=="opposing":
  actor2=Pusher.new();actor2.position=Vector3(0,.01,-side*1.6);stage.add_child(actor2)
  actor.collision_mask|=2;actor2.collision_mask|=2
 await ticks(20);var idle_before=doors[0].get_debug_state();var fake=doors[0].receive_player_push(actor,Vector3.ZERO,Vector3.FORWARD,Vector3.BACK,1./60.)
 var max_angle=0.;var min_angle=0.;var overlaps=0.;var steps=0;var blocked_ticks=0;var reopening=0;var clear_tick=-1;var placed=false;var max_step=0.;var prev=0.;var first_angle_tick=-1;var events=[];var last="";var blocked_actor=false;var blocked_crate=false;var max_query=0;var angle2=0.;var rejects=0;var overlap2=0.;var blocked_actor2=false;var opposing_clear_early=false
 actor.desired=Vector3(0,0,-side*speed)
 if obstacle=="opposing":actor2.desired=Vector3(0,0,side*speed)
 for i in 680:
  await physics_frame
  var a:float=doors[0].get_open_angle_degrees();max_angle=maxf(max_angle,a);min_angle=minf(min_angle,a);max_step=maxf(max_step,absf(a-prev));prev=a
  if absf(a)>.1 and first_angle_tick<0:first_angle_tick=i
  if doors.size()>1:angle2=maxf(angle2,absf(doors[1].get_open_angle_degrees()))
  for d in doors:
   overlaps=maxf(overlaps,overlap_actor(d,actor))
   if is_instance_valid(actor2):overlap2=maxf(overlap2,overlap_actor(d,actor2))
  var st=doors[0].get_debug_state();max_query=maxi(max_query,st.last_tick_checks)
  if st.blocked:
   blocked_ticks+=1;blocked_actor=blocked_actor or st.last_blocker_id==actor.get_instance_id();blocked_crate=blocked_crate or (is_instance_valid(crate) and st.last_blocker_id==crate.get_instance_id())
   blocked_actor2=blocked_actor2 or (is_instance_valid(actor2) and st.last_blocker_id==actor2.get_instance_id())
  if st.state=="reopening":reopening+=1
  if st.state!=last:events.append([i,st.state,a,st.last_blocker_id]);last=st.state
  if actor.position.z*side< -1.05 and clear_tick<0:
   clear_tick=i;actor.desired=Vector3.ZERO
   if obstacle=="closing":
    create_crate(Vector3(.08,.25,-side*.42));placed=true
   elif obstacle=="late_actor":
    actor2=Pusher.new();actor2.position=Vector3(.36,.01,-side*.65);stage.add_child(actor2);actor.collision_mask|=2;actor2.collision_mask|=2;placed=true
   if obstacle=="opposing" and i<180:opposing_clear_early=true
  if obstacle=="opposing" and i==180 and is_instance_valid(actor2):actor2.desired=Vector3(0,0,-side*1.52)
  if obstacle=="late_actor" and i==270 and is_instance_valid(actor2):actor2.desired=Vector3(0,0,-side*1.52)
  if obstacle=="opening" and i==150:actor.desired=Vector3.ZERO
  if obstacle=="closing" and i==250 and is_instance_valid(crate):crate.queue_free();crate=null
  if obstacle=="opening" and i==190 and is_instance_valid(crate):crate.queue_free();crate=null;actor.desired=Vector3(0,0,-side*speed)
  var all_closed:=true
  for d in doors:all_closed=all_closed and d.is_closed()
  if clear_tick>=0 and all_closed and i>clear_tick+40 and (obstacle!="closing" or i>250) and (obstacle!="late_actor" or i>270):break
  out.store_line(JSON.stringify({"case":label,"tick":i,"a":a,"actor":v(actor.position),"actor2":v(actor2.position) if is_instance_valid(actor2) else [],"v":v(actor.velocity),"state":st.state,"b":st.blocked,"bid":st.last_blocker_id,"q":st.last_tick_checks,"overlap":overlap_actor(doors[0],actor),"overlap2":overlap_actor(doors[0],actor2) if is_instance_valid(actor2) else 0.}))
 var end=doors[0].get_debug_state()
 print("DOOR_UNIT ",JSON.stringify({"case":label,"idle_before":idle_before,"fake":fake,"clear_tick":clear_tick,"first_angle":first_angle_tick,"max_angle":max_angle,"min_angle":min_angle,"angle2":angle2,"max_step_deg":max_step,"overlap_m":overlaps,"overlap2_m":overlap2,"blocked_actor2":blocked_actor2,"opposing_clear_early":opposing_clear_early,"other_final":doors[1].get_debug_state() if doors.size()>1 else {},"blocked_ticks":blocked_ticks,"reopen_ticks":reopening,"blocked_actor":blocked_actor,"blocked_crate":blocked_crate,"max_query":max_query,"final":end,"accepted":actor.accepted,"calls":actor.calls,"actor":v(actor.position),"events":events}))
 stage.queue_free();await ticks(4)
func run():
 out=FileAccess.open(OS.get_environment("DOOR_SWEEP_OUT"),FileAccess.WRITE)
 for c in [["walk_plus",1.,1.52,false,"none"],["walk_minus",-1.,1.52,false,"none"],["run_plus",1.,3.2,false,"none"],["sprint_minus",-1.,6.2,false,"none"],["double",1.,1.52,true,"none"],["opening_blocker",1.,1.52,false,"opening"],["closing_blocker",1.,1.52,false,"closing"],["opposing_sprint",1.,6.2,false,"opposing"],["late_actor",1.,1.52,false,"late_actor"]]:await run_case(c[0],c[1],c[2],c[3],c[4])
 out.close();quit()
