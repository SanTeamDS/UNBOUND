extends Node3D
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## Visual-only procedural plant proxies constrained to OSM source polygons.
## Explicit mapped trees remain in the existing UrbanDetails layer.
## No collision nodes; all meshes shared, per-sector multimeshes, mobile subset.
var enabled:=false
var mobile:=false
var data:Dictionary={}
var active:Dictionary={}
var meshes:Dictionary={}
var mats:Dictionary={}
var spawned:=0
func _ready()->void:
	name="TomskT7ProceduralGreenery"
	enabled=RuntimeFlags.args().has("--tomsk-t7-greenery")
	if not enabled:return
	mobile=OS.has_feature("mobile") or RenderingServer.get_current_rendering_method()=="mobile" or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7ProceduralGreenery.json"))
	assert(raw is Dictionary)
	for k:String in raw:data[int(k)]=raw[k]
	if DisplayServer.get_name()=="headless":return
	var sphere:=SphereMesh.new();sphere.radius=.5;sphere.height=1.;sphere.radial_segments=7;sphere.rings=4
	var cone:=CylinderMesh.new();cone.top_radius=.015;cone.bottom_radius=.5;cone.height=1.;cone.radial_segments=7;cone.rings=0
	var trunk:=CylinderMesh.new();trunk.top_radius=.23;trunk.bottom_radius=.5;trunk.height=1.;trunk.radial_segments=6;trunk.rings=0
	meshes.trunk=trunk
	meshes.tree=combine(sphere,[Vector3(0,.70,0),Vector3(-.085,.76,.018),Vector3(.080,.77,-.018),Vector3(0,.87,-.065)],[Vector3(.38,.47,.37),Vector3(.28,.35,.27),Vector3(.30,.37,.28),Vector3(.23,.24,.25)])
	meshes.pine=combine(cone,[Vector3(0,.48,0),Vector3(0,.70,0),Vector3(0,.86,0)],[Vector3(.32,.43,.32),Vector3(.25,.42,.25),Vector3(.17,.28,.17)])
	meshes.shrub=combine(sphere,[Vector3(0,.46,0),Vector3(-.11,.38,.04),Vector3(.11,.40,-.045)],[Vector3(.50,.90,.48),Vector3(.49,.70,.46),Vector3(.49,.74,.46)])
	mats.trunk=material(false,Color("#63513c"))
	mats.tree=material(true,Color.WHITE)
	mats.pine=material(true,Color.WHITE)
	mats.shrub=material(true,Color.WHITE)
func combine(p:PrimitiveMesh,locs:Array,scales:Array)->ArrayMesh:
	var st:=SurfaceTool.new();st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in locs.size():st.append_from(p,0,Transform3D(Basis.from_scale(scales[i]),locs[i]))
	return st.commit()
func material(use_colors:bool,color:Color)->StandardMaterial3D:
	var m:=StandardMaterial3D.new();m.albedo_color=color;m.vertex_color_use_as_albedo=use_colors;m.roughness=1.;return m
func origin(id:int)->Vector3:
	@warning_ignore("integer_division")
	var z:=id/40
	return Vector3(float(id%40)*500.-19827.137455*.5,0,float(z)*500.-21293.931121*.5)
func xform(p:Vector3,yaw:float,sc:Vector3)->Transform3D:
	return Transform3D(Basis(Vector3.UP,yaw)*Basis.from_scale(sc),p)
func batch(parent:Node3D,key:String,ts:Array[Transform3D],colors:Array[Color])->void:
	if ts.is_empty():return
	var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.use_colors=key!="trunk";mm.mesh=meshes[key];mm.instance_count=ts.size()
	for i in ts.size():
		mm.set_instance_transform(i,ts[i])
		if mm.use_colors:mm.set_instance_color(i,colors[i])
	var v:=MultiMeshInstance3D.new();v.name="Plants_"+key;v.multimesh=mm;v.material_override=mats[key]
	v.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if mobile or key=="shrub" else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(v)
func show_sector(id:int)->void:
	var o:=origin(id);var parent:=Node3D.new();parent.name="Greenery_%04d"%id;parent.position=o;add_child(parent);active[id]=parent
	var g:Dictionary=data[id]
	var tt:Array[Transform3D]=[];var empty:Array[Color]=[]
	var plants:=0
	for kind:String in ["tree","pine","shrub"]:
		var xfs:Array[Transform3D]=[];var colors:Array[Color]=[]
		for q:Array in g.get(kind,[]):
			if mobile and int(q[6])==0:continue
			var h:=float(q[3]);var yaw:=float(q[4]);var tone:=float(q[5]);var loc:=Vector3(float(q[0]),float(q[1])-.035,float(q[2]))-o
			xfs.append(xform(loc,yaw,Vector3.ONE*h));plants+=1
			var c:=Color("#638446") if kind=="tree" else Color("#385e3e") if kind=="pine" else Color("#698846")
			colors.append(Color(c.r*tone,c.g*tone,c.b*tone,1.))
			if kind!="shrub":
				var height:=h*.66
				tt.append(xform(loc+Vector3.UP*height*.50,yaw,Vector3(h*.04,height,h*.04)))
		batch(parent,kind,xfs,colors)
	batch(parent,"trunk",tt,empty);parent.set_meta("plant_count",plants);spawned+=plants
func prepare_focus(foot:Vector2i,vehicle:Vector2i)->void:
	if not enabled or DisplayServer.get_name()=="headless":return
	var wanted:Dictionary={};var radius:=1 if mobile else 2
	for id:int in data:
		@warning_ignore("integer_division")
		var cell:=Vector2i(id%40,id/40)
		for c:Vector2i in [foot,vehicle]:
			if absi(c.x-cell.x)<=radius and absi(c.y-cell.y)<=radius:wanted[id]=true
	for id:int in active.keys():
		if not wanted.has(id):
			var old:Node=active[id];spawned-=int(old.get_meta("plant_count"));remove_child(old);old.queue_free();active.erase(id)
	for id:int in wanted:
		if not active.has(id):show_sector(id)
func stats()->Dictionary:
	return {"active_sectors":active.size(),"active_procedural_plants":spawned,"source_sectors":data.size(),"physics_nodes":find_children("*","CollisionObject3D",true,false).size(),"mobile":mobile}

