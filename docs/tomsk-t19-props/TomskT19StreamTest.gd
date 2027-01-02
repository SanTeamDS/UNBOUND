extends SceneTree
const T11=preload("res://game/world/tomsk/t11/TomskT11Infrastructure.gd")
const LIB=preload("res://game/world/tomsk/t19/TomskT19Props.gd")
var err:=0
func _initialize()->void:call_deferred("go")
func check(v:bool,msg:String)->void:
	if not v:err+=1;printerr("FAIL: ",msg)
func go()->void:
	var layer:=T11.new();root.add_child(layer);layer.set_process(false)
	var flags:=OS.get_cmdline_user_args();var enabled:=flags.has("--tomsk-t19-props")
	check(layer.enabled and layer.errors==0,"T11 data loads")
	var views:=[Vector3(-2058.327,56.338,935.495),Vector3(-2309.1127,65.3435,2132.4637),Vector3(-2309.1127,65.3435,1832.4637),Vector3(1280,94,-3770)]
	var sample:=[]
	for p in views:
		layer.prepare_focus(p,p);while not layer.queue.is_empty():layer._process(.016)
		var count:=0;var near:=0;var far:=0
		for k:String in layer.active:
			for n:Node in layer.active[k].get_children():
				if n is MultiMeshInstance3D:
					count+=n.multimesh.instance_count
					if enabled:
						var is_far:=layer.cell_distance(k,p)>=175.
						check(n.multimesh.mesh==LIB.mesh(str(n.name),is_far),"LOD changed for "+str(n.name))
						if is_far:far+=n.multimesh.instance_count
						else:near+=n.multimesh.instance_count
				check(not n is CollisionObject3D,"visual only")
		check(layer.stats().lights==0,"night unchanged/off")
		sample.append({"instances":count,"near":near,"far":far,"active":layer.active.size()})
	layer.prepare_focus(Vector3(99999.,0.,99999.),Vector3(99999.,0.,99999.));check(layer.active.is_empty(),"unload")
	var f:=FileAccess.open("res://stream-"+("on" if enabled else "off")+".json",FileAccess.WRITE);f.store_string(JSON.stringify({"views":sample,"errors":err},"  "))
	print("T19 T11 actual streamed anchors on=",enabled," views=",sample.size()," errors=",err);quit(1 if err else 0)
