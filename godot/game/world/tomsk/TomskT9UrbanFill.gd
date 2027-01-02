extends Node3D
const T19PropLibrary=preload("res://game/world/tomsk/t19/TomskT19Props.gd")
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## T9: visual-only 256m packed cells, deterministic canopy/street furniture, no collision.
## Original trees/shrubs and grass; permissively licensed GLB furnishing; no BeamNG stock assets.
const ROOT="res://game/world/tomsk/"
const ASSET=ROOT+"t9assets/"
const DIM=Vector2(19827.137455,21293.931121)
const CELL=256.
var enabled:=false
var late_excluded:Dictionary={}
var mobile:=false
var data:Dictionary={}
var pack:FileAccess
var active:Dictionary={}
var pending:Array[String]=[]
var wanted:Dictionary={}
var focus_a:=Vector3.ZERO
var focus_b:=Vector3.ZERO
var focus_ready:=false
var mesh_by:Dictionary={}
const T17PlantModels=preload("res://game/world/tomsk/TomskT17Plants.gd")
var _t17_plants:T17PlantModels
var asset_mesh:Dictionary={}
var grass_img:Image
var grass_node:MultiMeshInstance3D
var grass_key:=Vector2i(-999999,-999999)
var grass_clock:=0.
var grass_model:ArrayMesh
var plan_a:=Vector2(INF,INF)
var plan_b:=Vector2(INF,INF)
var loaded_count:=0
var visual_count:=0
var verge_visual_count:=0
var errors:=0
var peak_cell_us:=0
var mat_bark:StandardMaterial3D
var mat_leaf:StandardMaterial3D
var mat_grass:StandardMaterial3D
func _ready()->void:
	name="TomskT9UrbanFill"
	enabled=RuntimeFlags.args().has("--tomsk-t9-urban-fill")
	if not enabled:set_process(false);return
	var integrate:=RuntimeFlags.args().has("--tomsk-t10-streets") or RuntimeFlags.args().has("--tomsk-t10-yards")
	if integrate:
		var source:Variant=JSON.parse_string(FileAccess.get_file_as_string(ROOT+"TomskT10T13T9Excluded.json"))
		if source is Array:
			for id:String in source:late_excluded[id]=true
	var yard_t18:=RuntimeFlags.args().has("--tomsk-t18-yards")
	if yard_t18:
		var extra:Variant=JSON.parse_string(FileAccess.get_file_as_string(ROOT+"TomskT18T9Excluded.json"))
		if extra is Array:
			for id:String in extra:late_excluded[id]=true
	mobile=OS.has_feature("mobile") or RenderingServer.get_current_rendering_method()=="mobile" or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")
	var meta:Variant=JSON.parse_string(FileAccess.get_file_as_string(ROOT+"TomskT9Cells.index.json"))
	if not meta is Dictionary or int(meta.get("schema_version",0))!=1:errors+=1;set_process(false);return
	data=meta.cells;pack=FileAccess.open(ROOT+"TomskT9Cells.pack",FileAccess.READ)
	if pack==null:errors+=1;set_process(false);return
	if DisplayServer.get_name()=="headless":set_process(false);return
	mat_bark=StandardMaterial3D.new();mat_bark.albedo_color=Color("#655139");mat_bark.roughness=1.
	mat_leaf=StandardMaterial3D.new();mat_leaf.albedo_color=Color.WHITE;mat_leaf.vertex_color_use_as_albedo=true;mat_leaf.roughness=1.;mat_leaf.cull_mode=BaseMaterial3D.CULL_DISABLED
	mat_grass=StandardMaterial3D.new();mat_grass.albedo_color=Color.WHITE;mat_grass.vertex_color_use_as_albedo=true;mat_grass.roughness=1.;mat_grass.cull_mode=BaseMaterial3D.CULL_DISABLED
	if RuntimeFlags.args().has("--tomsk-t17-vegetation"):
		var helper=preload("res://game/world/tomsk/TomskT17Plants.gd").new()
		if helper.load_plants(mobile):
			_t17_plants=helper
			for key:String in helper.models:mesh_by[key]=helper.models[key]
		else:
			errors+=1;push_warning("T17 vegetation pack rejected, using existing T9 models")
	if _t17_plants==null:
		for typ:String in ["tree","pine","shrub"]:
			mesh_by[typ+":near"]=plant_mesh(typ,false)
			mesh_by[typ+":far"]=plant_mesh(typ,true)
	var files={"street_lamp":"bne_lamp_eu_steel","bench":"unbound_park_bench","fence_wood":"bne_fr_fence_wood","fence_iron":"bne_fr_fence_iron","fence_mesh":"bne_fr_fence_mesh"}
	for k:String in files:
		var basename:String=files[k]
		var m:ArrayMesh
		if RuntimeFlags.args().has("--tomsk-t19-props"):
			m=T19PropLibrary.mesh(k,false)
			var far:=T19PropLibrary.mesh(k,true)
			if far!=null:asset_mesh[k+":far"]=far
		if m==null:m=load_glb(ASSET+basename+".glb")
		if m!=null:asset_mesh[k]=m
		else:errors+=1;push_warning("T9 missing authorized asset "+basename)
	grass_img=RuntimeFlags.mask_image(ROOT+(("TomskT18GreenMobile.png" if mobile else "TomskT18Green.png") if yard_t18 else (("TomskT10T13GreenMobile.png" if mobile else "TomskT10T13Green.png") if integrate else ("TomskT9GreenMobile.png" if mobile else "TomskT9Green.png"))))
	if grass_img==null or grass_img.is_empty():errors+=1
	grass_model=mesh_by["grass:0:near"] if _t17_plants!=null else grass_mesh();mesh_by["verge_grass:near"]=grass_model
	grass_node=MultiMeshInstance3D.new();grass_node.name="Groundcover";grass_node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;grass_node.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF;add_child(grass_node)
