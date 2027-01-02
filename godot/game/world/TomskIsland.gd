extends "res://game/world/TomskFlat.gd"
## T3: measured dry T2 land plus a bounded artificial outside apron and OSM
## hydrography. Water is not a collider, buoyancy/swimming are not in this stage.
const ISLAND = preload("res://game/world/tomsk/TomskIsland.tres")
const INDEX = preload("res://game/world/tomsk/TomskSurfaceIndex.tres")
const WATER_SHADER = preload("res://game/world/tomsk/IslandWater.gdshader")
const SHORE_DISTANCE = preload("res://game/world/tomsk/ShoreDistance.png")
const SEA := 5.0 # EGM2008 65m, deliberate fictional exterior datum.
const ECOLS := 42
const EROWS := 45
const FINE := 62.5
const FCOLS := ECOLS*8
const FROWS := EROWS*8
enum Surface {COAST,WATER,BANK}
const GROUP := 4
var _dry: PackedVector3Array
var _coast: PackedVector3Array
var _water: PackedVector3Array
var _bank: PackedVector3Array
var _coast_body := StaticBody3D.new()
var _coast_support: Dictionary = {}
var _coast_focus: Array = []
var _query_offsets: Array[PackedInt32Array] = []
var _query_refs: Array[PackedInt32Array] = []
var _wet_rings_cache: Dictionary = {}
var _shore_ring_index:RingIndex
var _wet_memo: Dictionary = {}
var _level_memo: Dictionary = {}
var _coast_shape_cache: Dictionary = {}
var _coast_shape_order: Array[Vector2i] = []
var _water_material: ShaderMaterial
var _ocean_material: ShaderMaterial
var _coast_material: ShaderMaterial
var _bank_material: ShaderMaterial

func _init() -> void:
	super(false)
	_dry=ISLAND.unpack(ISLAND.dry_compressed,ISLAND.dry_offsets[-1])
	_coast=ISLAND.unpack(ISLAND.coast_compressed,ISLAND.coast_offsets[-1])
	_water=ISLAND.unpack(ISLAND.water_compressed,ISLAND.water_offsets[-1])
	_bank=ISLAND.unpack(ISLAND.bank_compressed,ISLAND.bank_offsets[-1])
	for pair in [[INDEX.coast_offsets,INDEX.coast_refs],[INDEX.water_offsets,INDEX.water_refs],[INDEX.bank_offsets,INDEX.bank_refs]]:
		var offsets:PackedInt32Array=INDEX.unpack_offsets(pair[0],FCOLS*FROWS+1)
		assert(offsets.size()==FCOLS*FROWS+1)
		_query_offsets.append(offsets)
		_query_refs.append(INDEX.unpack_refs(pair[1],offsets[-1]))
	_coast_body.name="CoastSupport"
	_coast_body.collision_layer=33
	_coast_body.collision_mask=2
	_coast_body.set_meta("surface","dry")

func _ready() -> void:
	add_child(_coast_body)
	super()
	if DisplayServer.get_name()!="headless":
		_setup_water_and_coast()
	prepare_focus(Vector3.ZERO,Vector3.ZERO)

func _kind(id: int) -> int:
	return ISLAND.flags[id]

func _sector_faces(id: int) -> PackedVector3Array:
	if ISLAND.modified_tiles[id]!=0:
		return _dry.slice(ISLAND.dry_offsets[id],ISLAND.dry_offsets[id+1])
	return super(id)

static func ext_cell(point: Vector3) -> Vector2i:
	return Vector2i(((Vector2(point.x,point.z)+SIZE/2.0)/TILE).floor())+Vector2i.ONE

static func ext_valid(cell:Vector2i)->bool:
	return cell.x>=0 and cell.x<ECOLS and cell.y>=0 and cell.y<EROWS

static func ext_id(cell:Vector2i)->int:
	return cell.y*ECOLS+cell.x

