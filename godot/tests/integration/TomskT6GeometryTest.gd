extends SceneTree
# T6 exact fixtures: bitsets independently decoded from packed T3 polygons.
const Roaded=preload("res://game/world/TomskRoaded.gd")
const FIXTURES:=[
	{"center":Vector2(8809.62536682933,-2755.83558528495),"wet":"AAAAAAAAAAAAAAAAAAAAAAEBAQEBAAAAAAAAAAAAAAAAAAAAAQEBAQEBAAAAAAAAAAAAAAAAAAAAAQEBAQEBAAAAAAAAAAAAAAAAAAABAQEBAQEBAAAAAAAAAAAAAAAAAAABAQEBAQEBAAAAAAAAAAAAAAAAAAEBAQEBAQEBAAAAAAAAAAAAAAAAAAEBAQEBAQEBAAAAAAAAAAAAAAAAAQEBAQEBAQEBAAAAAAAAAAAAAAAAAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAQEBAQEBAQEBAQEBAAAAAAAAAAAAAQEBAQEBAQEBAQEBAAAAAAAAAAABAQEBAQEBAQEBAQEBAAAAAAAAAAABAQEBAQEBAQEBAQEBAAAAAAAAAAEBAQEBAQEBAQEBAQEBAAAAAAAAAAEBAQEBAQEBAQEBAQEBAAAAAAAAAQEBAQEBAQEBAQEBAQEBAAAAAAAAAQEBAQEBAQEBAQEBAQEB","old_false":"AQEBAQEBAQEBAQEBAQEBAQAAAAAAAQEBAQEBAQEBAQEBAQEBAAAAAAAAAQEBAQEBAQEBAQEBAQEBAAAAAAAAAQEBAQEBAQEBAQEBAQEAAAAAAAAAAQEBAQEBAQEBAQEBAQEAAAAAAAAAAQEBAQEBAQEBAQEBAQAAAAAAAAAAAQEBAQEBAQEBAQEBAQAAAAAAAAAAAQEBAQEBAQEBAQEBAAAAAAAAAAAAAQEBAQEBAQEBAQEBAAAAAAAAAAAAAQEBAQEBAQEBAQEAAAAAAAAAAAAAAQEBAQEBAQEBAQEAAAAAAAAAAAAAAQEBAQEBAQEBAQAAAAAAAAAAAAAAAQEBAQEBAQEBAQAAAAAAAAAAAAAAAQEBAQEBAQEBAAAAAAAAAAAAAAAAAQEBAQEBAQEBAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQAAAAAAAAAAAAAAAAAAAQEBAQEBAQAAAAAAAAAAAAAAAAAAAQEBAQEBAAAAAAAAAAAAAAAAAAAAAQEBAQEBAAAAAAAAAAAAAAAAAAAA","count_wet":215,"count_old_false":226},
	{"center":Vector2(-4439.49852194844,2009.63637248104),"wet":"AAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEBAAAAAAAAAAAAAAEBAQEBAQEBAQEB","old_false":"AAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAAAAQEBAQEBAQEAAAAAAAAAAAAAAAABAQEBAQEBAQEAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAAAAABAQEBAQEBAQAAAAAAAAAAAAAA","count_wet":220,"count_old_false":169}
]
var checks:=0
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func cast_ray(w:Node3D,p:Vector3)->Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(p.x,310,p.z),Vector3(p.x,-30,p.z),32))
func run()->void:
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	await ticks(55)
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"))
	await ticks(110)
	var t:Roaded=w.tomsk as Roaded
	check(t!=null and w.map_index==3 and t.roads.stats().ready,"actual World uses normal roaded Tomsk")
	if t==null:quit(1);return
	check(w.player.grounded and w.car.wheels.all(func(q):return q.grounded),"normal dry spawn remains physical")
	w.set_physics_process(false)
	var wet_wrong:=0;var old_false_count:=0;var old_false_bad:=0;var submerged_guard_bad:=0
	for f:Dictionary in FIXTURES:
		var center:Vector2=f.center;var p:=Vector3(center.x,0,center.y)
		var ref:=Marshalls.base64_to_raw(str(f.wet))
		var former:=Marshalls.base64_to_raw(str(f.old_false))
		t.prepare_focus(p,p);await ticks(3)
		var index:=0;var actual_wet:=0;var former_n:=0
		for j in range(-10,11):
			for i in range(-10,11):
				var q:=p+Vector3(i*.002,0,j*.002)
				var expected:=ref[index]!=0;var was_false:=former[index]!=0
				var wet:=t.water_contains(q)
				if wet:actual_wet+=1
				if wet!=expected:wet_wrong+=1
				var h:=cast_ray(w,q)
				if was_false:
					former_n+=1;old_false_count+=1
					if h.is_empty() or t.unsafe_position(Vector3(q.x,float(h.position.y),q.z)):
						old_false_bad+=1
				elif wet:
					var level:=t.water_height_at(q)
					if not is_nan(level) and (h.is_empty() or float(h.position.y)<level-.02):
						if not t.unsafe_position(Vector3(q.x,level-.10,q.z)):
							submerged_guard_bad+=1
				index+=1
		print("T6_WET_FIXTURE wet=",actual_wet," expected=",f.count_wet," prior_false=",former_n)
		check(actual_wet==int(f.count_wet) and former_n==int(f.count_old_false),"independent exact wet classification complete microgrid")
	print("T6_WET_WRONG ",wet_wrong," old_false_bad=",old_false_bad)
	check(wet_wrong==0 and old_false_count==395 and old_false_bad==0,"all 882 exact wet classifications and 395 formerly false-water dry locations corrected")
	check(submerged_guard_bad==0,"actual wet immersion guard still rejects unsupported submerged actors")
	var target:=Vector3(-816.864238260431,0,7853.0344395)
	t.prepare_focus(target,target);await ticks(3)
	var misses:=0;var max_err:=0.0
	for i in range(-20,21):
		for j in range(-20,21):
			var q:=target+Vector3(i*.0005,0,j*.0005);var h:=cast_ray(w,q)
			if h.is_empty():misses+=1
			else:
				var hh:=t.solid_height_at(q)
				if is_nan(hh):misses+=1
				else:max_err=maxf(max_err,absf(float(h.position.y)-hh))
	print("T6_SEAM_MICRO probes=1681 misses=",misses," max_y_error=",max_err)
	check(misses==0 and max_err<.003,"actual World full/clipped micro-seam: no missed layer32 support")
	var bridge:=Vector3(-1845,0,-1128)
	t.prepare_focus(bridge,bridge);await ticks(3)
	var bh:=cast_ray(w,bridge);var by:=t.bridge_height_at(bridge);var wh:=t.water_height_at(bridge)
	check(not bh.is_empty() and not is_nan(by) and not is_nan(wh) and by>wh+.85 and absf(float(bh.position.y)-by)<.035 and not t.unsafe_position(Vector3(bridge.x,by+.15,bridge.z)) and t.unsafe_position(Vector3(bridge.x,wh-.10,bridge.z)),"provisional deck preserves raised support and separate wet guard")
	w.set_physics_process(true);w.reset();await ticks(100)
	check(w.player.grounded and w.car.wheels.all(func(q):return q.grounded),"post-probe World reset restores safe dry actual actors")
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 35:OS.delay_msec(8);await process_frame
	print("TOMSK_T6_GEOMETRY checks=",checks," failures=",failures)
	quit(failures)
