extends SceneTree
var h
var checks:=0
var failures:=0
func _initialize():go.call_deferred()
func ticks(n:int):
 for i in n:await physics_frame
func check(ok:bool,label:String):
 checks+=1;failures+=int(not ok);print("PASS " if ok else "FAIL ",label)
func go():
 h=load("res://game/World.tscn").instantiate()
 root.add_child(h)
 await ticks(180)
 for a in h.session.vehicles:
  check(a.body.sleeping,a.body.name+" asleep")
 var a=h.parking.cars["Hatch"]
 var start:Vector3=a.body.global_position
 var prop:=RigidBody3D.new();prop.mass=300.;prop.collision_layer=8;prop.collision_mask=17
 var c:=CollisionShape3D.new();c.shape=BoxShape3D.new();c.shape.size=Vector3(.65,.65,.65)
 prop.add_child(c);prop.max_contacts_reported=8;prop.contact_monitor=true
 h.add_child(prop)
 prop.global_position=start+Vector3(-1.62,.65,0.)
 prop.linear_velocity=Vector3.RIGHT*6.
 var hit:=false
 var awake:=false
 for i in 150:
  await physics_frame
  hit=hit or a.body in prop.get_colliding_bodies()
  awake=awake or not a.body.sleeping
  if hit and awake and a.body.global_position.distance_to(start)>.03:break
 check(hit,"real third-party rigidbody contacted parked Hatch")
 check(awake and a.body.global_position.distance_to(start)>.03,"sleeping body wakes and physically moves")
 prop.free()
 await ticks(240)
 check(a.body.sleeping,"body returns to sleep when real four-wheel support settled")
 print("Wake checks ",checks-failures,"/",checks)
 h.vehicle_audio.bind_vehicle(null);h.queue_free()
 await process_frame
 quit(failures)
