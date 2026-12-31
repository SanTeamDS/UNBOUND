extends SceneTree
## Quality checks in addition to TomskFlatTest. QA-only flat map uses the same
## smoothed outline, stream topology and actual production World switch.
const Terrain=preload("res://game/world/TomskFlat.gd")
var failures:=0
var checks:=0
func _initialize() -> void: run.call_deferred()
func ticks(n: int) -> void:
	for i in n: await physics_frame
func check(ok: bool, label: String) -> void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok: failures+=1
func v3(p:Vector2) -> Vector3:return Vector3(p.x,0,p.y)
func ray(w: Node3D,p:Vector3,mask:int=32) -> Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(p.x,300,p.z),Vector3(p.x,-20,p.z),mask))
func run() -> void:
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	await ticks(55)
	var original_far:float=w.camera.far
	w.select_map(3,true);await ticks(85)
	var flat:Terrain=w.tomsk
	check(flat!=null and flat.flat_preview,"T1 is actual World flat mode")
	if not flat:quit(1);return
	check(flat.heights.size()==1281*1377 and flat.height_at(Vector3.ZERO)==0.0,"dense metric grid, T1 is exactly level")
	check(w.player.grounded and w.car.wheels.all(func(a):return a.grounded),"flat spawn supported")
	check(w.camera.far>original_far and not w.presentation.sky.get_shader_parameter("use_ridges"),"Tomsk extends view and does not invent mountain skyline")
	w.set_physics_process(false)
	var pairs:PackedVector2Array=Terrain.BOUNDARY.probes
	for i in range(0,pairs.size(),2):
		var inside:=v3(pairs[i]);var outside:=v3(pairs[i+1])
		flat.prepare_focus(inside,inside);await ticks(2)
		var good:=true
		for mask in [1,32]:
			var h:=ray(w,inside,mask)
			good=good and h.get("collider")==flat and absf(float(h.get("position",Vector3.INF).y))<0.035
			good=good and ray(w,outside,mask).is_empty()
		check(good,"T1 physical smoothed edge pair %d"%i)
	w.set_physics_process(true)
	w.select_map(1);await ticks(60)
	check(w.tomsk==null and w.camera.far==original_far and w.presentation.sky.get_shader_parameter("use_ridges"),"map unload restores camera and city skyline")
	w.select_map(3,false,true);await ticks(85)
	var t:Terrain=w.tomsk
	check(t!=null and not t.flat_preview and t.height_at(Vector3.ZERO)>0.0,"explicit historical QA switch is measured T2")
	if not t:quit(1);return
	w.set_physics_process(false)
	var good:=true
	var max_err:=0.0
	var max_gap:=0.0
	# Both sides and exact position of sector boundaries, in the valley, central
	# district, and at the narrow southern peninsula. Test physical rays, not only math.
	for initial in [Vector3(2800,0,500),Vector3(2368,0,1509),Vector3(1000,0,-1000),Vector3(5400,0,8800),Vector3(-3308,0,-1783)]:
		var cell:=Terrain.tile_at(initial)
		var c:=Terrain.corner(cell)
		t.prepare_focus(initial,initial);await ticks(3)
		for axis in 2:
			var center:=Vector3(c.x+220.0,0,c.y+220.0)
			if axis==0:center.x=c.x
			else:center.z=c.y
			var ab:=Vector3(0.002,0,0) if axis==0 else Vector3(0,0,0.002)
			if Terrain.outside(center) or Terrain.outside(center-ab) or Terrain.outside(center+ab):continue
			max_gap=maxf(max_gap,absf(t.height_at(center-ab)-t.height_at(center+ab)))
			for p in [center-ab,center,center+ab,center-ab*60.0,center+ab*60.0]:
				var hit:=ray(w,p)
				good=good and hit.get("collider")==t
				if hit.is_empty():good=false;continue
				max_err=maxf(max_err,absf(float(hit.position.y)-t.height_at(p)))
	check(good and max_err<0.035 and max_gap<0.008,"physical seams and exact interpolation: error %.4f m, gap %.4f m"%[max_err,max_gap])
	# This is the real 129.6 m cross-section at z=8800, not a painted bridge.
	var neck:=Vector3(5400,0,8800)
	t.prepare_focus(neck,neck);await ticks(3)
	check(not Terrain.outside(neck) and Terrain.outside(neck-Vector3(70,0,0)) and Terrain.outside(neck+Vector3(70,0,0)) and ray(w,neck).get("collider")==t and ray(w,neck+Vector3(70,0,0)).is_empty(),"south neck retains real connected physical land")
	w.set_physics_process(true)
	w.reset();await ticks(80)
	check(w.player.grounded and w.car.wheels.all(func(a):return a.grounded),"T2 safe spawn after all perimeter probes")
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 40:OS.delay_msec(9);await process_frame
	print("TOMSK_REFINEMENT checks=",checks," failures=",failures)
	quit(failures)

