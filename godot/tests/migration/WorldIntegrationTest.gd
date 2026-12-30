extends SceneTree
var checks := 0
var failures := 0
var h:Node3D
func _initialize()->void:
    run.call_deferred()
func check(ok:bool,label:String)->void:
    checks+=1
    print(("PASS " if ok else "FAIL ")+label)
    if not ok:failures+=1
func ticks(n:int)->void:
    for i in n:await physics_frame
func run()->void:
    h=load("res://game/World.tscn").instantiate()
    root.add_child(h)
    await ticks(100)
    check(is_instance_valid(h.player) and h.player.grounded,"player grounded")
    check(h.player.rig.get_rig_report().bones==55,"55-joint actor")
    check(h.city.get_stats().resident_cells==9,"resident 9 cells")
    check(is_instance_valid(h.session) and h.car is RigidBody3D,"actual RigidBody Sport")
    check(h.car.get_script().resource_path=="res://vehicles/unbound/core/VehicleController.gd","original controller intact")
    check(h.car.collision_layer==16 and h.car.road_mask==32,"dedicated vehicle/support layers")
    for model in ["Hatch", "Offroad"]:
        check(h.parking.cars[model].body.water_map == h.city.district.water_map and h.car.water_map == h.city.district.water_map, model+" uses the city water map")
    check(h.session.can_board(),"experimental real Sport seat enabled")
    check(h.car.wheels.size()==4 and h.car.wheels.all(func(w):return w.grounded and w.surface=="dry"),"four real wheel contacts")
    check(is_instance_valid(h.vehicle_audio) and is_instance_valid(h.tire_effects) and is_instance_valid(h.road_lights),"vehicle presentation modules")
    check(h.find_children("*","WorldEnvironment",true,false).size()==1,"one WorldEnvironment")
    check(h.find_children("*","DirectionalLight3D",true,false).size()==1,"one sun")
    check(Engine.physics_ticks_per_second==60 and not h.menu.state.adaptive,"fixed 60 default / adaptive off")
    h.menu.state.merge({"night":1,"weather":2,"scale":2,"city_density":2,"city_detail":1},true)
    h.menu._apply()
    await ticks(8)
    check(h.presentation.dark and h.presentation.wetness>0.6,"night and rain combined")
    check(h.car.road_wetness>0.6 and h.headlights,"wet tires and headlamps")
    check(is_equal_approx(h.get_viewport().scaling_3d_scale,.85),"render scale set")
    check(h.city.district.density==2 and h.city.district.detail==1,"actual world density/detail")
    h.menu.open()
    check(paused and h.modal and h.session.modal,"single shared modal")
    check(h.menu.visible,"graphics overlay visible")
    h.menu._change(0,"fps")
    check(Engine.max_fps==30 and Engine.physics_ticks_per_second==60,"FPS independent of physics")
    h.menu._cancel()
    check(not paused and not h.modal and not h.session.modal,"resume hands and physics")
    h.menu.open()
    h.controls._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
    h.menu._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
    check(h.menu.visible and paused and h.modal,"focus loss keeps the user paused")
    h.menu._cancel()
    check(not h.menu.visible and not paused and not h.modal,"explicit reset releases overlay and pause")
    h.menu.state.merge({"night":0,"weather":0,"fps":2,"scale":3,"city_density":1,"city_detail":2},true)
    h.menu._apply()
    await ticks(10)
    check(not h.presentation.dark and h.car.road_wetness==0.0,"restore dry day")
    check(h.session.state=="foot" and not h.session.car.is_occupied(),"player owns input / no spontaneous driving")
    check(h.session.car.get_speed_mps()<.2,"parked body stable")
    print("WORLD INTEGRATION ",checks-failures,"/",checks)
    h.vehicle_audio.bind_vehicle(null)
    h.queue_free()
    var until := Time.get_ticks_msec()+350
    while Time.get_ticks_msec()<until:
        OS.delay_msec(8)
        await process_frame
    quit(1 if failures>0 else 0)
