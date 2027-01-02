extends SceneTree
var fails:=0
func check(ok:bool,what:String)->void:
	if not ok:fails+=1;printerr("FAIL: ",what)
func _initialize()->void:start.call_deferred()
func start()->void:
	var script:Script=load("res://game/world/tomsk/TomskT18Yards.gd")
	if script==null or not script.can_instantiate():printerr("INVALID SCRIPT");quit(2);return
	var layer:Node3D=script.new();root.add_child(layer);await process_frame
	if not OS.get_cmdline_user_args().has("--tomsk-t18-yards"):
		check(not layer.enabled and layer.get_child_count()==0 and layer.pack==null,"off leaves no data and meshes")
		print("T18_YARDS_QA off failures=",fails);quit(fails);return
	check(layer.enabled and layer.cells.size()>0,"index + flag")
	var seen:Dictionary={};var sum_tris:=0
	for tag:String in layer.cells:
		var s:=tag.split(":");var pt:=Vector3(float(s[0])*256.+128.,0.,float(s[1])*256.+128.)
		layer.prepare_focus(pt,pt)
		while not layer.pending.is_empty():layer._process(0.)
		check(layer.active.has(tag),"fixture streamed: "+tag)
		for k:String in layer.active:
			if seen.has(k):continue
			seen[k]=true;var inst:MeshInstance3D=layer.active[k]
			check(inst.get_child_count()==0 and inst.mesh.get_surface_count()>0,"visual-only mesh")
			sum_tris+=int(inst.get_meta("triangles"))
			for j in inst.mesh.get_surface_count():
				var arr:=inst.mesh.surface_get_arrays(j);var pos:PackedVector3Array=arr[Mesh.ARRAY_VERTEX];var norm:PackedVector3Array=arr[Mesh.ARRAY_NORMAL]
				check(pos.size()>0 and pos.size()%3==0 and norm.size()==pos.size(),"mesh schema")
				for idx in range(0,pos.size(),37):
					check(pos[idx].is_finite() and norm[idx].is_finite() and norm[idx].length()>.9,"finite vertex and normal")
	layer.prepare_focus(Vector3(200000,0,200000),Vector3(200000,0,200000))
	check(layer.active.is_empty() and layer.get_child_count()==0 and layer.errors==0 and layer.triangles_live==0,"unload")
	var expected:=0
	for tag:String in layer.cells:
		for mat:String in layer.cells[tag]:expected+=int(layer.cells[tag][mat][3])
	check(seen.size()==layer.cells.size() and sum_tris==expected,"all cells/triangles through actual entry point")
	print("T18_YARDS_QA on cells=",seen.size()," triangles=",sum_tris," failures=",fails)
	layer.free();quit(fails)

