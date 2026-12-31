extends Node3D
## The actual Polygon door training facade. Mounted only by World on map 2;
## DrivingLab and Riverside are unchanged. Prefabs own door/frame/leaf physics.
const SINGLE=preload("res://game/world/doors/SingleDoor.tscn")
const DOUBLE=preload("res://game/world/doors/DoubleGlassDoor.tscn")
const PROP=preload("res://game/world/slice_district/loose_prop.gd")
const SINGLE_AT:=Vector3(8.5,0.,8.0)
const GLASS_AT:=Vector3(12.5,0.,8.0)
const DOUBLE_AT:=Vector3(16.5,0.,8.0)
# Exact outer dimensions of the shared prefabs (clear holes .96 and 1.88 m).
const SINGLE_OUTER:=1.15
const DOUBLE_OUTER:=2.07
const FRAME_TOP:=2.195
const WALL_TOP:=2.45
const WALL_DEPTH:=.18
const WALL_LEFT:=5.0
const WALL_RIGHT:=21.0
const WALL_Z:=8.0
var _box_mesh:BoxMesh
var _wall_mat:StandardMaterial3D
var _plaque_mat:StandardMaterial3D
var _stripe_mat:StandardMaterial3D

func _mat(c:Color,rough:=.82)->StandardMaterial3D:
	var m:=StandardMaterial3D.new();m.albedo_color=c;m.roughness=rough;return m

func _ready()->void:
	name="DoorPractice"
	_box_mesh=BoxMesh.new();_box_mesh.size=Vector3.ONE
	_wall_mat=_mat(Color("#9faab0"))
	_plaque_mat=_mat(Color("#17283a"))
	_stripe_mat=_mat(Color("#ff8024"))
	# The real prefabs have their own hinges, leaf collision and jamb/head.
	# Set the pose before _ready(), because the hinge records its actual rest.
	var single:Node3D=SINGLE.instantiate();single.name="SingleDoor";single.position=SINGLE_AT;add_child(single)
	var glass := SINGLE.instantiate()
	glass.name = "GlassSingleDoor"
	glass.position = GLASS_AT
	const GLASS = preload("DoorVisualMesh.gd").GLASS
	glass.get_node("Frame/FrameVisual").style = GLASS
	glass.get_node("Leaf/LeafVisual").style = GLASS
	add_child(glass)
	var pair:Node3D=DOUBLE.instantiate();pair.name="GlassDoubleDoor";pair.position=DOUBLE_AT;add_child(pair)
	# One continuous wall, with real rectangular voids occupied only by the
	# frame. No slab spanning the openings, no duplicated closed-door collider.
	var a:=SINGLE_AT.x-SINGLE_OUTER*.5;var b:=SINGLE_AT.x+SINGLE_OUTER*.5
	var c:=DOUBLE_AT.x-DOUBLE_OUTER*.5;var d:=DOUBLE_AT.x+DOUBLE_OUTER*.5
	_wall("WallWest",WALL_LEFT,a,0.,WALL_TOP)
	var left := GLASS_AT.x - SINGLE_OUTER * .5
	var right := GLASS_AT.x + SINGLE_OUTER * .5
	_wall("WallMiddleWest",b,left,0.,WALL_TOP)
	_wall("GlassHeader",left,right,FRAME_TOP,WALL_TOP)
	_wall("WallMiddleEast",right,c,0.,WALL_TOP)
	_wall("WallEast",d,WALL_RIGHT,0.,WALL_TOP)
	_wall("SingleHeader",a,b,FRAME_TOP,WALL_TOP)
	_wall("DoubleHeader",c,d,FRAME_TOP,WALL_TOP)
	_sign(SINGLE_AT.x,"01  ОДИНОЧНАЯ")
	_sign(GLASS_AT.x,"02  СТЕКЛЯННАЯ")
	_sign(DOUBLE_AT.x,"03  СТЕКЛЯННАЯ ПАРА")
	for at:Vector3 in [SINGLE_AT,GLASS_AT,DOUBLE_AT]:
		_approach_mark(at.x,1.)
		_approach_mark(at.x,-1.)
	_marker("SingleFrontStart",SINGLE_AT+Vector3.BACK*2.35,0.)
	_marker("SingleBackStart",SINGLE_AT+Vector3.FORWARD*2.35,PI)
	_marker("DoubleFrontStart",DOUBLE_AT+Vector3.BACK*2.35,0.)
	_marker("DoubleBackStart",DOUBLE_AT+Vector3.FORWARD*2.35,PI)
	# Reuse the game's actual light objects and the existing foot-push rules.
	# Their initial locations lie outside the approach and leaf swing, so a
	# free passage is the default. They can be moved into the path for a test.
	var palette:Dictionary={
		"oak":_mat(Color("#aa8b64")),"iron":_mat(Color("#59616a")),
		"base":_mat(Color("#30363a")),"quay":_mat(Color("#577669")),
		"zinc":_mat(Color("#8c9295")),"star":_mat(Color("#d8dbd4"))}
	_prop("DoorBlockerCrate","crate",Vector3(11.4,.035,10.60),palette)
	_prop("DoorBlockerBin","bin",Vector3(13.7,.035,5.30),palette)