# Immutable ring slices are cached by coarse tile, and exact XY results by a
# small bounded dictionary. One physics tick can reuse the same point 3–4 times.
func _rings(id:int)->Array:
	if _wet_rings_cache.has(id):return _wet_rings_cache[id]
	if _wet_rings_cache.size()>=48:_wet_rings_cache.clear()
	var result:=[]
	for k in range(ISLAND.wet_tile_offsets[id],ISLAND.wet_tile_offsets[id+1]):
		var ring:=ISLAND.wet_points.slice(ISLAND.wet_ring_offsets[k],ISLAND.wet_ring_offsets[k+1])
		if ring.size()<3:continue
		var lo:=ring[0];var hi:=ring[0]
		for v:Vector2 in ring:
			lo=lo.min(v);hi=hi.max(v)
		result.append([ISLAND.wet_roles[k],ring,lo,hi])
	_wet_rings_cache[id]=result
	return result

## Scalar float (64-bit) ray parity in query-local coordinates. The generic
## Geometry2D polygon predicate accepts dry points centimetres outside some
## large-coordinate river rings. A fixed micron tolerance on the actual edge
## avoids that false wet/unsafe state without moving any mapped boundary.
static func precise_ring_contains(point:Vector2,ring:PackedVector2Array)->bool:
	var n:=ring.size()
	if n<3:return false
	var px:float=point.x;var pz:float=point.y
	var ax:float=float(ring[n-1].x)-px;var az:float=float(ring[n-1].y)-pz
	var inside:=false
	for i in n:
		var bx:float=float(ring[i].x)-px;var bz:float=float(ring[i].y)-pz
		var ex:float=bx-ax;var ez:float=bz-az
		var ll:float=ex*ex+ez*ez
		if ll>1e-15:
			var cross:float=ax*bz-az*bx
			var dot:float=-(ax*ex+az*ez)
			if cross*cross<=1e-12*ll and dot>=0.0 and dot<=ll:return true
		if (az>0.0)!=(bz>0.0):
			var x_at:float=ax+(bx-ax)*(-az)/(bz-az)
			if x_at>0.0:inside=not inside
		ax=bx;az=bz
	return inside

func water_contains(point: Vector3) -> bool:
	var cell:=ext_cell(point)
	if not ext_valid(cell):return false
	var loc:=Vector2(point.x,point.z)
	if _wet_memo.has(loc):return _wet_memo[loc]
	var id:=ext_id(cell)
	var winding:=0
	for item:Array in _rings(id):
		var lo:Vector2=item[2];var hi:Vector2=item[3]
		if loc.x<lo.x or loc.x>hi.x or loc.y<lo.y or loc.y>hi.y:continue
		if precise_ring_contains(loc,item[1]):winding += 1 if item[0]==0 else -1
	var wet:=winding>0
	if _wet_memo.size()>=16:_wet_memo.clear()
	_wet_memo[loc]=wet
	return wet

func _height_in(point: Vector3,surface:Surface)->float:
	var loc:=Vector2(point.x,point.z)
	var cell:=Vector2i(((loc+SIZE/2.0+Vector2(TILE,TILE))/FINE).floor())
	if cell.x<0 or cell.x>=FCOLS or cell.y<0 or cell.y>=FROWS:return NAN
	var id:=cell.y*FCOLS+cell.x
	var offsets:PackedInt32Array=_query_offsets[surface]
	var refs:PackedInt32Array=_query_refs[surface]
	var verts:=_coast if surface==Surface.COAST else (_water if surface==Surface.WATER else _bank)
	for j in range(offsets[id],offsets[id+1]):
		var i:=refs[j]
		var aa:=verts[i];var bb:=verts[i+1];var cc:=verts[i+2]
		var a:=Vector2(aa.x,aa.z);var u:=Vector2(bb.x,bb.z)-a;var v:=Vector2(cc.x,cc.z)-a
		var den:=u.cross(v)
		if absf(den)<0.000001:continue
		var w:=loc-a
		var s:=w.cross(v)/den;var t:=u.cross(w)/den
		if s>=-0.00008 and t>=-0.00008 and s+t<=1.00008:
			return aa.y+s*(bb.y-aa.y)+t*(cc.y-aa.y)
	return NAN

