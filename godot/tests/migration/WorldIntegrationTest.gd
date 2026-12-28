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
    check(h.world.get_stats().resident_cells==9,"resident 9 cells")
    check(is_instance_valid(h.session) and h.car is RigidBody3D,"actual RigidBody Sport")
    check(h.car.get_script().resource_path=="res://vehicles/unbound/core/VehicleController.gd","original controller intact")
    check(h.car.collision_layer==16 and h.car.road_mask==32,"dedicated vehicle/support layers")
    check(h.session.can_board(),"experimental real Sport seat enabled")
    check(h.car.wheels.size()==4 and h.car.wheels.all(func(w):return w.grounded and w.surface=="dry"),"four real wheel contacts")
    check(is_instance_valid(h.vehicle_audio) and is_instance_valid(h.tire_effects) and is_instance_valid(h.road_lights),"vehicle presentation modules")
    check(h.find_children("*","WorldEnvironment",true,false).size()==1,"one WorldEnvironment")
    check(h.find_children("*","DirectionalLight3D",true,false).size()==1,"one sun")
    check(h.presentation.state.fps==60 and not h.presentation.state.adaptive,"fixed 60 default / adaptive off")
    h.presentation.apply_settings({"time":1,"weather":2,"scale":.75,"density":2,"detail":1})
    await ticks(8)
    check(h.presentation.dark and h.presentation.wetness>0.6,"night and rain combined")
    check(h.car.road_wetness>0.6 and h.headlights,"wet tires and headlamps")
    check(is_equal_approx(h.get_viewport().scaling_3d_scale,.75),"render scale set")
    check(h.world.district.density==2 and h.world.district.detail==1,"actual world density/detail")
    h.controls._set_menu(true)
    check(paused and h.modal and h.session.modal,"single shared modal")
    h._open_graphics()
    check(h.graphics_panel.visible,"graphics overlay visible")
    h.graphics_panel._value("fps",30)
    check(Engine.max_fps==30 and Engine.physics_ticks_per_second==60,"FPS independent of physics")
    h.graphics_panel.close_menu()
    h.controls._set_menu(false)
    check(not paused and not h.modal and not h.session.modal,"resume hands and physics")
    h.controls._set_menu(true)
    h._open_graphics()
    h.controls._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
    h._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
    check(h.graphics_panel.visible and paused and h.modal,"focus loss keeps the user paused")
    h.controls.release_all()
    check(not h.graphics_panel.visible and not paused and not h.modal,"explicit reset releases overlay and pause")
    h.presentation.apply_settings({"time":0,"weather":0,"fps":60,"scale":1.0,"density":1,"detail":2})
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
