extends SceneTree
func _initialize()->void:
    run.call_deferred()
func run()->void:
    change_scene_to_file("res://game/World.tscn")
    for i in 12:await process_frame
    var city=current_scene
    if city==null or city.scene_file_path!="res://game/World.tscn":
        quit(1);return
    city.controls._set_menu(true)
    city.controls._modal_press(city.controls.modal_rects["lab"].get_center())
    for i in 12:await process_frame
    var bridge=current_scene
    if bridge==null or bridge.scene_file_path!="res://game/LabBridge.tscn" or paused:
        print("FAIL city to lab");quit(2);return
    var lab=bridge.get_node("DrivingLab")
    var button=bridge.find_child("CityReturn",true,false)
    if not is_instance_valid(lab.car) or not is_instance_valid(button):
        quit(3);return
    var e=InputEventScreenTouch.new()
    e.index=7;e.position=button.get_global_rect().get_center();e.pressed=true
    root.push_input(e,true)
    for i in 12:await process_frame
    var city2=current_scene
    var ok:bool=city2!=null and city2.scene_file_path=="res://game/World.tscn" and not paused
    print("MIGRATION lab roundtrip ",ok)
    quit(0 if ok else 4)