## A water height is NOT a solid-land height. Return NAN for no actual intended
## terrain support rather than manufacturing a sea-level/old DSM floor.
func solid_height_at(point:Vector3)->float:
	if water_contains(point):return _height_in(point,Surface.BANK)
	if outside(point):return _height_in(point,Surface.COAST)
	var c:=tile_at(point)
	return NAN if _kind(c.y*COLS+c.x)==0 else super.height_at(point)

func height_at(point:Vector3)->float:
	return solid_height_at(point)

func _inland_water_height(point:Vector3)->float:
	var loc:=Vector2(point.x,point.z)
	if _level_memo.has(loc):return _level_memo[loc]
	var level:=_height_in(point,Surface.WATER)
	if _level_memo.size()>=16:_level_memo.clear()
	_level_memo[loc]=level
	return level

func unsafe_position(point: Vector3) -> bool:
	if water_contains(point):
		var level:=_inland_water_height(point)
		if is_nan(level):return true # no invisible floor in a malformed water cell
		if point.y>level+0.38:return false # future elevated bridges are safe
		var bank_y:=_height_in(point,Surface.BANK)
		# An exposed dry bank an actor actually stands on is not immersion,
		# even if the freeboard is below the general water guard margin.
		return is_nan(bank_y) or bank_y<=level+0.02 or point.y<bank_y-0.025
	if not outside(point):
		var c:=tile_at(point)
		return _kind(c.y*COLS+c.x)==0
	return is_nan(_height_in(point,Surface.COAST))

func fall_reference(point:Vector3)->float:
	if water_contains(point):
		var level:=_inland_water_height(point)
		var bank_y:=_height_in(point,Surface.BANK)
		if not is_nan(bank_y) and point.y>=bank_y-0.025:return bank_y
		return SEA if is_nan(level) else level
	var floor_y:=solid_height_at(point)
	return SEA if is_nan(floor_y) else floor_y

func water_height_at(point:Vector3)->float:
	if water_contains(point):return _inland_water_height(point)
	if outside(point):
		if _shore_ring_index==null:_shore_ring_index=RingIndex.new(ISLAND.shore_ring)
		if not _shore_ring_index.contains(Vector2(point.x,point.z)):return SEA
	return NAN

