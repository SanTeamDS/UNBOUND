extends RigidBody3D
## Loose street furniture. Visible shell + compound primitive/convex physics,
## not an animation triggered by proximity. Sleeps indefinitely; respawn off-world only.
static var _unit_box:BoxMesh
static var _caps:Dictionary={}
static var _hulls:Dictionary={}
var home:=Transform3D.IDENTITY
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
func initialize(variety:String,place:Vector3,palette:Dictionary)->void:
	kind=variety;add_to_group("district_loose_prop");collision_layer=8;collision_mask=1|2|8|16;continuous_cd=true
	position=place;home=global_transform;can_sleep=true;linear_damp=.18;angular_damp=.40
	var pm:=PhysicsMaterial.new();pm.friction=.68;pm.bounce=.06;physics_material_override=pm
	match kind:
		"cone":
			mass=2.2
			_part(Vector3(0,.033,0),Vector3(.38,.066,.38),palette.base,true)
			_section(.066,.201,.153,.102,palette.red,true);_section(.267,.096,.102,.077,palette.stripe,true);_section(.363,.147,.077,.037,palette.red,true)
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
	if _reset_wanted or state.transform.origin.y < -3.0 or absf(state.transform.origin.x)>59.8 or absf(state.transform.origin.z)>59.8:
		state.transform=home;state.linear_velocity=Vector3.ZERO;state.angular_velocity=Vector3.ZERO;_reset_wanted=false
