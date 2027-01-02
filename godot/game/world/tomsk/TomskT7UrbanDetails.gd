extends Node3D
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## Streaming visual-only OSM courtyards and marker models. No physics bodies.
var surfaces:Dictionary={}
var props:Dictionary={}
var active:Dictionary={}
var mats:Dictionary={}
var mobile:=false
var enabled:=false
var _greenery:Node3D
var fence_mat:ShaderMaterial
var trunk: CylinderMesh
var crown: SphereMesh
var box: BoxMesh
func _ready()->void:
	name="TomskT7UrbanDetails"
	enabled=RuntimeFlags.args().has("--tomsk-t7-urban-details")
	mobile=OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget") or RenderingServer.get_current_rendering_method()=="mobile"
	if not enabled:return
	if RuntimeFlags.args().has("--tomsk-t7-greenery"):
		_greenery=preload("res://game/world/tomsk/TomskT7ProceduralGreenery.gd").new();add_child(_greenery)
	var a:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7Courtyards.json"));var b:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7UrbanProps.json"));assert(a is Dictionary and b is Dictionary)
	for k:String in a:surfaces[int(k)]=a[k]
	if RuntimeFlags.args().has("--tomsk-t7-forest-floor") and RuntimeFlags.args().has("--tomsk-t7-greenery"):
		var floor_raw:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7ForestFloor.json"));assert(floor_raw is Dictionary)
		for k:String in floor_raw:
			var id:=int(k)
			if not surfaces.has(id):surfaces[id]={}
			assert(not surfaces[id].has("forest_floor"));surfaces[id]["forest_floor"]=floor_raw[k]["forest_floor"]
		mats.forest_floor=material("#ffffff",preload("res://game/world/tomsk/TomskT7ForestFloor.png"))
	for k:String in b:props[int(k)]=b[k]
	mats.asphalt=material("#ffffff",preload("res://game/world/tomsk/TomskT7Asphalt.png"));mats.paving=material("#ffffff",preload("res://game/world/tomsk/TomskT7Paving.png"))
	mats.concrete=material("#ffffff",preload("res://game/world/tomsk/TomskT7Concrete.png"));mats.grass=material("#ffffff",preload("res://game/world/tomsk/TomskT7Grass.png"))
	mats.gravel=material("#ffffff",preload("res://game/world/tomsk/TomskT7Gravel.png"));mats.earth=material("#ffffff",preload("res://game/world/tomsk/TomskT7Earth.png"))
	mats.parking_generic=material("#898b83",null);mats.sport_grass=material("#65864f",null);mats.sport_red=material("#a16758",null)
	mats.wood=material("#76523c",null);mats.metal=material("#3d4244",null);mats.tree=material("#69523b",null);mats.leaves=material("#577642",null);mats.hedge=material("#536b3c",null)
	fence_mat=ShaderMaterial.new();fence_mat.shader=preload("res://game/world/tomsk/TomskT7UrbanFence.gdshader")
	trunk=CylinderMesh.new();trunk.top_radius=.38;trunk.bottom_radius=.55;trunk.height=1.;trunk.radial_segments=7;trunk.rings=1
	crown=SphereMesh.new();crown.radius=.5;crown.height=1.;crown.radial_segments=9;crown.rings=5
	box=BoxMesh.new();box.size=Vector3.ONE
func material(c:String,tex:Texture2D)->StandardMaterial3D:
	var m:=StandardMaterial3D.new();m.albedo_color=Color(c);m.albedo_texture=tex;m.roughness=1.;m.cull_mode=BaseMaterial3D.CULL_DISABLED
	return m
func origin(id:int)->Vector3:
	@warning_ignore("integer_division")
	var z:=id/40
	return Vector3(float(id%40)*500.-19827.137455*.5,0,float(z)*500.-21293.931121*.5)
func mesh_node(parent:Node3D,mesh:ArrayMesh,m:Material,n:String)->void:
	var v:=MeshInstance3D.new();v.name=n;v.mesh=mesh;v.material_override=m;v.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;parent.add_child(v)
func multi(parent:Node3D,m:Mesh,mat:Material,ts:Array[Transform3D],n:String)->void:
	if ts.is_empty():return
	var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.mesh=m;mm.instance_count=ts.size()
	for i in ts.size():mm.set_instance_transform(i,ts[i])
	var v:=MultiMeshInstance3D.new();v.name=n;v.multimesh=mm;v.material_override=mat;v.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if mobile else GeometryInstance3D.SHADOW_CASTING_SETTING_ON;parent.add_child(v)
