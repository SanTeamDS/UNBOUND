extends SceneTree
const SCRIPT=preload("res://game/world/tomsk/t11/TomskT11Infrastructure.gd")
var layer: Node3D
var err:=0
func _initialize()->void:
	call_deferred("go")
func check(v:bool,msg:String)->void:
	if not v:err+=1;printerr("FAIL: "+msg)
func count_visual(n:Node)->int:
	var count:=0
	for child in n.get_children():
		check(not child is CollisionObject3D and not child is CollisionShape3D,"visual only")
		if child is MeshInstance3D:
			check(child.mesh.get_surface_count()>0,"paint mesh nonempty");count+=1
		elif child is MultiMeshInstance3D:
			check(child.multimesh.mesh.get_surface_count()>0 and child.multimesh.instance_count>0,"batch nonempty");count+=child.multimesh.instance_count
		count+=count_visual(child)
	return count
func go()->void:
	layer=SCRIPT.new();root.add_child(layer);layer.set_process(false)
	var flags:=OS.get_cmdline_user_args()
	if not flags.has("--tomsk-t11-infrastructure"):
		check(not layer.enabled and layer.get_child_count()==0,"default off");print("T11 default off: ",err);quit(1 if err else 0);return
	check(layer.enabled and layer.errors==0 and layer.cells.size()>0,"dataset loaded")
	if layer.cells.is_empty():quit(1);return
	var loc:Dictionary={}
	for k:String in layer.cells:
		for r:Array in layer.cells[k]:
			if not loc.has(r[1]):loc[r[1]]=Vector3(r[2],r[3],r[4])
	for typ:String in ["give_way","stop","signal","bus_shelter","stop_marker","zebra","zebra_bicolour","t9_light_socket"]:check(loc.has(typ),"fixture "+typ)
	var mx:=0
	for kind in loc:
		var v:Vector3=loc[kind];layer.prepare_focus(v,v)
		while not layer.queue.is_empty():layer._process(0.016)
		layer._process(.016);mx=maxi(mx,count_visual(layer));check(layer.active.size()<=40,"bounded local tiles");check(layer.night_pool.size()<=6,"no duplicate lamp fixtures/light cap")
		if kind=="t9_light_socket":check(layer.night_pool.any(func(l:OmniLight3D)->bool:return l.visible),"night sockets active")
	layer.set_night(false);layer._process(.016);check(layer.night_pool.all(func(l:OmniLight3D)->bool:return not l.visible),"night lighting off")
	layer.prepare_focus(Vector3(99999,0,99999),Vector3(99999,0,99999));layer._process(.016);check(layer.active.is_empty(),"old cells unloaded")
	check(mx>0,"prefab/markings visible instances");print("T11 Godot full geometry smoke: types=",loc.size()," peak sample instances=",mx," errors=",err);quit(1 if err else 0)
