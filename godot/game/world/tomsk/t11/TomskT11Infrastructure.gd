extends Node3D
const T19PropLibrary=preload("res://game/world/tomsk/t19/TomskT19Props.gd")
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## Independent visual-only T11 Tomsk layer. Master flag plus optional night socket lighting.
const DATA := "res://game/world/tomsk/t11/TomskT11Data.json.gz"
const CELL := 256.0
const NEAR := 455.0
const NIGHT_RANGE := 55.0
var cells: Dictionary = {}
var active: Dictionary = {}
var wanted: Dictionary = {}
var queue: Array[String] = []
var models: Dictionary = {}
var materials: Dictionary = {}
var night_pool: Array[OmniLight3D] = []
var night_requested := false
var focus := Vector3.ZERO
var last_a := Vector3(INF,INF,INF)
var last_b := Vector3(INF,INF,INF)
var lamp_last := Vector3(INF,INF,INF)
var night_state := false
var enabled := false
var errors := 0

func _ready() -> void:
	name = "TomskT11Infrastructure"
	var args := RuntimeFlags.args()
	enabled = args.has("--tomsk-t11-infrastructure")
	if not enabled:
		set_process(false)
		return
	var f := FileAccess.open(DATA,FileAccess.READ)
	if not f:
		errors+=1; push_error("T11 missing dataset: "+DATA);set_process(false);return
	var raw := f.get_buffer(f.get_length()).decompress_dynamic(48*1024*1024,FileAccess.COMPRESSION_GZIP)
	var j: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not j is Dictionary or j.get("version")!=1 or not j.get("cells") is Dictionary:
		errors+=1;push_error("T11 invalid dataset");set_process(false);return
	cells=j.cells
	for k: String in ["signal","give_way","stop","stop_marker","bus_shelter"]:
		if args.has("--tomsk-t19-props"):
			models[k]=T19PropLibrary.mesh(k,false)
			models[k+":far"]=T19PropLibrary.mesh(k,true)
		else:models[k]=make_model(k)
	night_requested=args.has("--tomsk-t11-night") and args.has("--tomsk-t9-urban-fill")

func mat(col: String) -> StandardMaterial3D:
	if not materials.has(col):
		var m:=StandardMaterial3D.new();m.albedo_color=Color(col);m.roughness=.83
		m.cull_mode=BaseMaterial3D.CULL_DISABLED
		materials[col]=m
	return materials[col]

func bucket(b: Dictionary,col:String)->SurfaceTool:
	if not b.has(col):
		var st:=SurfaceTool.new();st.begin(Mesh.PRIMITIVE_TRIANGLES);st.set_material(mat(col));b[col]=st
	return b[col]

func box(b:Dictionary,col:String,position_m:Vector3,size_m:Vector3) -> void:
	var mesh:=BoxMesh.new();mesh.size=size_m
	bucket(b,col).append_from(mesh,0,Transform3D(Basis.IDENTITY,position_m))
func pole(b:Dictionary,pos:Vector3,h:float,rad:float)->void:
	var m:=CylinderMesh.new();m.height=h;m.top_radius=rad*.85;m.bottom_radius=rad;m.radial_segments=8;m.rings=0
	bucket(b,"788087").append_from(m,0,Transform3D(Basis.IDENTITY,pos+Vector3.UP*h*.5))
func panel(b:Dictionary,col:String,cy:float,z:float,r:float,count:int,start:float)->void:
	var st:=bucket(b,col)
	for i in count:
		for a in [start+TAU*(i+1)/count,start+TAU*i/count,INF]:
			var p:=Vector3(0,cy,z) if is_inf(a) else Vector3(cos(a)*r,cy+sin(a)*r,z)
			st.set_normal(Vector3.BACK);st.add_vertex(p)
func oct_text(b:Dictionary)->void:
	# Hand-built STOP legend; no external font or texture.
	var font:Dictionary={"S":[Vector2(1,1),Vector2(0,1),Vector2(0,.5),Vector2(1,.5),Vector2(1,0),Vector2(0,0)],"T":[Vector2(0,1),Vector2(1,1),Vector2(.5,1),Vector2(.5,0)],"O":[Vector2(0,0),Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,0)],"P":[Vector2(0,0),Vector2(0,1),Vector2(1,1),Vector2(1,.45),Vector2(0,.45)]}
	for i in 4:
		var pts:Array=font["STOP"[i]]
		for j in range(pts.size()-1):
			var a:Vector2=pts[j]*Vector2(.089,.146);var d:Vector2=pts[j+1]*Vector2(.089,.146)-a
			var bm:=BoxMesh.new();bm.size=Vector3(d.length()+.01,.018,.006)
			var pos:=Vector3(-.235+i*.123+a.x+d.x*.5,2.52+a.y+d.y*.5,.030)
			bucket(b,"f9f8ed").append_from(bm,0,Transform3D(Basis(Vector3.BACK,d.angle()),pos))
