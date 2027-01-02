extends SceneTree
# Exhaustive A/B mesh invariant check from the same immutable pack.
var fail:=0
func check(ok:bool,msg:String)->void:
	if not ok:
		fail+=1
		if fail<20:printerr("FAIL ",msg)
func _initialize()->void:run.call_deferred()
func run()->void:
	var old:Node3D=load("res://game/world/tomsk/TomskT18YardsBefore.gd").new()
	var fixed:Node3D=load("res://game/world/tomsk/TomskT18YardsAfter.gd").new()
	root.add_child(old);root.add_child(fixed);await process_frame
	var ground:=0;var walls:=0
	for tag:String in old.cells:
		old._install_tile(tag);fixed._install_tile(tag)
		check(old.active.has(tag) and fixed.active.has(tag),tag+" loaded")
		if not old.active.has(tag) or not fixed.active.has(tag):continue
		var m0:Mesh=old.active[tag].mesh;var m1:Mesh=fixed.active[tag].mesh
		check(m0.get_surface_count()==m1.get_surface_count(),tag+" surface count")
		var keys:Array=old.cells[tag].keys()
		for si in range(m0.get_surface_count()):
			var kind:String=keys[si];var a:Array=m0.surface_get_arrays(si);var b:Array=m1.surface_get_arrays(si)
			var va:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var vb:PackedVector3Array=b[Mesh.ARRAY_VERTEX]
			var na:PackedVector3Array=a[Mesh.ARRAY_NORMAL];var nb:PackedVector3Array=b[Mesh.ARRAY_NORMAL]
			check(va.size()==vb.size() and na.size()==nb.size(),tag+" positions "+kind)
			if kind.begins_with("wall_") or kind=="gatepost":
				check(va==vb and na==nb,tag+" untouched wall vertices/normals "+kind);walls+=va.size()/3
			else:
				for i in range(0,va.size(),3):
					var old_y:float=(va[i+1]-va[i]).cross(va[i+2]-va[i]).y
					var new_y:float=(vb[i+1]-vb[i]).cross(vb[i+2]-vb[i]).y
					check(va[i]==vb[i] and va[i+1]==vb[i+2] and va[i+2]==vb[i+1],tag+" only reordering "+kind)
					check(old_y>0. and new_y<0. and nb[i].y>0.,tag+" front + upward normal "+kind)
					check(na[i]==nb[i] and na[i+1]==nb[i+1] and na[i+2]==nb[i+2],tag+" stored normal unchanged "+kind)
					ground+=1
		old.prepare_focus(Vector3(200000,0,200000),Vector3(200000,0,200000))
		fixed.prepare_focus(Vector3(200001,0,200001),Vector3(200001,0,200001))
		# Explicit release: prepare_focus may coalesce identical far-away focus in later iterations.
		for layer in [old,fixed]:
			if layer.active.has(tag):
				var inst:Node=layer.active[tag];layer.remove_child(inst);inst.free();layer.active.erase(tag)
	check(old.errors==0 and fixed.errors==0,"decode complete")
	print("T18_WINDING_QA ground=",ground," walls=",walls," cells=",old.cells.size()," failures=",fail)
	old.free();fixed.free();quit(fail)
