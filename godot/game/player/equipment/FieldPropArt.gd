extends RefCounted
## Original fictional, sealed field-collection tokens, for display only.
## These are stylized one-piece ornamental shells: no real-world brand,
## working components, apertures, mechanisms or physical/gameplay collision.
## Local axes/anchors are the existing 55-bone *art* socket convention.
const GRAPHITE := Color("#272d30")
const SLATE := Color("#495652")
const DARK := Color("#171d20")
const TRIM := Color("#707a79")
const AMBER := Color("#8d7750")
const SIGNAL := Color("#a26438")
const JADE := Color("#34666b")
const GRIP := Color("#292b2d")
const PALE := Color("#aaa99d")
static var _cache: Dictionary = {}
var _surfaces: Array[SurfaceTool] = []
var _counts := PackedInt32Array([0,0])
var _parts: Array = []

static func get_mesh(mode: int) -> ArrayMesh:
	if _cache.has(mode):
		return _cache[mode] as ArrayMesh
	var maker := new()
	var result: ArrayMesh = maker._create(mode)
	_cache[mode]=result
	return result

func _material(name: String, satin: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name=name
	m.vertex_color_use_as_albedo=true
	m.albedo_color=Color.WHITE
	m.roughness=.39 if satin else .69
	m.metallic=.55 if satin else .12
	return m

func _start(material: Material) -> SurfaceTool:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	return st

func _tri(surface: int, a: Vector3,b: Vector3,c: Vector3,normal: Vector3,col: Color, normals: Array[Vector3] = []) -> void:
	var bb:=b
	var cc:=c
	var ns:Array=[normal,normal,normal] if normals.is_empty() else normals.duplicate()
	# Godot's visible face winding is clockwise. Explicit normals produce
	# crisp highlights; every triangle has a constant source-authored color.
	if (b-a).cross(c-a).dot(normal)>0.:
		bb=c;cc=b
		var tmp:Vector3=ns[1];ns[1]=ns[2];ns[2]=tmp
	var st:=_surfaces[surface]
	var points: Array[Vector3]=[a,bb,cc]
	for i in range(3):
		st.set_normal(ns[i])
		st.set_color(col.srgb_to_linear())
		st.add_vertex(points[i])
	_counts[surface]+=1

func _quad(surface:int,a:Vector3,b:Vector3,c:Vector3,d:Vector3,away:Vector3,col:Color)->void:
	var n:Vector3=(b-a).cross(c-a).normalized()
	if n.dot(away)<0.:n=-n
	_tri(surface,a,b,c,n,col)
	# Loft sides can be gently twisted; the second triangle uses its own
	# plane normal to preserve an actual sculpted taper, never a fake normal.
	var n2:Vector3=(c-a).cross(d-a).normalized()
	if n2.dot(away)<0.:n2=-n2
	_tri(surface,a,c,d,n2,col)

func _axis(axis:int,a:float,c1:float,c2:float)->Vector3:
	return Vector3(a,c1,c2) if axis==0 else Vector3(c1,a,c2)

# Sealed chamfered artistic profile. Each ring: coordinate along art axis,
# center in its two transverse axes, and visual cross-section half extents.
func _loft(label:String,surface:int,axis:int,stations:Array,col:Color,rounded:bool=false)->void:
	var rings:Array[PackedVector3Array]=[]
	var centers:=PackedVector3Array()
	var first:=_counts[surface]
	for s in stations:
		var c:=_axis(axis,s[0],s[1],s[2])
		centers.append(c)
		var h:float=s[3];var w:float=s[4]
		var cut:=minf(h,w)*.48
		var ring:=PackedVector3Array()
		if rounded:
			# Twelve-point softened, nearly rectangular outer silhouette.
			for i in range(12):
				var t:=TAU*float(i)/12.
				var q:=Vector2(signf(cos(t))*pow(absf(cos(t)),.48)*h,signf(sin(t))*pow(absf(sin(t)),.48)*w)
				ring.append(_axis(axis,s[0],s[1]+q.x,s[2]+q.y))
		else:
			for q:Vector2 in [Vector2(-h+cut,-w),Vector2(h-cut,-w),Vector2(h,-w+cut),Vector2(h,w-cut),Vector2(h-cut,w),Vector2(-h+cut,w),Vector2(-h,w-cut),Vector2(-h,-w+cut)]:
				ring.append(_axis(axis,s[0],s[1]+q.x,s[2]+q.y))
		rings.append(ring)
	var sides:=rings[0].size()
	for k in range(rings.size()-1):
		var mid:Vector3=(centers[k]+centers[k+1])*.5
		for i in range(sides):
			var j:=(i+1)%sides
			var a:=rings[k][i];var b:=rings[k][j];var c:=rings[k+1][j];var d:=rings[k+1][i]
			var away:Vector3=(a+b+c+d)*.25-mid
			if rounded:
				var n:Vector3=(b-a).cross(c-a).normalized()
				var n2:Vector3=(c-a).cross(d-a).normalized()
				if n.dot(away)<0.:n=-n
				if n2.dot(away)<0.:n2=-n2
				# Softened radial highlights, mild actual taper retained.
				var na:Vector3=n.lerp((a-centers[k]).normalized(),.50).normalized()
				var nb:Vector3=n.lerp((b-centers[k]).normalized(),.50).normalized()
				var nc:Vector3=n.lerp((c-centers[k+1]).normalized(),.50).normalized()
				var nd:Vector3=n2.lerp((d-centers[k+1]).normalized(),.50).normalized()
				_tri(surface,a,b,c,n,col,[na,nb,nc])
				_tri(surface,a,c,d,n2,col,[na,nc,nd])
			else:_quad(surface,a,b,c,d,away,col)
	var axis_normal:=Vector3.RIGHT if axis==0 else Vector3.UP
	for j in range(1,sides-1):
		_tri(surface,rings[0][0],rings[0][j],rings[0][j+1],-axis_normal,col)
		var last:=rings.size()-1
		_tri(surface,rings[last][0],rings[last][j],rings[last][j+1],axis_normal,col)
	_parts.append({"label":label,"surface":surface,"first_triangle":first,"triangles":_counts[surface]-first})

func _ribbon(label:String,surface:int,axis:int,a:float,b:float,c1:float,c2:float,h:float,w:float,col:Color)->void:
	var bevel:=minf((b-a)*.16,minf(h,w)*.40)
	_loft(label,surface,axis,[[a,c1,c2,h*.80,w*.82],[a+bevel,c1,c2,h,w],[b-bevel,c1,c2,h,w],[b,c1,c2,h*.80,w*.82]],col)

func _hand_grip()->void:
	# Sculpted artistic grip is fitted to the *actual visible* curled hand
	# surface. Its center is slightly displaced from the bone marker because
	# the socket is a skin/contact reference, not the center of the palm.
	_loft("soft_grip",0,1,[[-.055,-.017,.009,.009,.008],[-.046,-.020,.008,.012,.010],[-.024,-.017,-.005,.013,.010],[.015,-.015,-.009,.013,.010],[.035,-.015,-.006,.012,.009],[.046,-.024,-.016,.009,.006],[.058,-.026,-.019,.008,.006],[.079,-.017,-.018,.011,.010]],GRIP)
	_ribbon("lower_seal",1,1,-.059,-.051,-.017,.009,.010,.009,TRIM)
	# Subtle color bands are embossed on the visible outer heel only.
	for k in range(3):
		_ribbon("grip_inlay",0,1,-.042+k*.018,-.039+k*.018,-.009,-.010,.006,.003,DARK)

func _compact()->void:
	_hand_grip()
	# Short, low, sculpted exterior. Stronger lower silhouette and dark,
	# contrasting ornamental armor panels; all components remain solid.
	_loft("compact_main",0,0,[[-.176,.099,0.,.012,.013],[-.166,.100,0.,.026,.022],[-.113,.104,0.,.030,.025],[-.055,.104,0.,.029,.025],[.027,.101,0.,.025,.023],[.058,.094,0.,.014,.016]],GRAPHITE,true)
	_loft("compact_lower_keel",0,0,[[-.164,.080,0.,.006,.016],[-.149,.080,0.,.012,.021],[-.114,.083,0.,.012,.023],[-.101,.088,0.,.005,.020]],DARK)
	_loft("compact_upper_inlay",0,0,[[-.148,.125,0.,.005,.017],[-.120,.132,0.,.007,.021],[-.037,.130,0.,.006,.020],[.026,.119,0.,.003,.015]],SLATE,true)
	for side:float in [-1.,1.]:
		_loft("compact_side",0,0,[[-.151,.101,side*.020,.009,.003],[-.123,.103,side*.024,.017,.003],[-.049,.104,side*.025,.016,.003],[.019,.101,side*.023,.008,.003]],DARK)
		# Deliberate shallow embossed color seams, not functional hardware.
		_ribbon("compact_edge_crease",1,0,-.139,-.043,.114,side*.027,.0015,.0012,TRIM)
		_ribbon("compact_decorative_stroke",1,0,-.121,-.091,.108,side*.028,.003,.0015,AMBER)
		_ribbon("compact_status_inlay",1,0,-.079,-.052,.108,side*.028,.003,.0014,JADE)
		_ribbon("compact_rear_panel",0,0,-.025,.018,.104,side*.025,.007,.002,SLATE)
	_ribbon("compact_end_collar",1,0,-.179,-.168,.099,0.,.015,.014,TRIM)
	_ribbon("compact_sealed_accent",1,0,-.183,-.177,.099,0.,.007,.008,AMBER)

func _long()->void:
	_hand_grip()
	# A more substantial elongated exterior housing with a real, narrowed
	# contact waist. The hand-adjacent section retains its measured envelope.
	_loft("long_front_shell",0,0,[[-.459,.094,.004,.014,.013],[-.448,.097,.005,.025,.023],[-.415,.096,.008,.028,.024],[-.401,.092,.012,.024,.021],[-.388,.090,.017,.016,.014]],GRAPHITE,true)
	_loft("support_satin_waist",1,0,[[-.388,.090,.017,.016,.014],[-.353,.088,.018,.014,.012],[-.307,.087,.018,.014,.013]],TRIM,true)
	_loft("long_rear_shell",0,0,[[-.307,.087,.018,.014,.013],[-.279,.091,.012,.019,.017],[-.231,.104,.003,.031,.026],[-.125,.109,0.,.037,.031],[-.052,.105,0.,.032,.029],[.026,.099,0.,.025,.023],[.099,.089,0.,.014,.018]],GRAPHITE,true)
	_loft("long_lower_cladding",0,0,[[-.261,.079,.002,.006,.014],[-.236,.079,.001,.010,.022],[-.153,.080,0.,.013,.028],[-.071,.082,0.,.010,.025],[-.043,.088,0.,.005,.020]],DARK)
	_loft("long_upper_cladding",0,0,[[-.260,.119,.002,.006,.018],[-.223,.134,0.,.010,.025],[-.122,.145,0.,.007,.027],[-.055,.135,0.,.007,.025],[.021,.120,0.,.004,.017]],SLATE,true)
	for side:float in [-1.,1.]:
		_loft("long_side_cladding",0,0,[[-.238,.106,side*.023,.011,.004],[-.209,.116,side*.027,.016,.004],[-.125,.119,side*.031,.017,.004],[-.071,.111,side*.029,.009,.003]],DARK)
		_ribbon("long_edge_crease",1,0,-.223,-.103,.126,side*.031,.0016,.0012,TRIM)
		_ribbon("long_decorative_stroke",1,0,-.207,-.176,.120,side*.033,.003,.0015,AMBER)
		_ribbon("long_status_inlay",1,0,-.164,-.136,.120,side*.034,.003,.0015,JADE)
	_ribbon("long_end_collar",1,0,-.462,-.450,.095,.004,.016,.015,TRIM)
	_ribbon("long_sealed_accent",1,0,-.467,-.460,.095,.004,.008,.008,AMBER)

func _blunt()->void:
	_hand_grip()
	# A swept, elongated ceremonial training insert with a rounded solid
	# end, layered dark ceramic face, and a continuous satin outer rim.
	_loft("blunt_insert",1,1,[[.071,-.014,-.011,.016,.013],[.090,-.014,-.007,.024,.018],[.125,-.021,-.006,.030,.018],[.183,-.027,-.004,.027,.016],[.230,-.034,-.002,.019,.013],[.247,-.038,0.,.009,.009]],TRIM,true)
	_loft("blunt_front_face",0,1,[[.097,-.015,.014,.012,.003],[.136,-.022,.015,.021,.004],[.183,-.027,.015,.017,.004],[.221,-.033,.013,.008,.003]],GRAPHITE)
	_loft("blunt_back_face",0,1,[[.097,-.015,-.025,.012,.003],[.136,-.022,-.026,.021,.004],[.183,-.027,-.023,.017,.004],[.221,-.033,-.018,.008,.003]],GRAPHITE)
	_ribbon("blunt_ornamental_crease",1,1,.122,.200,-.024,.020,.002,.0012,JADE)
	_ribbon("blunt_ornamental_crease",1,1,.122,.200,-.024,-.031,.002,.0012,JADE)
	_ribbon("blunt_collar",1,1,.073,.088,-.014,-.009,.020,.014,AMBER)

func _create(mode:int)->ArrayMesh:
	_surfaces=[_start(_material("FieldToken_Composite",false)),_start(_material("FieldToken_SatinInlay",true))]
	match mode:
		1:_compact()
		2:_long()
		3:_blunt()
	var mesh:=ArrayMesh.new()
	for st in _surfaces:
		st.index()
		st.commit(mesh)
	mesh.resource_name="UNBOUND_Original_Field_Token_%d"%mode
	mesh.set_meta("art_pieces",_parts)
	return mesh