func xf(p:Vector3,yaw:float,sc:Vector3)->Transform3D:return Transform3D(Basis(Vector3.UP,yaw)*Basis.from_scale(sc),p)
func show_sector(id:int)->void:
	var o:=origin(id);var parent:=Node3D.new();parent.name="UrbanDetail_%04d"%id;parent.position=o;add_child(parent);active[id]=parent
	var g:Dictionary=surfaces.get(id,{})
	for k:String in g:
		var d:Dictionary=g[k];var raw:=Marshalls.base64_to_raw(str(d.blob)).decompress(int(d.raw_bytes),FileAccess.COMPRESSION_DEFLATE)
		var nv:=int(d.vertices);var ni:=int(d.indices);assert(raw.size()==nv*12+ni*4)
		var xyz:=raw.slice(0,nv*12).to_float32_array();var ii:=raw.slice(nv*12).to_int32_array();var pts:=PackedVector3Array();var uv:=PackedVector2Array();var norms:=PackedVector3Array();pts.resize(nv);uv.resize(nv);norms.resize(nv);norms.fill(Vector3.UP)
		for j in nv:
			pts[j]=Vector3(xyz[j*3],xyz[j*3+1],xyz[j*3+2]);uv[j]=Vector2(pts[j].x+o.x,pts[j].z+o.z)/3.2
		var arr:=[];arr.resize(Mesh.ARRAY_MAX);arr[Mesh.ARRAY_VERTEX]=pts;arr[Mesh.ARRAY_NORMAL]=norms;arr[Mesh.ARRAY_TEX_UV]=uv;arr[Mesh.ARRAY_INDEX]=ii
		var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr);mesh_node(parent,mesh,mats[k],"Surface_"+k)
	var pp:Dictionary=props.get(id,{})
	var tt:Array[Transform3D]=[];var cc:Array[Transform3D]=[];var bench_wood:Array[Transform3D]=[];var bench_metal:Array[Transform3D]=[];var hh:Array[Transform3D]=[]
	for q:Array in pp.get("tree",[]):
		var pos:=Vector3(float(q[0]),float(q[1]),float(q[2]))-o;var h:=float(q[3]);tt.append(xf(pos+Vector3.UP*h*.30,0.,Vector3(.32,h*.60,.32)))
		cc.append(xf(pos+Vector3.UP*h*.67,0.,Vector3(h*.53,h*.60,h*.53)));cc.append(xf(pos+Vector3(h*.10,h*.81,-h*.07),.3,Vector3(h*.38,h*.38,h*.38)))
	for q:Array in pp.get("bench",[]):
		var pos:=Vector3(float(q[0]),float(q[1]),float(q[2]))-o;var yaw:=float(q[4]);var rot:=Basis(Vector3.UP,yaw)
		bench_wood.append(xf(pos+Vector3.UP*.47,yaw,Vector3(1.55,.085,.48)))
		bench_wood.append(xf(pos+rot*Vector3(0,.82,.22),yaw,Vector3(1.55,.32,.075)))
		for z in [-.15,.15]:
			for x in [-.57,.57]:bench_metal.append(xf(pos+rot*Vector3(x,.23,z),yaw,Vector3(.075,.46,.075)))
	for q:Array in pp.get("hedge",[]):
		var a:=Vector3(float(q[0]),float(q[1]),float(q[2]))-o;var b:=Vector3(float(q[3]),float(q[4]),float(q[5]))-o;var d:=b-a;var h:=float(q[6]);hh.append(xf((a+b)*.5+Vector3.UP*h*.5,atan2(d.x,d.z),Vector3(.52,h,Vector2(d.x,d.z).length()+.06)))
	multi(parent,trunk,mats.tree,tt,"Trunks");multi(parent,crown,mats.leaves,cc,"Crowns");multi(parent,box,mats.wood,bench_wood,"BenchWood");multi(parent,box,mats.metal,bench_metal,"BenchMetal");multi(parent,box,mats.hedge,hh,"Hedges")
	var fp:=PackedVector3Array();var fu:=PackedVector2Array();var fn:=PackedVector3Array()
	for q:Array in pp.get("fence",[]):
		var a:=Vector3(float(q[0]),float(q[1]),float(q[2]))-o;var b:=Vector3(float(q[3]),float(q[4]),float(q[5]))-o;var h:=float(q[6]);var c:=a+Vector3.UP*h;var d:=b+Vector3.UP*h;var L:=Vector2(b.x-a.x,b.z-a.z).length();var n:Vector3=(b-a).cross(Vector3.UP).normalized()
		for v:Vector3 in [a,c,b,b,c,d]:fp.append(v);fn.append(n)
		for uv:Vector2 in [Vector2(0,0),Vector2(0,1),Vector2(L,0),Vector2(L,0),Vector2(0,1),Vector2(L,1)]:fu.append(uv)
	if fp.size()>0:
		var arr:=[];arr.resize(Mesh.ARRAY_MAX);arr[Mesh.ARRAY_VERTEX]=fp;arr[Mesh.ARRAY_NORMAL]=fn;arr[Mesh.ARRAY_TEX_UV]=fu;var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr);mesh_node(parent,mesh,fence_mat,"MappedFences")
func prepare_focus(foot:Vector2i,vehicle:Vector2i)->void:
	if not enabled or DisplayServer.get_name()=="headless":return
	if _greenery!=null:_greenery.call("prepare_focus",foot,vehicle)
	var all:Dictionary={}
	for k:int in surfaces:all[k]=true
	for k:int in props:all[k]=true
	var wanted:Dictionary={};var radius:=1 if mobile else 2
	for id:int in all:
		@warning_ignore("integer_division")
		var cell:=Vector2i(id%40,id/40)
		for c:Vector2i in [foot,vehicle]:
			if absi(c.x-cell.x)<=radius and absi(c.y-cell.y)<=radius:wanted[id]=true
	for id:int in active.keys():
		if not wanted.has(id):
			var old:Node=active[id];remove_child(old);old.queue_free();active.erase(id)
	for id:int in wanted:
		if not active.has(id):show_sector(id)
func stats()->Dictionary:
	var n:=0
	for child:Node in find_children("*","CollisionObject3D",true,false):n+=1
	return {"active_sectors":active.size(),"physics_nodes":n,"surface_sources":surfaces.size(),"prop_sources":props.size()}