func append_surface(out:ArrayMesh,mesh:Mesh,transform:Transform3D)->void:
	for s in mesh.get_surface_count():
		var st:=SurfaceTool.new();st.begin(Mesh.PRIMITIVE_TRIANGLES);st.append_from(mesh,s,transform);st.set_material(mesh.surface_get_material(s));st.commit(out)
func collect(n:Node3D,relative:Transform3D,out:ArrayMesh)->void:
	var tr:=relative*n.transform
	if n is MeshInstance3D and n.mesh!=null:append_surface(out,n.mesh,tr)
	for ch:Node in n.get_children():
		if ch is Node3D:collect(ch,tr,out)
func load_glb(path:String)->ArrayMesh:
	var n:Node
	if FileAccess.file_exists(path):
		var d:=GLTFDocument.new();var s:=GLTFState.new()
		if d.append_from_file(path,s)!=OK:return null
		n=d.generate_scene(s)
	else:
		var imported:=load(path) as PackedScene
		if imported!=null:n=imported.instantiate()
	if n==null:return null
	var out:=ArrayMesh.new();if n is Node3D:collect(n,Transform3D.IDENTITY,out)
	n.free();return out if out.get_surface_count()>0 else null
func primitive(st:SurfaceTool,m:PrimitiveMesh,p:Vector3,s:Vector3,angle:float=0.)->void:
	st.append_from(m,0,Transform3D(Basis(Vector3.UP,angle)*Basis.from_scale(s),p))
func branch(st:SurfaceTool,m:PrimitiveMesh,a:Vector3,b:Vector3,width:float)->void:
	var v:=b-a;var up:=v.normalized();var x:=up.cross(Vector3.FORWARD).normalized()
	if x.length_squared()<.001:x=Vector3.RIGHT
	var z:=x.cross(up).normalized();var t:=Transform3D(Basis(x*width,up*v.length(),z*width),(a+b)*.5)
	st.append_from(m,0,t)
