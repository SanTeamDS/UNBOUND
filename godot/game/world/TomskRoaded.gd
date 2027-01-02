extends "res://game/world/TomskBuilt.gd"
## T5: single support surface for dry roads and explicitly provisional bridge.
## Baseline T3/T4 resources remain immutable. The bridge patch replaces its
## intersected dry triangles and adds the engineered deck to the SAME body.
const Roads=preload("res://game/world/tomsk/TomskRoads.gd")
const BRIDGE=preload("res://game/world/tomsk/TomskBridgeData.tres")
const PROVISIONAL_BRIDGE_EDGE:=2095 # OSM way 28527500, Aptekarsky; not surveyed
var roads:Roads
var urban_fill:Node3D
var late_layers:Node3D
var urban_details=preload("res://game/world/tomsk/TomskT7UrbanDetails.gd").new()
var ml_buildings=preload("res://game/world/tomsk/TomskT7ExtraBuildingsVisual.gd").new()
var street_detail=preload("res://game/world/tomsk/TomskT7StreetDetail.gd").new()
var _t7_patch=preload("res://game/world/tomsk/TomskT7PatchRuntime.gd").new()
var _bridge_sector:Dictionary={}
var _patch:PackedVector3Array
var _deck:PackedVector3Array
var _deck_refs:Dictionary={}
const DECK_CELL:=2.0
func _init()->void:
	super()
	_t7_patch.load_patch()
	_patch=BRIDGE.unpack(BRIDGE.patch_compressed,BRIDGE.patch_offsets[-1])
	_deck=BRIDGE.unpack(BRIDGE.deck_compressed,BRIDGE.deck_offsets[-1])
	for i in BRIDGE.tile_ids.size():_bridge_sector[BRIDGE.tile_ids[i]]=i
	assert(_patch.size()==BRIDGE.patch_offsets[-1] and _deck.size()==BRIDGE.deck_offsets[-1])
	for j in range(0,_deck.size(),3):
		var a:=Vector2(_deck[j].x,_deck[j].z);var b:=Vector2(_deck[j+1].x,_deck[j+1].z);var c:=Vector2(_deck[j+2].x,_deck[j+2].z)
		var lo:=Vector2i((a.min(b).min(c)/DECK_CELL).floor())
		var hi:=Vector2i((a.max(b).max(c)/DECK_CELL).floor())
		for z in range(lo.y,hi.y+1):
			for x in range(lo.x,hi.x+1):
				var key:=Vector2i(x,z)
				if not _deck_refs.has(key):_deck_refs[key]=[]
				_deck_refs[key].append(j)
func _ready()->void:
	roads=Roads.new()
	if not _bridge_sector.is_empty():roads.provisional_bridge_edge_ids.append(PROVISIONAL_BRIDGE_EDGE)
	add_child(roads)
	add_child(street_detail)
	add_child(ml_buildings)
	add_child(urban_details)
	if RuntimeFlags.args().has("--tomsk-t9-urban-fill"):
		urban_fill=load("res://game/world/tomsk/TomskT9UrbanFill.gd").new()
		add_child(urban_fill)
	if RuntimeFlags.args().has("--tomsk-t10-streets") or RuntimeFlags.args().has("--tomsk-t10-yards") or RuntimeFlags.args().has("--tomsk-t11-infrastructure") or RuntimeFlags.args().has("--tomsk-t15-geometry") or RuntimeFlags.args().has("--tomsk-t15-visual") or RuntimeFlags.args().has("--tomsk-t18-yards"):
		late_layers=load("res://game/world/tomsk/TomskT10T13Layers.gd").new()
		add_child(late_layers)
	super()
func _kind(id:int)->int:
	if _t7_patch.faces.has(id):return 2
	if _bridge_sector.has(id):return 2
	return super(id)
func _visual_sector_faces(id:int)->PackedVector3Array:
	if _t7_patch.visual_faces.has(id):return _t7_patch.visual_faces[id]
	return _sector_faces(id)
func _sector_faces(id:int)->PackedVector3Array:
	if _t7_patch.faces.has(id):return _t7_patch.faces[id]
	if _bridge_sector.has(id):
		var i:int=_bridge_sector[id]
		return _patch.slice(BRIDGE.patch_offsets[i],BRIDGE.patch_offsets[i+1])
	return super(id)
func bridge_height_at(point:Vector3)->float:
	var tile:=tile_at(point);var id:=tile.y*COLS+tile.x
	if not _bridge_sector.has(id):return NAN
	var pos:=Vector2(point.x,point.z)
	var key:=Vector2i((pos/DECK_CELL).floor())
	for j:int in _deck_refs.get(key,[]):
		var va:=_deck[j];var vb:=_deck[j+1];var vc:=_deck[j+2]
		var a:=Vector2(va.x,va.z);var u:=Vector2(vb.x,vb.z)-a;var v:=Vector2(vc.x,vc.z)-a
		var den:=u.cross(v)
		if absf(den)<0.0000001:continue
		var w:=pos-a;var s:=w.cross(v)/den;var t:=u.cross(w)/den
		if s>=-0.00004 and t>=-0.00004 and s+t<=1.00004:return va.y+s*(vb.y-va.y)+t*(vc.y-va.y)
	return NAN
func solid_height_at(point:Vector3)->float:
	var c:=tile_at(point)
	var id:=c.y*COLS+c.x
	if _t7_patch.faces.has(id):return _t7_patch.height_at(id,point)
	var h:=bridge_height_at(point)
	return super(point) if is_nan(h) else h
func fall_reference(point:Vector3)->float:
	var h:=bridge_height_at(point)
	if not is_nan(h) and point.y>=h-.65:return h
	# Below an elevated bridge preserve the original water/ground reset logic.
	return super(point)
func bridge_stats()->Dictionary:
	return {"provisional":true,"patch_sectors":_bridge_sector.size(),"deck_triangles":_deck.size()/3,"source_way":28527500 if not _bridge_sector.is_empty() else 0,"surface":"one T5-specific replacement terrain support collider","surveyed":false}
func prepare_focus(foot:Vector3,vehicle:Vector3)->void:
	if _t7_patch.lazy_index:
		var f:=tile_at(foot);var v:=tile_at(vehicle)
		_t7_patch.warm_sector(f.y*COLS+f.x);_t7_patch.warm_sector(v.y*COLS+v.x)
	super(foot,vehicle)
	if is_instance_valid(roads) and roads.is_inside_tree():
		roads.prepare_focus(foot,vehicle)
	if is_instance_valid(street_detail) and street_detail.is_inside_tree():street_detail.prepare_focus(tile_at(foot),tile_at(vehicle))
	if is_instance_valid(ml_buildings) and ml_buildings.is_inside_tree():ml_buildings.prepare_focus(tile_at(foot),tile_at(vehicle))
	if is_instance_valid(urban_details) and urban_details.is_inside_tree():urban_details.prepare_focus(tile_at(foot),tile_at(vehicle))
	if is_instance_valid(urban_fill) and urban_fill.is_inside_tree():urban_fill.prepare_focus(foot,vehicle)
	if is_instance_valid(late_layers) and late_layers.is_inside_tree():late_layers.prepare_focus(foot,vehicle)
