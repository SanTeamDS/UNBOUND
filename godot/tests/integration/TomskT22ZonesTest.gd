extends SceneTree
# Opens the actual user World / map selector in headless mode. No visual or physics modifications.
var w:Node3D
func _initialize()->void:_go.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func _go()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
	var items:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
	if not items is Array or items.size()<12:push_error("T22 QA fixture missing");quit(2);return
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(35)
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(65)
	var t:Node3D=w.tomsk
	if t==null or t._t22_zones==null or not t.roads.stats().ready:push_error("T22 actual game API missing");quit(3);return
	var n:=0
	for r:Dictionary in items:
		var q:=Vector2(float(r.xz[0]),float(r.xz[1]))
		var got:Dictionary=t.zone_at_xz(q)
		if got.get("id","")!=r.id or got.get("category","")!=r.category or not got.has("source_id") or not got.has("surface_hint") or not got.has("material_category") or got.get("zone_id","")!=r.id:
			push_error("T22 query mismatch "+str(r)+" -> "+str(got));quit(4);return
		n+=1
	if t.zone_at_xz(Vector2(17000,17000)).get("category")!="outside_city":push_error("T22 bounds error");quit(5);return
	var info:Dictionary=t._t22_zones.stats()
	if int(info.errors)>0 or int(info.cached_tiles)>4 or int(info.cached_bytes)>2*1024*1024:push_error("T22 stream failed");quit(6);return
	print("T22 WORLD QUERY PASS ",n," source-keyed fixtures; outside; cache=",info)
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit()