func plant_mesh(typ:String,far:bool)->ArrayMesh:
	var arr:=ArrayMesh.new();var bark:=SurfaceTool.new();bark.begin(Mesh.PRIMITIVE_TRIANGLES);var crown:=SurfaceTool.new();crown.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cyl:=CylinderMesh.new();cyl.top_radius=.20;cyl.bottom_radius=.5;cyl.height=1.;cyl.radial_segments=5 if far else 7;cyl.rings=0
	var ball:=SphereMesh.new();ball.radius=.5;ball.height=1.;ball.radial_segments=5 if far else 9;ball.rings=2 if far else 5
	var cone:=CylinderMesh.new();cone.top_radius=.035;cone.bottom_radius=.5;cone.height=1.;cone.radial_segments=5 if far else 8;cone.rings=0
	if typ=="tree":
		branch(bark,cyl,Vector3.ZERO,Vector3(0,.82,0),.052)
		var n:=4 if far else 8
		for i in n:
			var a:=TAU*float(i)/n+.17;var r:=.135+.035*sin(a*3.);var yy:=.65+.08*cos(a*2.7)
			var p:=Vector3(cos(a)*r,yy,sin(a)*r);branch(bark,cyl,Vector3(0,.39+float(i%3)*.07,0),p,.019)
			primitive(crown,ball,p,Vector3(.32,.33+.04*cos(a),.28),a)
		primitive(crown,ball,Vector3(-.018,.86,.021),Vector3(.37,.28,.34),.2)
	elif typ=="pine":
		branch(bark,cyl,Vector3.ZERO,Vector3(0,.91,0),.043)
		for i in (3 if far else 5):
			var f:=float(i)/float(2 if far else 4);var s:=.44*(1.-f*.65);primitive(crown,cone,Vector3(.008*sin(i),.48+f*.42,.009*cos(i)),Vector3(s,.36-f*.12,s),float(i)*.27)
	else:
		for i in (3 if far else 5):
			var a:=TAU*float(i)/float(3 if far else 5);primitive(crown,ball,Vector3(cos(a)*.21,.36+.06*sin(a*2.),sin(a)*.17),Vector3(.58,.71,.46),a)
		primitive(crown,ball,Vector3(0,.65,0),Vector3(.75,.63,.69))
	if typ!="shrub":bark.set_material(mat_bark);bark.commit(arr)
	crown.set_material(mat_leaf);crown.commit(arr);return arr
func cell_center(key:String)->Vector2:
	var parts:=key.split(":");return (Vector2(float(parts[0]),float(parts[1]))+Vector2(.5,.5))*CELL
func dist_cell(key:String,p:Vector3)->float:
	var c:=cell_center(key);var d:Vector2=(Vector2(p.x,p.z)-c).abs()-Vector2.ONE*CELL*.5
	return Vector2(maxf(d.x,0.),maxf(d.y,0.)).length()
func prepare_focus(a:Vector3,b:Vector3)->void:
	if not enabled or pack==null or DisplayServer.get_name()=="headless":return
	focus_a=a;focus_b=b;focus_ready=true
	var pa:=Vector2(a.x,a.z);var pb:=Vector2(b.x,b.z)
	if pa.distance_to(plan_a)<32. and pb.distance_to(plan_b)<32.:return
	plan_a=pa;plan_b=pb
	wanted.clear();var radius:=650. if mobile else 1280.
	for p:Vector3 in [a,b]:
		var lo:Vector2i=Vector2i((Vector2(p.x,p.z)-Vector2.ONE*radius)/CELL-Vector2.ONE);var hi:Vector2i=Vector2i((Vector2(p.x,p.z)+Vector2.ONE*radius)/CELL+Vector2.ONE)
		for z in range(lo.y,hi.y+1):
			for x in range(lo.x,hi.x+1):
				var key:="%d:%d"%[x,z]
				if not data.has(key):continue
				var d:=minf(dist_cell(key,a),dist_cell(key,b))
				if d>radius:continue
				var tier:=0 if d<300. else 1 if d<550. else 2 if d<900. else 3
				if mobile:tier=mini(3,tier+1)
				if not wanted.has(key) or tier<int(wanted[key]):wanted[key]=tier
	for key:String in active.keys():
		if not wanted.has(key):drop(key)
	pending.clear()
	for key:String in wanted:
		if not active.has(key) or int(active[key].get_meta("tier"))!=int(wanted[key]):pending.append(key)
	pending.sort_custom(func(x:String,y:String):return minf(dist_cell(x,a),dist_cell(x,b))<minf(dist_cell(y,a),dist_cell(y,b)))
