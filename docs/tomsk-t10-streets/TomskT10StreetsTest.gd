extends SceneTree
# Boot the real configured menu, load World via its own start action, select Tomsk
# via its own map menu. Independent profile in tools/tomsk_t10_streets_test.ps1.
var errors:Array=[]
var checks:=0
func check(ok:bool,msg:String)->void:
	checks+=1
	if not ok:errors.append(msg);printerr("FAIL: ",msg)
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func output()->void:
	var report:={"checks":checks,"errors":errors,"route":"main_scene/MainMenu._start → World.open_maps/radial.choose(Tomsk) → TomskRoaded.prepare_focus"}
	var out:=FileAccess.open("user://t10-streets-runtime.json",FileAccess.WRITE);out.store_string(JSON.stringify(report,"  "));out.close()
	print("T10_STREETS ",JSON.stringify(report));quit(0 if errors.is_empty() else 1)
func run()->void:
	var menu: Node=load("res://game/ui/shell/MainMenu.tscn").instantiate();root.add_child(menu);current_scene=menu
	await ticks(3);menu.call("_start",false)
	var world:Node
	for i in 1900:
		await process_frame
		if is_instance_valid(current_scene) and current_scene.has_method("open_maps"):world=current_scene;break
	check(world!=null,"real main menu starts World")
	if world==null:output();return
	await ticks(12);world.open_maps();world.radial.choose(world.MAPS.find("Томск"));await ticks(30)
	var t:Node=world.tomsk
	check(t!=null and int(world.map_index)==3,"real radial selected Tomsk")
	if t==null:output();return
	var layer:Node=t.get_node_or_null("TomskT10Streets")
	check(layer!=null,"isolated TomskRoaded attaches T10")
	if layer==null:output();return
	world.set_physics_process(false);world.set_process(false);world.player.set_physics_process(false);world.player.set_process(false);world.car.freeze=true
	check(layer.index.size()>0,"nonempty runtime pack")
	for s:int in layer.index:
		var x:float=layer.origin.x+float(s%40)*500.+250.
		@warning_ignore("integer_division")
		var z:float=layer.origin.y+float(s/40)*500.+250.
		var focus:=Vector3(x,0.,z)
		t.prepare_focus(focus,focus)
		for frame in 15:
			if layer.pending.is_empty():break
			await process_frame
		check(layer.active.has(s),"sector %d loaded"%s)
		if layer.active.has(s):
			var mesh:Mesh=layer.active[s].mesh
			check(mesh!=null and mesh.get_surface_count()==layer.index[s].size(),"sector %d layer counts"%s)
			for i in mesh.get_surface_count():
				var arr:=mesh.surface_get_arrays(i)
				check(arr[Mesh.ARRAY_VERTEX].size()>0 and arr[Mesh.ARRAY_NORMAL].size()==arr[Mesh.ARRAY_VERTEX].size(),"sector %d nonempty geometry"%s)
	check(layer.find_children("*","CollisionObject3D",true,false).is_empty() and layer.find_children("*","CollisionShape3D",true,false).is_empty(),"visual only/no shapes")
	layer.prepare_focus(Vector3(100000.,0.,100000.),Vector3(100000.,0.,100000.))
	check(layer.active.is_empty() and layer.pending.is_empty(),"unload outside city")
	check(int(layer.stats().errors)==0,"archive and surface decode clean")
	world.vehicle_audio.bind_vehicle(null);world.queue_free()
	for i in 20:
		OS.delay_msec(8);await process_frame
	output()

