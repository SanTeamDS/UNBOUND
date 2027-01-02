extends SceneTree
var errors := []
func ck(ok:bool,msg:String)->void:
    if not ok: errors.append(msg); printerr(msg)
func _initialize()->void:
    call_deferred("_go")
func _go()->void:
    var script = load("res://game/world/tomsk/TomskT13Pedestrians.gd")
    if not script or not script.can_instantiate():printerr("T13: runtime load failed");quit(2);return
    var layer:Node3D=script.new();root.add_child(layer);layer.set_process(false)
    var idx:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT13People.index.json"))
    var allkeys:Array=idx["cells"].keys();allkeys.sort()
    var checked:=0;var total_samples:=0;var rises:=0;var turns:=0;var peak:=0;var moves:=0
    var sample_first:Dictionary={}
    for i in allkeys.size():
        var k:String=allkeys[i];var rs:Array=layer._cell_rows(k)
        ck(rs.size()==int(idx["cells"][k][2]),"cell payload size")
        for r in rs:
            checked+=1
            if (checked%67)!=0 and checked>1:continue
            if sample_first.is_empty():sample_first=r
            var previous:Dictionary={};var length:float=r["len"];var period:=2.0*(length/float(r["speed"])+1.6)
            for frame in 401:
                var t:=period*float(frame)/400.;var sample:Dictionary=layer.sample_at(r,t);total_samples+=1
                ck(sample["pos"].is_finite(),"non-finite sample")
                var same:Dictionary=layer.sample_at(r,t+period)
                ck(sample["pos"].distance_to(same["pos"])<.003,"period drift")
                if not previous.is_empty():
                    var d:float=sample["pos"].distance_to(previous["pos"])
                    ck(d<2.1*period/400.+.006,"jump")
                    if d>.001:moves+=1
                    if absf(sample["pos"].y-previous["pos"].y)>.006:rises+=1
                    if absf(wrapf(sample["yaw"]-previous["yaw"],-PI,PI))>.015:turns+=1
                previous=sample
        layer.cells.erase(k)
    layer.sim_seconds=5.75
    var r:Dictionary=sample_first
    var p:Vector3=layer.sample_at(r,5.75)["pos"];layer.prepare_focus(p,Vector3(10,500,700));peak=maxi(peak,layer.active.size())
    ck(layer.active.has(int(r["id"])),"focus at actual walker activates it")
    var n:Node3D=layer.active[int(r["id"])]["node"];var seated:=n.position
    ck(n.get_child_count()>4 and n.find_children("*","MeshInstance3D",true,false).size()==9,"visible humanoid pieces")
    var snapshots:Dictionary={}
    for id in layer.active:snapshots[id]=layer.active[id]["node"].position
    layer.prepare_focus(Vector3(40000,0,40000),p);ck(layer.active.size()==0,"remote activity leaked")
    layer.prepare_focus(p,p);ck(layer.active.size()==snapshots.size(),"teleport rebuild count")
    for id in snapshots:
        ck(layer.active.has(id) and layer.active[id]["node"].position.distance_to(snapshots[id])<.001,"phase changed after streaming")
    layer._process(0.5);ck(layer.cells.size()<=9 and layer.active.size()<=layer.ACTIVE_LIMIT,"streaming cap")
    ck(layer.find_children("*","CollisionObject3D",true,false).is_empty(),"physics mutation")
    ck(layer.find_children("*","VehicleBody3D",true,false).is_empty(),"traffic")
    ck(checked==int(idx["count"]) and moves>300 and turns>3,"no usable set")
    print("T13_SMOKE "+JSON.stringify({"ok":errors.is_empty(),"corridors_loaded":checked,"sampled_positions":total_samples,"moving_sample_pairs":moves,"height_changes":rises,"turn_pairs":turns,"peak_at_sample":peak,"errors":errors}))
    layer.free();quit(0 if errors.is_empty() else 1)
