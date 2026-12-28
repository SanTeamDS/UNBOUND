extends SceneTree
# Diagnostic fixture. Run headless for dimensions, with a renderer for plates.
const OUT = "res://../docs/qa-integration/p0-models/resized/"
const Parking = preload("res://game/interaction/RiversideParking.gd")
const Lights = preload("res://lab/lights/RoadLights.gd")
const Player = preload("res://game/player/player_controller.gd")
const Rig = preload("res://game/player/native_humanoid.gd")
const MODELS = ["Sport","Hatch","Offroad"]
class Host extends Node:
	var car: RigidBody3D
	var view: Node
	var headlights := false
	var hatch := false
	var offroad := false
	var lamps: Lights

var hosts: Array[Host] = []
var log_lines := PackedStringArray()
var failed := false

func _initialize():
	run.call_deferred()

func record(s):
	log_lines.append(str(s))
	print(s)

func check(ok):
	if not ok:
		failed = true
		push_error("Fixture invariant failed")
		print_stack()

func vec(a):
	return Vector3(a[0],a[1],a[2])

func source(path):
	# POSITION bounds in the supplied GLB, before Godot import.
	var file := FileAccess.open(path,FileAccess.READ)
	file.seek(12)
	var length := file.get_32()
	file.get_32()
	var doc = JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
	var result := {}
	for n in doc.nodes:
		if n.name != "Shell" and not n.name.begins_with("Rim"): continue
		check(not n.has("matrix") and not n.has("scale") and not n.has("rotation") and not n.has("translation"))
		for p in doc.meshes[n.mesh].primitives:
			var a = doc.accessors[p.attributes.POSITION]
			var box := AABB(vec(a.min),vec(a.max)-vec(a.min))
			result[n.name] = box.merge(result.get(n.name,box))
	return result

func fixture(model, index, parked):
	var h := Host.new()
	root.add_child(h)
	h.hatch = model == "Hatch"
	h.offroad = model == "Offroad"
	h.car = Parking.CHASSIS.instantiate()
	if model != "Sport": h.car.spec = Parking.PROFILES[model].spec
	if parked: Parking.ADAPTER.configure_body(h.car)
	h.car.position = Vector3(index*6,0.12,12 if parked else 0)
	h.add_child(h.car)
	h.view = Parking.VIEW.new()
	h.car.add_child(h.view)
	h.view.attach(h.car)
	if parked:
		var adapter := Parking.ADAPTER.new()
		h.car.add_child(adapter)
		adapter.bind(h.car,null,h.view)
	else:
		h.lamps = Lights.new()
		h.add_child(h.lamps)
		h.lamps.bind(h)
		h.lamps.set_process(false)
		h.lamps.set_physics_process(false)
	return h

func audit(h, parked):
	var car = h.car
	var shell = car.get_node("VisualBody/Shell")
	var path = "res://vehicles/unbound/view/"+("hatch" if h.hatch else ("offroad" if h.offroad else "sport97"))+".glb"
	var raw = source(path)
	var model = load(path).instantiate()
	var total = shell.get_parent().transform * shell.transform * shell.mesh.get_aabb()
	var colliders = car.get_node("Chassis").transform * car.get_node("Chassis").shape.get_debug_mesh().get_aabb()
	for n in car.get_children():
		if n is CollisionShape3D:
			colliders = colliders.merge(n.transform * n.shape.get_debug_mesh().get_aabb())
	var max_error := 0.0
	for key in raw:
		var original = model.get_node(key)
		var imported = original.transform * original.mesh.get_aabb()
		var runtime = shell if key == "Shell" else car.get_node("Wheel"+key.right(2)+"/"+key)
		var local = runtime.transform * runtime.mesh.get_aabb()
		var factor := Vector3.ONE
		if h.offroad:
			factor = Vector3(0.81,0.81,0.91) if key == "Shell" else Vector3.ONE * 0.81
		if key == "Shell": local = runtime.get_parent().transform * local
		var unscaled = Transform3D(Basis.from_scale(factor.inverse()), Vector3.ZERO) * local
		for box in [imported,unscaled]:
			max_error = maxf(max_error,max((box.position-raw[key].position).length(),(box.end-raw[key].end).length()))
		if not parked: record("%s GLB %s / imported %s / attached %s" % [key,raw[key],imported,local])
		if key != "Shell": total = total.merge(runtime.get_parent().transform * local)
	model.free()
	var s = car.spec
	record("parked=%s max_corner_error=%.6f total=%s collider=%s world_y=%.5f shell_clearance=%.5f collider_clearance=%.5f" % [parked,max_error,total,colliders,car.position.y,(shell.global_transform*shell.mesh.get_aabb()).position.y,(car.global_transform*colliders).position.y])
	record("base %.5f tracks %.5f %.5f diameters %.5f %.5f" % [s.wheelbase,s.front_track,s.rear_track,2*s.front_radius,2*s.rear_radius])
	for hub in h.view.hubs: record("%s %s" % [hub.name, hub.position])
	for w in car.wheels: check(w.grounded)
	check(max_error < 0.001)
	if h.offroad:
		check(total.size.distance_to(Vector3(2.191,2.217,4.661)) < 0.003)
		check(absf(total.position.y) < 0.003)
		check(absf(total.end.y - colliders.end.y) < 0.001)
	if parked: return
	for i in shell.mesh.get_surface_count():
		var mat = shell.get_active_material(i)
		var key = shell.mesh.surface_get_material(i).resource_name
		if mat in [h.view.front,h.view.rear,h.view.reverse] or "Amber" in key:
			var points = shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			var box := AABB(points[0],Vector3.ZERO)
			for p in points: box = box.expand(p)
			record("%s %s" % [key,box])
			if key == "AmberTrim":
				var groups := {}
				for p in points:
					if p.x < 0: continue
					var label = "front" if p.z < -2 else ("rear" if p.z > 2 else "side")
					groups[label] = groups.get(label,AABB(p,Vector3.ZERO)).expand(p)
				record(groups)
	for group in [h.lamps._left,h.lamps._right]:
		for strip in group.get_children(): record("%s %s" % [group.name,group.transform*strip.mesh.get_aabb()])
	for mode in [-1,1,2]:
		h.lamps.toggle_signal(mode)
		var edges := []
		var amber = h.view._amber_pass
		check((amber != null) == (h.hatch or h.offroad))
		for tick in 121:
			var lit = h.lamps.blink
			check(h.lamps._left.visible == (lit and mode != 1))
			check(h.lamps._right.visible == (lit and mode != -1))
			if amber:
				check(amber.get_shader_parameter("left_on") == h.lamps._left.visible)
				check(amber.get_shader_parameter("right_on") == h.lamps._right.visible)
			h.lamps._process(1.0/60)
			if lit != h.lamps.blink: edges.append(tick+1)
		record("mode %d edges %s" % [mode,edges])
		check(edges.size()==6)
		h.lamps.toggle_signal(0)

