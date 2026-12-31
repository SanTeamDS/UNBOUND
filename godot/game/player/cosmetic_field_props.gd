extends RefCounted
## Original fictional cosmetic tokens. No interaction body or gameplay state.
## The visual grip/ornament markers are only presentation anchors.
const ART=preload("res://game/player/equipment/FieldPropArt.gd")

func _marker(parent:Node3D,label:String,at:Vector3)->void:
	var point:=Marker3D.new()
	point.name=label
	point.position=at
	parent.add_child(point)

func build(parent:Node3D,mode:int)->void:
	if mode not in [1,2,3]:return
	var display:=MeshInstance3D.new()
	display.name="FieldPropMesh"
	display.mesh=ART.get_mesh(mode)
	parent.add_child(display)
	# Existing right socket origin (art basis retained by display adapter).
	_marker(parent,"GripPrimary",Vector3.ZERO)
	if mode==2:
		# Actual visible left hand contact marker; the original art support
		# is fitted to a nearby rounded surface, not a fictional new pose.
		_marker(parent,"GripSupport",Vector3(-.325,.056,.043))
	if mode in [1,2]:
		# A purely decorative sealed-end accent. Identity basis, local -X
		# points outward from the ornament, no aiming or trajectory use.
		_marker(parent,"VisualAccent",Vector3(-.184,.099,0.) if mode==1 else Vector3(-.468,.095,.004))
