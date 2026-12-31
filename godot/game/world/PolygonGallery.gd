extends Node3D

const MODELS := ["Sport","Hatch","Offroad"]
const SOURCES := ["game/world/slice_district/textures","native_assets/denim",
	"native_assets/slice_human","game/services/detail","vehicles/unbound/view"]
const PANEL_COUNT := 6
var parking := preload("res://game/interaction/RiversideParking.gd").new()
var district := preload("res://game/world/native_test_world.gd").new()
var practice := preload("res://game/world/PolygonPractice.gd").new()
const Street = preload("res://game/world/PolygonStreet.gd")
var street: Street
var architecture := preload("res://game/world/PolygonArchitecture.gd").new()
var rigs: Array[Node3D] = []
var denim := preload("res://game/player/denim_display.gd").new()
var maps: Array[String] = []
var panels: Array[StandardMaterial3D] = []
var captions: Array[Label3D] = []
var heading: Label3D
var page := 0
var mode := 0
var player: Node3D

func setup(world) -> void:
	player = world.player
	add_child(practice)
	practice.build()
	add_child(parking)
	parking.setup(world.rc12_physics, world.vehicle_id)
	for model in parking.cars:
		var body:RigidBody3D = parking.cars[model].body
		preload("res://game/interaction/ChassisOcclusion.gd").new().attach(body)
		var sign := practice.label(model,Vector3.ZERO)
		sign.reparent(body,false)
		sign.position.y = 3.0
	for i in 2:
		var stand := CharacterBody3D.new()
		stand.name = ["Native","Denim"][i]
		stand.collision_layer = 8
		stand.collision_mask = 0
		stand.position = Vector3(5+3*i,0,-10)
		stand.rotation.y = PI
		add_child(stand)
		var capsule := CapsuleShape3D.new()
		capsule.height = 1.8
		capsule.radius = .32
		var collider := CollisionShape3D.new()
		collider.shape = capsule
		collider.position.y = .9
		stand.add_child(collider)
		var rig := preload("res://game/player/native_humanoid.gd").new()
		stand.add_child(rig)
		rigs.append(rig)
		if i == 1:
			denim.attach(rig)
			# Only retarget the pose. No input, camera or player contact solvers.
			denim.set_process(false)
		practice.label(stand.name,stand.position+Vector3.UP*2.35,.004)
	_build_panels()
	district.name = "PracticeDistrict"
	# Keep the whole block west of slalom and clear of the skidpad.
	district.position = Vector3(-80,.018,-13.5)
	add_child(district)
	district.setup(player,true)
	_build_street()
	street.describe(practice)
	district.add_street_samples(practice)
	add_child(architecture)
	architecture.setup(player,true)
	architecture.name = "Architecture"
	architecture.describe(practice)

func _build_street() -> void:
	street = Street.new()
	add_child(street)
	street.setup(player,true)
	street.name = "StreetObjects"

func reset_street() -> void:
	for post in street.get_children():
		if post.is_in_group("district_breakaway_lamp") and post.broken:
			remove_child(street)
			street.queue_free()
			_build_street()
			return
	street.reset_props()

func _build_panels() -> void:
	for folder in SOURCES:
		var dir:String = "res://" + folder
		var files := ResourceLoader.list_directory(dir)
		files.sort()
		for file in files:
			if file.get_extension().to_lower() in ["png","jpg","webp"]:
				maps.append(dir.path_join(file))
	heading = practice.label("",Vector3(16,3.55,-10),.006)
	for i in PANEL_COUNT:
		var x := 10.75+2.1*i
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var wall := practice.block("Map_%d" % i,x,-10,2,2,.15,practice.concrete)
		var panel := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(1.95,1.95)
		panel.mesh = quad
		panel.position.z = .08
		panel.material_override = mat
		panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wall.add_child(panel)
		panels.append(mat)
		var caption := practice.label("",Vector3(x,2.3,-10),.0025,16)
		caption.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		captions.append(caption)
	_show_page()

func _show_page() -> void:
	var total := ceili(float(maps.size())/PANEL_COUNT)
	page = wrapi(page,0,maxi(1,total))
	heading.text = "Текстуры   %d / %d" % [page+1,total]
	for i in PANEL_COUNT:
		var index := page*PANEL_COUNT+i
		var path := maps[index] if index < maps.size() else ""
		panels[i].albedo_texture = load(path) if path else null
		captions[i].text = path.get_file().get_basename()

func action_at(pos:Vector3) -> String:
	if pos.z > -10 and pos.z < -6 and pos.x >= 9.7 and pos.x <= 22:
		return "Далее"
	for rig in rigs:
		if pos.distance_squared_to(rig.global_position) < 6.25:
			return "Предмет"
	for model in parking.cars:
		var body:RigidBody3D = parking.cars[model].body
		var p := body.to_local(pos)
		if absf(p.x)<2.5 and absf(p.z)<2.8 and absf(p.y)<2:
			return model
	return ""

func interact(action:String, menu) -> void:
	match action:
		"Далее":
			page += 1
			_show_page()
		"Предмет":
			mode = (mode+1)%4
		_:
			menu.open()
			menu._section(menu.CATEGORIES.keys().find("Автомобиль"))
			menu._change(MODELS.find(action),"vehicle")

func _process(dt:float) -> void:
	if rigs.is_empty() or player.global_position.distance_squared_to(rigs[0].global_position)>900:
		return
	for rig in rigs:
		rig.update_pose(dt,Vector3.ZERO,true,"idle",mode,0.0)
	denim.retarget.apply()
