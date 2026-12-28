extends RefCounted
## Vehicle-only bounce and rear halo adapted from original Night.gd.
## Owns light layers, and removes only its own nodes on vehicle change.
const INTERIOR := 1 << 16
const BODY_LAYER := 1 << 17
var view: Node
var cabin: OmniLight3D
var fill: Node3D
var halo_material: ShaderMaterial
var rear_emission: Color
var rear: StandardMaterial3D
var original_masks: Dictionary = {}

func bind(body: RigidBody3D, vehicle_view: Node) -> void:
	clear()
	if not is_instance_valid(body) or not is_instance_valid(vehicle_view): return
	var visual:=body.get_node_or_null("VisualBody")
	if not visual: return
	var shell:=visual.get_node_or_null("Shell") as MeshInstance3D
	if not shell: return
	view = vehicle_view
	if "rear" in view and view.rear is StandardMaterial3D:
		rear = view.rear
		rear_emission = rear.emission
	for part: GeometryInstance3D in visual.find_children("*","GeometryInstance3D",true,false):
		original_masks[part.get_instance_id()] = int(part.layers)
		part.layers |= INTERIOR
	if not original_masks.has(shell.get_instance_id()):
		original_masks[shell.get_instance_id()] = shell.layers
	shell.layers |= BODY_LAYER
	cabin = OmniLight3D.new()
	cabin.name = "CityCabinBounce"
	cabin.light_cull_mask = INTERIOR
	cabin.light_specular = 0.0
	cabin.light_indirect_energy = 0.0
	cabin.light_volumetric_fog_energy = 0.0
	cabin.omni_range = 1.12
	cabin.omni_attenuation = 0.75
	var eye := Vector3(-0.355,1.255,0.46)
	var hatch:bool = "spec" in body and body.spec.hatch
	var offroad:bool = "spec" in body and body.spec.offroad
	if hatch:eye=Vector3(-0.38,1.416,0.28)
	if offroad:eye=Vector3(-0.393,2.13,0.059)
	cabin.position = eye + Vector3(.22,-.07,-.29)
	visual.add_child(cabin)
	fill = Node3D.new()
	fill.name="CityNightFill"
	fill.visible=false
	shell.add_child(fill)
	var light:=OmniLight3D.new()
	light.light_cull_mask=BODY_LAYER
	light.position=Vector3(1.45,3.8,3.5)
	light.light_color=Color("e2edff")
	light.light_energy=0.0
	light.light_specular=.18
	light.light_volumetric_fog_energy=0.0
	light.omni_range=9.0
	light.omni_attenuation=.32
	fill.add_child(light)
	var quad:=QuadMesh.new()
	quad.size=Vector2(.91,.42)
	halo_material=ShaderMaterial.new()
	halo_material.shader=preload("res://lab/weather/night/Halo.gdshader")
	quad.material=halo_material
	for side in [-1,1]:
		var halo:=MeshInstance3D.new()
		halo.mesh=quad
		halo.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo.position=Vector3(.59*side,.888,1.99)
		if hatch:halo.position=Vector3(.79*side,.88,1.853)
		if offroad:halo.position=Vector3(.88*side,1.51,2.16)
		halo.rotation=Vector3(-.25,.34*side,.035*side)
		fill.add_child(halo)

func apply(diffuse: Color, lamps: float, clouds: float, dark: bool) -> void:
	if not is_instance_valid(cabin) or not is_instance_valid(fill):return
	cabin.light_color=diffuse.lerp(Color("ffd6ac"),lamps)
	cabin.light_energy=lerpf(.38+.10*clouds,.16,lamps)
	if rear:rear.emission=rear_emission.lerp(Color(1.65,.10,.035),lamps)
	fill.visible=dark
	fill.get_child(0).light_energy=.72*lamps
	halo_material.set_shader_parameter("strength",lamps)

func clear() -> void:
	if is_instance_valid(fill):
		fill.free()
	fill=null
	if is_instance_valid(cabin):cabin.free()
	cabin=null
	if rear:rear.emission=rear_emission
	rear=null
	halo_material=null
	for id in original_masks:
		var part:=instance_from_id(id)
		if is_instance_valid(part):part.layers=(part.layers & ~(INTERIOR|BODY_LAYER)) | (original_masks[id] & (INTERIOR|BODY_LAYER))
	original_masks.clear()
	view=null
