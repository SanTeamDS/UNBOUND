extends RigidBody3D
## Loose street furniture. Visible shell + compound primitive/convex physics,
## not an animation triggered by proximity. Sleeps indefinitely; respawn off-world only.
static var _unit_box:BoxMesh
static var _caps:Dictionary={}
static var _hulls:Dictionary={}
static var _cone_taper:ConvexPolygonShape3D
var home:=Transform3D.IDENTITY
var _district_origin := Vector3.ZERO
var kind:=""
var _reset_wanted:=false
func _shape(shape:Shape3D,at:Vector3)->void:
	var s:=CollisionShape3D.new();s.shape=shape;s.position=at;add_child(s)
func _part(p:Vector3,s:Vector3,m:Material,solid:bool)->void:
	if not _unit_box:_unit_box=BoxMesh.new();_unit_box.size=Vector3.ONE
	var n:=MeshInstance3D.new();n.mesh=_unit_box;n.position=p;n.scale=s;n.material_override=m;add_child(n)
	if solid:
		var b:=BoxShape3D.new();b.size=s;_shape(b,p)
func _section(y:float,h:float,bot:float,top:float,m:Material,solid:bool)->void:
	var key:=Vector3(h,bot,top)
	if not _caps.has(key):
		var c:=CylinderMesh.new();c.height=h;c.top_radius=top;c.bottom_radius=bot;c.radial_segments=12;c.rings=0;_caps[key]=c
	var inst:=MeshInstance3D.new();inst.mesh=_caps[key];inst.material_override=m;inst.position.y=y+h*.5;add_child(inst)
	if solid:
		if not _hulls.has(key):
			var pts:=PackedVector3Array()
			for i in range(12):
				var u:=float(i)*TAU/12;pts.append(Vector3(sin(u)*bot,-h*.5,cos(u)*bot));pts.append(Vector3(sin(u)*top,h*.5,cos(u)*top))
			var shape:=ConvexPolygonShape3D.new();shape.points=pts;_hulls[key]=shape
		_shape(_hulls[key],Vector3(0,y+h*.5,0))
func initialize_capture(variety:String,pose:Transform3D,weight:float)->void:
	var parent := get_parent_node_3d()
	_district_origin = parent.global_position if parent else Vector3.ZERO
	kind=variety;add_to_group("district_loose_prop");collision_layer=8;collision_mask=1|2|8|16;continuous_cd=true
	if kind in ["cone","crate","bike","bin","pallet"]:add_to_group("foot_pushable")
	transform=pose;home=global_transform;can_sleep=true;linear_damp=.18;angular_damp=.40;mass=weight
	var pm:=PhysicsMaterial.new();pm.friction=.68;pm.bounce=.06;physics_material_override=pm

func initialize(variety:String,place:Vector3,palette:Dictionary)->void:
	initialize_capture(variety,Transform3D(Basis.IDENTITY,place),2.2 if variety=="cone" else (13.5 if variety=="bin" else 7.8))
	match kind:
		"cone":
			mass=2.2
			_part(Vector3(0,.033,0),Vector3(.38,.066,.38),palette.base,true)
			# The three adjacent visual frusta share one exact convex taper.
			# Four original 12-point rings retain the real exterior; no shape seam
			# or redundant contact at the two cosmetic colour boundaries.
			_section(.066,.201,.153,.102,palette.red,false);_section(.267,.096,.102,.077,palette.stripe,false);_section(.363,.147,.077,.037,palette.red,false)
			if not _cone_taper:
				var points:=PackedVector3Array()
				for ring in [Vector2(.066,.153),Vector2(.267,.102),Vector2(.363,.077),Vector2(.510,.037)]:
					for i in range(12):
						var a:=float(i)*TAU/12;points.append(Vector3(sin(a)*ring.y,ring.x-.288,cos(a)*ring.y))
				_cone_taper=ConvexPolygonShape3D.new();_cone_taper.points=points
			_shape(_cone_taper,Vector3(0,.288,0))
		"bin":
			mass=13.5
			_part(Vector3(0,.49,0),Vector3(.62,.87,.54),palette.quay,true)
			_part(Vector3(0,.948,0),Vector3(.69,.09,.59),palette.iron,true)
			_part(Vector3(0,.99,-.11),Vector3(.23,.05,.06),palette.zinc,true)
			for s in [-1,1]:
				_part(Vector3(.183*s,.51,.280),Vector3(.033,.64,.02),palette.iron,false)
				_part(Vector3(.222*s,.065,-.20),Vector3(.092,.13,.14),palette.base,true)
			_part(Vector3(0,.66,.279),Vector3(.218,.093,.017),palette.star,false)
		_:
			mass=7.8
			_part(Vector3(0,.25,0),Vector3(.70,.5,.49),palette.oak,true)
			for s in [-1,1]:
				_part(Vector3(.26*s,.252,0),Vector3(.060,.504,.52),palette.iron,true)
				for k in range(3):_part(Vector3(0,.11+.13*k,s*.25),Vector3(.70,.011,.014),palette.base,false)
func reset_home()->void:
	_reset_wanted=true;sleeping=false
func _integrate_forces(state:PhysicsDirectBodyState3D)->void:
	var local := state.transform.origin - _district_origin
	if _reset_wanted or local.y < -3.0 or absf(local.x)>59.8 or absf(local.z)>59.8:
		state.transform=home;state.linear_velocity=Vector3.ZERO;state.angular_velocity=Vector3.ZERO;_reset_wanted=false