func _visual(parent:Node3D,center:Vector3,size:Vector3,material:Material)->MeshInstance3D:
	var mesh:=MeshInstance3D.new();mesh.mesh=_box_mesh;mesh.position=center;mesh.scale=size;mesh.material_override=material;parent.add_child(mesh);return mesh

func _wall(label:String,left:float,right:float,bottom:float,top:float)->void:
	var center:=Vector3((left+right)*.5,(bottom+top)*.5,WALL_Z)
	var size:=Vector3(right-left,top-bottom,WALL_DEPTH)
	var solid:=StaticBody3D.new();solid.name=label;solid.position=center
	# Layer 1 blocks actors/camera. The road-support bit 32 is deliberately
	# absent: an architectural wall must not become a wheel contact surface.
	solid.collision_layer=1;solid.collision_mask=0
	add_child(solid)
	# The two lintels belong to a doorway, not a handhold target. Their
	# real collision is unchanged; adjacent ordinary walls remain climbable.
	if label in ["SingleHeader","GlassHeader","DoubleHeader"]:solid.add_to_group("door_parkour_excluded")
	var box:=BoxShape3D.new();box.size=size;var collision:=CollisionShape3D.new();collision.shape=box;solid.add_child(collision)
	_visual(solid,Vector3.ZERO,size,_wall_mat)

func _sign(x:float,title:String)->void:
	for side:float in [-1.,1.]:
		var z:=WALL_Z+side*(WALL_DEPTH*.5+.011)
		_visual(self,Vector3(x,2.32,z),Vector3(2.30,.16,.022),_plaque_mat)
		var label:=Label3D.new();label.name="DoorLabel";label.position=Vector3(x,2.322,z+side*.014)
		label.rotation.y=0. if side>0. else PI;label.font_size=42;label.pixel_size=.0022;label.outline_size=0
		label.text=title;label.modulate=Color("#f5f8ff");label.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;add_child(label)

func _approach_mark(x:float,side:float)->void:
	# Painted training arrows only (no floor collider or step across a threshold).
	var z:=WALL_Z+side*2.50
	var shaft:=_visual(self,Vector3(x,.007,z),Vector3(.06,.006,.56),_stripe_mat)
	shaft.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for wing:float in [-1.,1.]:
		var m:=_visual(self,Vector3(x+.14*wing,.007,z-side*.22),Vector3(.06,.006,.40),_stripe_mat)
		m.rotation.y=side*wing*PI*.25;m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _marker(label:String,at:Vector3,yaw:float)->void:
	var marker:=Marker3D.new();marker.name=label;marker.position=at;marker.rotation.y=yaw;add_child(marker)

func _prop(label:String,kind:String,at:Vector3,palette:Dictionary)->void:
	var prop=PROP.new();prop.name=label;add_child(prop);prop.initialize(kind,at,palette)