func make_model(k:String)->ArrayMesh:
	var b:Dictionary={}
	if k=="bus_shelter":
		# Sheltered curb-facing kiosk. Slim posts, back rails, pitched-edge canopy, timetable, bench.
		for x in [-1.52,1.52]:
			for z in [-1.51,-.14]:pole(b,Vector3(x,0,z),2.34,.045)
		box(b,"7a8584",Vector3(0,2.37,-.82),Vector3(3.55,.105,1.62))
		box(b,"2f676c",Vector3(0,2.31,-.02),Vector3(3.53,.125,.09))
		for y in [.27,.86,1.51]:box(b,"99a7a5",Vector3(0,y,-1.50),Vector3(3.04,.046,.048))
		box(b,"916c49",Vector3(-.28,.48,-1.15),Vector3(2.07,.075,.37))
		for x in [-1.12,.55]:pole(b,Vector3(x,0,-1.12),.45,.045)
		box(b,"e6e2cb",Vector3(1.15,1.45,-1.44),Vector3(.44,.67,.06))
		for y in [1.32,1.46,1.6]:box(b,"526b72",Vector3(1.15,y,-1.405),Vector3(.30,.025,.012))
	elif k=="stop_marker":
		pole(b,Vector3.ZERO,2.65,.052)
		box(b,"245181",Vector3(0,2.41,0),Vector3(.48,.62,.082))
		box(b,"edf1e9",Vector3(0,2.43,.045),Vector3(.345,.44,.012))
		for y in [2.31,2.39,2.50]:box(b,"395571",Vector3(0,y,.054),Vector3(.25,.029,.012))
	elif k=="signal":
		pole(b,Vector3.ZERO,3.54,.085)
		box(b,"31373a",Vector3(0,3.16,0),Vector3(.36,.88,.25))
		for i in 3:
			panel(b,["713c38","77643f","395646"][i],3.43-i*.27,.133,.106,12,0)
			box(b,"343a3c",Vector3(0,3.55-i*.27,.182),Vector3(.28,.034,.18))
	else:
		pole(b,Vector3.ZERO,2.55,.058)
		if k=="give_way":
			panel(b,"ae3935",2.63,.012,.48,3,-PI*.5)
			panel(b,"f4f3e7",2.63,.020,.348,3,-PI*.5)
		else:
			panel(b,"edece2",2.59,.012,.42,8,PI/8.)
			panel(b,"b73935",2.59,.020,.384,8,PI/8.);oct_text(b)
	var out:=ArrayMesh.new()
	for st:SurfaceTool in b.values():st.commit(out)
	return out

func cell_distance(key:String,v:Vector3)->float:
	var xz:=key.split(":");var c:=(Vector2(float(xz[0]),float(xz[1]))+Vector2(.5,.5))*CELL
	var a:Vector2=(Vector2(v.x,v.z)-c).abs()-Vector2.ONE*CELL*.5
	return Vector2(maxf(0.,a.x),maxf(0.,a.y)).length()
func prepare_focus(foot:Vector3,other:Vector3)->void:
	if not enabled or cells.is_empty():return
	focus=foot
	if last_a.distance_to(foot)<32.0 and last_b.distance_to(other)<32.0:return
	last_a=foot;last_b=other;wanted.clear();queue.clear()
	for p in [foot,other]:
		var lo:Vector2i=Vector2i(((Vector2(p.x,p.z)-Vector2.ONE*NEAR)/CELL).floor())
		var hi:Vector2i=Vector2i(((Vector2(p.x,p.z)+Vector2.ONE*NEAR)/CELL).floor())
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1):
				var key:="%d:%d"%[x,z]
				if cells.has(key) and cell_distance(key,p)<NEAR:wanted[key]=true
	for k in active.keys():
		if not wanted.has(k):
			var n:Node=active[k];remove_child(n);n.queue_free();active.erase(k)
	for k:String in wanted:
		if not active.has(k):queue.append(k)
	queue.sort_custom(func(a:String,b:String)->bool:return minf(cell_distance(a,foot),cell_distance(a,other))<minf(cell_distance(b,foot),cell_distance(b,other)))
	if RuntimeFlags.args().has("--tomsk-t19-props"):
		for key:String in active:
			for n:Node in active[key].get_children():
				if n is MultiMeshInstance3D:
					var desired:Mesh=_t19_mesh(str(n.name),key)
					if n.multimesh.mesh!=desired:n.multimesh.mesh=desired