func prepare_focus(foot: Vector3, vehicle: Vector3) -> void:
	super(foot,vehicle)
	var pair:=[ext_cell(foot),ext_cell(vehicle)]
	if pair==_coast_focus:return
	_coast_focus=pair
	var wanted:={}
	for center:Vector2i in pair:
		for z in range(maxi(0,center.y-2),mini(EROWS,center.y+3)):
			for x in range(maxi(0,center.x-2),mini(ECOLS,center.x+3)):
				var cell:=Vector2i(x,z)
				var id:=ext_id(cell)
				if ISLAND.coast_offsets[id+1]>ISLAND.coast_offsets[id] or ISLAND.bank_offsets[id+1]>ISLAND.bank_offsets[id]:wanted[cell]=true
	for cell:Vector2i in wanted:
		if _coast_support.has(cell):continue
		var id:=ext_id(cell)
		var shape:ConcavePolygonShape3D
		if _coast_shape_cache.has(cell):
			shape=_coast_shape_cache[cell]
			_coast_shape_cache.erase(cell);_coast_shape_order.erase(cell)
		else:
			shape=ConcavePolygonShape3D.new()
			var faces:=_coast.slice(ISLAND.coast_offsets[id],ISLAND.coast_offsets[id+1])
			faces.append_array(_bank.slice(ISLAND.bank_offsets[id],ISLAND.bank_offsets[id+1]))
			shape.set_faces(faces)
		var part:=CollisionShape3D.new()
		part.shape=shape
		_coast_body.add_child(part)
		_coast_support[cell]=part
	for cell:Vector2i in _coast_support.keys():
		if wanted.has(cell):continue
		var old:CollisionShape3D=_coast_support[cell]
		_coast_shape_cache[cell]=old.shape
		_coast_shape_order.append(cell)
		var limit:=8 if (OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")) else 16
		while _coast_shape_order.size()>limit:_coast_shape_cache.erase(_coast_shape_order.pop_front())
		_coast_body.remove_child(old);old.queue_free()
		_coast_support.erase(cell)

func _mesh_chunks(verts:PackedVector3Array,offsets:PackedInt32Array,mat:Material,label:String,normals:bool,shadow:bool)->void:
	for gz in range(0,EROWS,GROUP):
		for gx in range(0,ECOLS,GROUP):
			var points:=PackedVector3Array()
			for z in range(gz,mini(gz+GROUP,EROWS)):
				for x in range(gx,mini(gx+GROUP,ECOLS)):
					var id:=ext_id(Vector2i(x,z))
					if offsets[id+1]>offsets[id]:points.append_array(verts.slice(offsets[id],offsets[id+1]))
			if points.is_empty():continue
			var arr:=[]
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX]=points
			var nn:=PackedVector3Array()
			nn.resize(points.size());nn.fill(Vector3.UP)
			arr[Mesh.ARRAY_NORMAL]=nn
			var raw:=ArrayMesh.new()
			raw.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
			var st:=SurfaceTool.new()
			st.create_from(raw,0)
			if normals:st.generate_normals()
			st.index()
			var mesh:=st.commit()
			mesh.surface_set_material(0,mat)
			var view:=MeshInstance3D.new()
			view.name="%s_%s_%s"%[label,gx,gz]
			view.mesh=mesh
			view.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow and not (OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(view)

func _setup_water_and_coast()->void:
	_coast_material=_rim_material.duplicate() as ShaderMaterial
	_coast_material.set_shader_parameter("physical_normals",true)
	_coast_material.set_shader_parameter("coast_level",SEA)
	_coast_material.set_shader_parameter("shore_damp",true)
	_bank_material=_rim_material.duplicate() as ShaderMaterial
	_bank_material.set_shader_parameter("physical_normals",true)
	_bank_material.set_shader_parameter("bank_damp",true)
	_mesh_chunks(_coast,ISLAND.coast_offsets,_coast_material,"Coast",true,true)
	_mesh_chunks(_bank,ISLAND.bank_offsets,_bank_material,"WetBank",true,false)
	_water_material=ShaderMaterial.new()
	_water_material.shader=WATER_SHADER
	_water_material.set_shader_parameter("ocean",false)
	_water_material.set_shader_parameter("shore_distance",SHORE_DISTANCE)
	_water_material.set_shader_parameter("wave_noise",GROUND)
	_ocean_material=_water_material.duplicate() as ShaderMaterial
	_ocean_material.set_shader_parameter("ocean",true)
	_mesh_chunks(_water,ISLAND.water_offsets,_water_material,"InlandWater",false,false)
	# Broad real geometric water surface below all measured dry land, not a new
	# rectangular terrain plate. There is deliberately no water collider.
	var sea:=MeshInstance3D.new()
	sea.name="ExteriorWater"
	var plane:=PlaneMesh.new()
	plane.size=Vector2(150000.0,150000.0)
	plane.material=_ocean_material
	sea.mesh=plane
	sea.position.y=SEA
	sea.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)

func set_water_weather(rain:float,night:bool)->void:
	for mat in [_water_material,_ocean_material]:
		if mat:
			mat.set_shader_parameter("rain",rain)
			mat.set_shader_parameter("night",night)

