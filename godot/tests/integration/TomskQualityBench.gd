extends SceneTree
## Deterministic CPU microbenchmark; no GPU or Android claims. Compare same
## points and query sequence before/after the T3 structural quality revision.
const Island=preload("res://game/world/TomskIsland.gd")
func _initialize()->void:run.call_deferred()
func stats(samples:PackedFloat64Array)->Dictionary:
	samples.sort()
	return {"count":samples.size(),"mean_us":sumv(samples)/samples.size(),
		"p50_us":samples[int(samples.size()*0.5)],"p95_us":samples[mini(samples.size()-1,int(samples.size()*0.95))],
		"max_us":samples[-1]}
func sumv(a:PackedFloat64Array)->float:
	var total:=0.0
	for v in a:total+=v
	return total
func run()->void:
	var init0:=Time.get_ticks_usec()
	var t:=Island.new()
	var init_us:=Time.get_ticks_usec()-init0
	var route:=PackedVector3Array()
	var base:=Vector3(-5357.2,0,39.0)
	var n:=Vector3(-0.886,0,0.464).normalized();var tangent:=Vector3(-n.z,0,n.x)
	for i in 200:
		var p:=base+n*(65.0+sin(i*0.02)*8.0)+tangent*(i*0.35-35.0)
		p.y=t.height_at(p)+0.4;route.append(p)
	var inland:=PackedVector3Array()
	for i in 160:
		var p:=Vector3(-3280,12.0,-2533.0+float(i)*0.4-32.0)
		inland.append(p)
	var cold:=PackedVector3Array()
	for i in range(0,t._coast.size()-2,maxi(3,int(t._coast.size()/120/3)*3)):
		cold.append((t._coast[i]+t._coast[i+1]+t._coast[i+2])/3.0)
	var result:={"init_us":init_us,"memory_static_bytes":int(Performance.get_monitor(Performance.MEMORY_STATIC))}
	var sum:=0.0
	for category in ["coast_route","water_route","cold_coast"]:
		var pts:PackedVector3Array=route if category=="coast_route" else (inland if category=="water_route" else cold)
		var timings:=PackedFloat64Array()
		# Normal per-tick use: unsafe check + reference + height for diagnostics.
		for rep in (3 if category!="cold_coast" else 1):
			for p in pts:
				var now:=Time.get_ticks_usec()
				var unsafe:=t.unsafe_position(p)
				var h:=t.fall_reference(p)
				var datum:=t.height_at(p)
				if not is_nan(h):sum+=h
				# Keep exact query return in checksum; NAN means no dry support.
				if not is_nan(datum) and not unsafe:sum+=datum*0.001
				timings.append(float(Time.get_ticks_usec()-now))
		result[category]=stats(timings)
	root.add_child(t)
	await physics_frame
	var stream:=PackedFloat64Array()
	var route2:=[Vector3.ZERO,Vector3(-3280,0,-2533),Vector3(-3300,0,-1800),Vector3(-5357,0,39),Vector3(-5420,0,80),Vector3(-4800,0,1120),Vector3(-4000,0,3200),Vector3(5400,0,8800),Vector3(1931,0,956),Vector3.ZERO]
	for p:Vector3 in route2:
		var start:=Time.get_ticks_usec()
		t.prepare_focus(p,p)
		stream.append(float(Time.get_ticks_usec()-start))
		await physics_frame
	result["stream_focus"]=stats(stream)
	# Repeated adjacent crossings near the dense Tom bank, without a teleport
	# across the map. This isolates the cost of evicting/recreating the same hulls.
	var edge:=Island.corner(Vector2i(14,17)).x
	var fixed:=Vector3(edge-2.0,0,-2200.0)
	t.prepare_focus(fixed,fixed);await physics_frame
	var jitter:=PackedFloat64Array()
	for i in 16:
		var p:=Vector3(edge+(2.0 if i%2==0 else -2.0),0,-2200.0)
		var start:=Time.get_ticks_usec()
		t.prepare_focus(p,p)
		jitter.append(float(Time.get_ticks_usec()-start))
		await physics_frame
	result["stream_adjacent"]=stats(jitter)
	result["memory_static_after_bytes"]=int(Performance.get_monitor(Performance.MEMORY_STATIC))
	result["checksum"]=sum
	print("QUALITY_BENCH ",JSON.stringify(result))
	t.queue_free()
	for i in 8:await process_frame
	quit()

