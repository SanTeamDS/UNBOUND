extends SceneTree
var scene:Node3D
var actor:CharacterBody3D
var w:Node3D
var d:Node3D
var count:=0
var fails:Array=[]
const ROAD:=32
func _initialize()->void:call_deferred("go")
func ticks(n:int)->void:
	for i in range(n):await physics_frame
func check(label:String,val:bool,actual:Variant)->void:
	count+=1;print("PASS " if val else "FAIL ",label," : ",actual);if not val:fails.append(label)
func ray(a:Vector3,b:Vector3,mask:int=1)->Dictionary:return scene.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,mask))
func top(x:float,z:float,mask:int)->Dictionary:return ray(Vector3(x,7,z),Vector3(x,-2,z),mask)
func has_surface(r:Dictionary)->bool:return not r.is_empty() and r.collider.get_meta("surface","")=="dry"
func go()->void:
	scene=Node3D.new();root.add_child(scene)
	actor=CharacterBody3D.new();actor.position=Vector3(0,.15,3);scene.add_child(actor)
	w=load("res://game/world/native_test_world.gd").new();scene.add_child(w);w.setup(actor);d=w.district
	await ticks(55)
	print("STATS ",JSON.stringify(w.get_stats()))
	for t in [[0.,-1.7,1.10],[0.,-6.8,1.0],[0.,-12.65,2.0],[-5.8,-5.9,3.0],[5.6,-.3,2.50],[10.4,-3.0,2.6],[10.4,-15.0,3.45],[9.38,-12.43,.5],[-10.,-3.98,1.],[-10.,-7.99,.597]]:
		var r:=top(t[0],t[1],1)
		check("parkour top %.2f/%.2f"%[t[0],t[1]],not r.is_empty() and absf(r.position.y-t[2])<.025,r.get("position",Vector3.INF))
	for t in [[0.,-19.8],[5.,12.],[20.7,-8.],[24.6,4.],[-23.2,0.],[8.6,17.7]]:
		var r:=top(t[0],t[1],ROAD)
		check("street support "+str(t),has_surface(r) and absf(r.position.y)<.06,r.get("position","?"))
	var curb:=top(0.,21.10,ROAD)
	check("true .116m curb is wheel support",has_surface(curb) and absf(curb.position.y-.116)<.02,curb.get("position"))
	var ramp:=top(-10.,-7.99,ROAD)
	check("ramp road support",has_surface(ramp) and absf(ramp.position.y-.597)<.01,ramp.get("position"))
	var wall:=top(0.,-1.7,ROAD)
	check("vault wall excluded from wheel support",has_surface(wall) and absf(wall.position.y)<.01,wall.get("position"))
	var props:=get_nodes_in_group("district_loose_prop")
	check("all 22 physical furniture items",props.size()==22,props.size())
	var bikes:=0;var stack_crates:=0;var pallets:=0
	for p in props:
		bikes+=int(p.kind=="bike" and p.name.begins_with("bike_"))
		stack_crates+=int(p.kind=="crate" and p.name.begins_with("pallet_crate_"))
		pallets+=int(p.kind=="pallet" and p.name.begins_with("pallet_"))
	check("two original bikes converted once",bikes==2,bikes)
	check("six individual pallet crates",stack_crates==6,stack_crates)
	check("two original independent physical pallets",pallets==2,pallets)
	var lamps:=get_nodes_in_group("district_breakaway_lamp")
	check("six separately anchored physical streetlamps",lamps.size()==6,lamps.size())
	for post in lamps:
		check("intact lamp is not a light prop "+post.name,post.freeze and post.collision_layer==1 and not post.is_in_group("foot_pushable"),post.collision_layer)
	check("exact foot pushable furniture inventory",get_nodes_in_group("foot_pushable").size()==22,get_nodes_in_group("foot_pushable").size())
	for p in props:
		check("prop has exclusive bit8 "+p.name,p.collision_layer==8,p.collision_layer)
	var c:RigidBody3D=d.get_node("cone_03")
	var conetop:=top(c.global_position.x,c.global_position.z,8)
	var below:=top(c.global_position.x,c.global_position.z,ROAD)
	check("cone physical top on bit8",not conetop.is_empty() and conetop.collider==c,conetop.get("position"))
	check("wheel ray cannot treat cone as support",has_surface(below) and absf(below.position.y)<.01,below.get("position"))
	for q in [0,1,2]:
		w.set_density(q)
		var n:=0
		for e in d.detail_nodes:n+=int(e.visible)
		check("density %d optional batches"%q,(n==0 if q==0 else n>0),n)
	w.set_detail_level(0);check("low suppresses actual PBR normals",not d.mat.brick.normal_enabled,d.mat.brick.normal_enabled)
	w.set_detail_level(2);check("high restores normal maps",d.mat.brick.normal_enabled,d.mat.brick.normal_enabled)
	w.set_weather_mode(2);check("legacy rain roughness",d.mat.asphalt.roughness<.4,d.mat.asphalt.roughness);check("legacy local rain",d.rain.emitting,d.rain.emitting)
	w.set_effects_enabled(false);check("effects disable rain",not d.rain.emitting,d.rain.emitting)
	w.set_weather_mode(1);check("legacy streetlamp",d.lanterns[0].visible,d.lanterns.size())
	w.set_lamps_enabled(false);check("streetlamps disable",not d.lanterns[0].visible,d.lanterns[0].visible)
	w.set_effects_enabled(true);w.set_lamps_enabled(true)
	w.set_weather_state(true,.7,.5,2)
	check("independent wet + night blend",d.lanterns[0].visible and absf(d.mat.asphalt.roughness-.62)<.02,d.mat.asphalt.roughness)
	check("external precipitation suppresses duplicate district rain",not d.rain.emitting,d.rain.emitting)
	check("still retains texture",d.mat.asphalt.albedo_texture!=null,d.mat.asphalt.albedo_texture)
	w.set_weather_mode(0)
	# Activate another moving focus, prefetch opposite side. Current ring is
	# resident and pending union capped to all 9 cells of this fixed district.
	actor.global_position=Vector3(-42,.1,0);await ticks(10)
	check("old pedestrian ring culls far cells",w.get_stats().resident_cells==6,w.get_stats())
	var car:=RigidBody3D.new();car.gravity_scale=0;car.collision_layer=16;car.collision_mask=0;car.position=Vector3(-25,1,0);scene.add_child(car)
	car.linear_velocity=Vector3(60,0,0);w.set_stream_focus(car);await ticks(3)
	var stat:Dictionary=w.get_stats()
	check("active vehicle and velocity prediction",stat.forecast_cell[0]>stat.player_cell[0],stat)
	car.linear_velocity=Vector3(0,0,0);car.global_position=Vector3(40,1,0);await ticks(10)
	check("vehicle cell tracks active actor",w.get_stats().player_cell[0]==1,w.get_stats())
	check("resident world cap",w.get_stats().peak_resident_cells<=9,w.get_stats())
	check("physical support exists at streamed vehicle cell",has_surface(top(41.,0.,ROAD)),top(41.,0.,ROAD).get("position"))
	w.set_stream_focus(null);await ticks(10)
	check("switch focus to pedestrian",w.get_stats().player_cell[0]==-1,w.get_stats())
	w.prepare_spawn();w.resume_streaming()
	actor.global_position=Vector3.ZERO;await ticks(5)
	check("spawn ring fully restored",w.get_stats().resident_cells==9,w.get_stats())
	var before:=c.global_position
	c.apply_central_impulse(Vector3(6,0,0));await ticks(35)
	check("actual Jolt furniture impulse",c.global_position.distance_to(before)>.2,c.global_position)
	c.reset_home();await ticks(20)
	check("loose prop can reset safely",c.global_position.distance_to(before)<.25,c.global_position)
	print("TOTAL=",count," FAIL=",fails)
	quit(0 if fails.is_empty() else 1)