func drop(key:String)->void:
	var n:Node3D=active[key];visual_count-=int(n.get_meta("count",0));verge_visual_count-=int(n.get_meta("verge_count",0));remove_child(n);n.queue_free();active.erase(key)
func cell_rows(key:String)->Array:
	var ref:Array=data[key];pack.seek(int(ref[0]));var bytes:=pack.get_buffer(int(ref[1]));var raw:=bytes.decompress_dynamic(20*1024*1024,FileAccess.COMPRESSION_GZIP)
	var v:Variant=JSON.parse_string(raw.get_string_from_utf8())
	if not v is Array or v.size()!=int(ref[2]):errors+=1;return []
	return v
func batch(parent:Node3D,m:Mesh,rows:Array[Transform3D],colors:Array[Color],shadows:bool)->void:
	if rows.is_empty():return
	var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.use_colors=not colors.is_empty();mm.mesh=m;mm.instance_count=rows.size()
	for i in rows.size():
		mm.set_instance_transform(i,rows[i]);if mm.use_colors:mm.set_instance_color(i,colors[i])
	var n:=MultiMeshInstance3D.new();n.multimesh=mm;n.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF;n.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;parent.add_child(n)
func show_cell(key:String,tier:int)->void:
	var t0:=Time.get_ticks_usec();var rs:=cell_rows(key);var center:=cell_center(key);var o:=Vector3(center.x,0,center.y);var p:=Node3D.new();p.name="T9Cell_"+key.replace(":","_");p.position=o
	var by:Dictionary={};var colors:Dictionary={};var count:=0;var vc:=0;var threshold:=pow(.5,tier)
	for r:Array in rs:
		if late_excluded.has(r[0]):continue
		var kind:String=r[1];var plant:=kind in ["tree","pine","shrub","verge_grass"]
		if kind=="verge_grass" and tier!=0:continue
		if plant and float(r[8])>=threshold:continue
		if not plant and tier>1:continue
		if not plant and not asset_mesh.has(kind):continue
		var mesh_key:=kind+(":near" if tier==0 else ":far") if plant else kind
		if tier>0 and asset_mesh.has(kind+":far"):mesh_key=kind+":far"
		if plant and _t17_plants!=null:mesh_key=_t17_plants.key_for(kind,str(r[0]),tier)
		var scale:=Vector3.ONE*float(r[5]) if plant else Vector3.ONE;var yaw:=float(r[6]);var pos:=Vector3(float(r[2]),float(r[3])+.015,float(r[4]))-o
		if kind.begins_with("fence"):
			scale=Vector3(float(r[5])/2.2,1.,1.);yaw-=PI*.5
		elif kind=="street_lamp":yaw=PI*.5-yaw
		elif kind=="bench":yaw=-yaw
		if not by.has(mesh_key):by[mesh_key]=[];colors[mesh_key]=[]
		by[mesh_key].append(Transform3D(Basis(Vector3.UP,yaw)*Basis.from_scale(scale),pos))
		if plant:
			var c:=Color("#4d743f") if kind=="tree" else Color("#365b3d") if kind=="pine" else Color("#6a8848") if kind=="verge_grass" else Color("#638541");var tone:=float(r[7]);colors[mesh_key].append(_t17_plants.tone(kind,tone) if _t17_plants!=null else Color(c.r*tone,c.g*tone,c.b*tone))
		count+=1
		if kind=="verge_grass":vc+=1
	for k:String in by:
		var xfs:Array[Transform3D]=[];xfs.assign(by[k]);var cs:Array[Color]=[];cs.assign(colors[k]);var mesh:Mesh=mesh_by.get(k,asset_mesh.get(k,null))
		if mesh!=null:batch(p,mesh,xfs,cs,not mobile and tier==0 and not k.begins_with("shrub"))
	p.set_meta("count",count);p.set_meta("verge_count",vc);p.set_meta("tier",tier);if active.has(key):drop(key)
	add_child(p);active[key]=p;loaded_count+=1;visual_count+=count;verge_visual_count+=vc;peak_cell_us=maxi(peak_cell_us,Time.get_ticks_usec()-t0)