func run():
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var road := StaticBody3D.new()
	road.collision_layer = 33
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(100,1,100)
	shape.position.y = -0.5
	road.add_child(shape)
	root.add_child(road)
	var actor := Player.new()
	actor.position = Vector3(18,0.02,0)
	root.add_child(actor)
	actor.setup(Rig.new())
	var parking := []
	for i in 3:
		hosts.append(fixture(MODELS[i],i,false))
		parking.append(fixture(MODELS[i],i,true))
	for t in 180: await physics_frame
	record("Godot %s / %s Hz / R4 capsule %s m" % [Engine.get_version_info().string,Engine.physics_ticks_per_second,Player.HEIGHT])
	for i in 3:
		record(MODELS[i])
		audit(hosts[i],false)
		audit(parking[i],true)
		parking[i].free()
	if DisplayServer.get_name() == "headless":
		var file := FileAccess.open(OUT+"measurements.txt",FileAccess.WRITE)
		file.store_string("\n".join(log_lines)+"\n")
	else: await plates(actor)
	quit(int(failed))

var cam: Camera3D

func shot(center, direction):
	cam.position = center + direction * 4.0
	cam.look_at(center)
	cam.reset_physics_interpolation()
	for t in 2: await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img

func plates(actor):
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	cam = Camera3D.new()
	root.add_child(cam)
	cam.current = true
	cam.far = 7
	cam.set_orthogonal(3.2,0.1,7)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("758593")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.85
	cam.environment = env
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation_degrees = Vector3(-50,-35,0)
	actor.set_physics_process(false)
	for h in hosts: h.car.freeze = true
	await process_frame
	var w := root.size.x
	var height := root.size.y
	record("capture %s" % root.size)
	for part in actor.find_children("*","MeshInstance3D",true,false):
		if part.skin and part.is_visible_in_tree():
			var baked = part.bake_mesh_from_current_skeleton_pose()
			if baked:
				var bounds = part.global_transform * baked.get_aabb()
				record("R4 %s world %s" % [part.name,bounds])
	for dir in [Vector3.FORWARD,Vector3.LEFT]:
		var width := int(height * 0.94) if dir == Vector3.FORWARD else mini(w,int(height * 1.71))
		var sheet := Image.create_empty(width*3+width/2,height,false,Image.FORMAT_RGB8)
		for i in 4:
			var img = await shot(Vector3(i*6,1.45,0),dir)
			var span = width if i<3 else width/2
			sheet.blit_rect(img,Rect2i((w-span)/2,0,span,height),Vector2i(i*width,0))
		check(sheet.save_png(OUT+("front.png" if dir==Vector3.FORWARD else "side.png"))==OK)
	for night in [false,true]:
		if night:
			env.background_color = Color("111929")
			env.ambient_light_energy = 0.12
			sun.light_energy = 0.03
			env.glow_enabled = true
		for i in 3:
			var h = hosts[i]
			var sheet := Image.create_empty(w*4,height*5,false,Image.FORMAT_RGB8)
			var row := 0
			var refs := []
			record(MODELS[i]+(" night" if night else " day"))
			for mode in [0,-1,1,2,2]:
				h.lamps.toggle_signal(0)
				h.lamps.toggle_signal(mode)
				h.view.update_lamps({"braking":row==4,"gear":-1 if row==4 else 1},night)
				var col := 0
				for dir in [Vector3.FORWARD,Vector3.BACK,Vector3.LEFT,Vector3.RIGHT]:
					var img = await shot(Vector3(i*6,1.45,0),dir)
					sheet.blit_rect(img,Rect2i(0,0,w,height),Vector2i(col*w,row*height))
					if row == 0: refs.append(img)
					elif row < 4:
						var ref: Image = refs[col]
						var count := 0
						for y in range(int(height*0.39),int(height*0.80)):
							for x in w:
								var diff = img.get_pixel(x,y)-ref.get_pixel(x,y)
								if diff.r > 30.5/255 and diff.g > 10.5/255: count += 1
						record("mode=%d view=%d pixels=%d" % [mode,col,count])
						var far_side: bool = (mode == 1 and col == 2) or (mode == -1 and col == 3)
						check(count == 0 if far_side else count > 0)
					col += 1
				row += 1
			check(sheet.save_png(OUT+MODELS[i]+("_night.png" if night else "_day.png"))==OK)
	var report := FileAccess.open(OUT+"render.txt",FileAccess.WRITE)
	report.store_string("\n".join(log_lines.slice(log_lines.find("capture %s" % root.size)))+"\n")
