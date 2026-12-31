extends RigidBody3D
## The actual pole and its original compound colliders remain static until a
## heavy vehicle physically strikes them. No area trigger, per-frame search,
## additional invisible obstacle, or reset after breakage.
const MIN_CAR_MASS := 500.0
const MIN_NORMAL_SPEED := 5.0 # m/s, not throttle or displayed speed
const MIN_IMPULSE := 420.0 # N*s in the horizontal contact reaction
var home := Transform3D.IDENTITY
var kind := "lamp"
signal extinguished
var broken := false
var _pending := false
var lantern: OmniLight3D
var bulb: MultiMeshInstance3D
var dead_bulb: StandardMaterial3D
var impact_speed := 0.0
var impact_impulse := 0.0
var released_impulse := 0.0
func initialize(pose:Transform3D)->void:
	transform=pose;home=global_transform;mass=65.0
	collision_layer=1;collision_mask=0;freeze_mode=FREEZE_MODE_STATIC;freeze=true
	can_sleep=true;continuous_cd=true;linear_damp=.22;angular_damp=.48
	var pm:=PhysicsMaterial.new();pm.friction=.66;pm.bounce=.025;physics_material_override=pm
	add_to_group("district_breakaway_lamp")
func receive_vehicle_impact(vehicle_mass:float, impulse:Vector3, incoming:Vector3, at:Vector3)->void:
	if broken or _pending or vehicle_mass<MIN_CAR_MASS:return
	var reaction:=Vector3(impulse.x,0,impulse.z)
	var magnitude:=reaction.length()
	if magnitude<MIN_IMPULSE:return
	var direction:=reaction/magnitude
	var closing:=incoming.dot(direction)
	if closing<MIN_NORMAL_SPEED:return
	_pending=true;impact_speed=closing;impact_impulse=magnitude
	# The fixed support absorbed this real contact impulse. Release only a small,
	# dissipative share: <= measured impulse and <= 0.5*m*closing_speed.
	# The actual contact lever arm causes tipping; never teleport or rotate.
	var transfer:=minf(magnitude*.30,mass*closing*.50)
	_release.call_deferred(direction*transfer,at)
func _release(impulse:Vector3,at:Vector3)->void:
	if broken:return
	broken=true;released_impulse=impulse.length()
	collision_layer=8;collision_mask=1|2|8|16;freeze=false;sleeping=false
	if is_instance_valid(lantern):
		lantern.set_meta("broken",true)
		lantern.visible=false
	extinguished.emit()
	# A shared prebuilt non-emissive material switches the actual bulb off.
	if is_instance_valid(bulb) and is_instance_valid(dead_bulb):bulb.material_override=dead_bulb
	apply_impulse(impulse,at-global_position)