func grass_mesh()->ArrayMesh:
	var st:=SurfaceTool.new();st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var a:=TAU*i/5.;var dir:=Vector3(cos(a),0,sin(a));var tangent:=Vector3(-dir.z,0,dir.x);var root:=dir*.06
		st.add_vertex(root-tangent*.022);st.add_vertex(root+tangent*.022);st.add_vertex(root+dir*.11+Vector3.UP*(.20+.035*(i%3)))
	st.generate_normals();st.set_material(mat_grass);return st.commit()
func update_grass()->void:
	if grass_img==null or grass_img.is_empty() or not focus_ready:return
	var a:=focus_a;var key:=Vector2i(floori(a.x/12.),floori(a.z/12.));if grass_key==key:return
	grass_key=key;var r:=27. if mobile else 48.;var spacing:=1.6 if mobile else 1.15
	var o:=Vector3(key.x*12.,0,key.y*12.);var size:=grass_img.get_size();var list:Array[Transform3D]=[];var colors:Array[Color]=[];var world:Node=get_parent()
	var minx:=floori((o.x-r)/spacing);var maxx:=ceili((o.x+r)/spacing);var minz:=floori((o.z-r)/spacing);var maxz:=ceili((o.z+r)/spacing)
	for z in range(minz,maxz+1):
		for x in range(minx,maxx+1):
			var seed:=int(hash(Vector2i(x,z))) & 0x7fffffff;var h:=float(seed%1000)/1000.;var hx:=float((seed/1000)%1000)/1000.;var px:=(float(x)+.4*(h-.5))*spacing;var pz:=(float(z)+.4*(hx-.5))*spacing
			if Vector2(px-o.x,pz-o.z).length_squared()>r*r:continue
			var uv:=Vector2(px,pz)/DIM+Vector2(.5,.5);if uv.x<=0. or uv.x>=1. or uv.y<=0. or uv.y>=1.:continue
			var m:=grass_img.get_pixel(clampi(int(uv.x*size.x),0,size.x-1),clampi(int(uv.y*size.y),0,size.y-1)).r
			if m<.52:continue
			var hh:float=world.solid_height_at(Vector3(px,0,pz));if not is_finite(hh):continue
			var s:=.55+h*.62;var grass_scale:Vector3=Vector3(s,s,s)
			if _t17_plants!=null:grass_scale=Vector3(s*(.74+.26*hx),s*(.65+.35*hx),s*(.75+.25*h))
			list.append(Transform3D(Basis(Vector3.UP,h*TAU)*Basis.from_scale(grass_scale),Vector3(px,hh+.01,pz)))
			colors.append(_t17_plants.tone("verge_grass",.82+hx*.36) if _t17_plants!=null else Color("#678749").lerp(Color("#b0a86a"),hx*.55))
	var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.use_colors=true;mm.mesh=grass_model;mm.instance_count=list.size()
	for i in list.size():mm.set_instance_transform(i,list[i]);mm.set_instance_color(i,colors[i])
	grass_node.multimesh=mm
func _process(delta:float)->void:
	if not pending.is_empty():
		var key:String=pending.pop_front();if wanted.has(key):show_cell(key,int(wanted[key]))
	grass_clock+=delta
	if grass_clock>.4 and pending.size()<8:grass_clock=0.;update_grass()
func stats()->Dictionary:
	return {"ready":pack!=null,"source_cells":data.size(),"active_cells":active.size(),"visual_objects":visual_count,"narrow_verge_clumps":verge_visual_count,"grass_clumps":grass_node.multimesh.instance_count if grass_node!=null and grass_node.multimesh!=null else 0,"loaded_cells":loaded_count,"pending":pending.size(),"errors":errors,"peak_cell_us":peak_cell_us,"physics_nodes":find_children("*","CollisionObject3D",true,false).size(),"licensed_furniture_meshes":asset_mesh.size()}