func _t19_mesh(k:String,key:String)->Mesh:
	if models.has(k+":far") and minf(cell_distance(key,last_a),cell_distance(key,last_b))>=175.:
		return models[k+":far"]
	return models[k]

func load_cell(key:String)->void:
	var host:=Node3D.new();host.name="T11_"+key.replace(":","_");add_child(host);active[key]=host
	var mark:Dictionary={};var groups:Dictionary={}
	for r:Array in cells[key]:
		var k:String=r[1]
		if k=="t9_light_socket":continue
		if k.begins_with("zebra"):
			for face:Array in r[6]:
				var color:="e5ae38" if int(face[0])==1 else "ede9d8"
				var st:=bucket(mark,color)
				for i in range(2,face.size()-1):
					for j in [1,i,i+1]:
						var v:Array=face[j];st.set_normal(Vector3.UP);st.add_vertex(Vector3(r[2]+v[0],v[1],r[4]+v[2]))
		else:
			if not groups.has(k):groups[k]=[]
			groups[k].append(Transform3D(Basis(Vector3.UP,r[5]),Vector3(r[2],r[3],r[4])))
	if not mark.is_empty():
		var surf:=ArrayMesh.new()
		for st:SurfaceTool in mark.values():st.commit(surf)
		var mn:=MeshInstance3D.new();mn.name="DrapedPaint";mn.mesh=surf;mn.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;host.add_child(mn)
	for k:String in groups:
		var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.mesh=_t19_mesh(k,key);mm.instance_count=groups[k].size()
		for i in mm.instance_count:mm.set_instance_transform(i,groups[k][i])
		var node:=MultiMeshInstance3D.new();node.name=k;node.multimesh=mm;host.add_child(node)
func set_night(on:bool)->void:
	night_requested=on and RuntimeFlags.args().has("--tomsk-t9-urban-fill")
func update_night()->void:
	if night_requested==night_state and focus.distance_to(lamp_last)<4.:return
	lamp_last=focus;night_state=night_requested
	if not night_requested:
		for l in night_pool:l.visible=false
		return
	var near:Array=[]
	var x:=floori(focus.x/CELL);var z:=floori(focus.z/CELL)
	for dx in range(-1,2):
		for dz in range(-1,2):
			for r:Array in cells.get("%d:%d"%[x+dx,z+dz],[]):
				if r[1]!="t9_light_socket":continue
				var v:=Vector3(r[2],r[3],r[4]);var ds:=v.distance_squared_to(focus)
				if ds<NIGHT_RANGE*NIGHT_RANGE:near.append([ds,v])
	near.sort_custom(func(a:Array,b:Array)->bool:return a[0]<b[0])
	while night_pool.size()<mini(near.size(),6):
		var l:=OmniLight3D.new();l.omni_range=15.;l.light_color=Color("#ffe3b5");l.light_energy=1.35;l.shadow_enabled=false;add_child(l);night_pool.append(l)
	for i in night_pool.size():
		var l:=night_pool[i];l.visible=i<near.size()
		if l.visible:l.position=near[i][1]
func _process(_delta:float)->void:
	if not enabled:return
	if not queue.is_empty():load_cell(queue.pop_front())
	if not is_inf(last_a.x):update_night()

func stats()->Dictionary:
	var inst:=0
	var paint:=0
	var visible_lamps:=0
	for host:Node in active.values():
		for n:Node in host.get_children():
			if n is MultiMeshInstance3D:inst+=n.multimesh.instance_count
			elif n is MeshInstance3D:paint+=1
	for l in night_pool:
		if l.visible:visible_lamps+=1
	return {"enabled":enabled,"cells":cells.size(),"active":active.size(),"pending":queue.size(),"instances":inst,"paint_batches":paint,"lights":visible_lamps,"errors":errors}
