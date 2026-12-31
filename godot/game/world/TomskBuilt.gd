extends "res://game/world/TomskIsland.gd"
## T4: same T3 terrain/hydrology, plus offline OSM whitebox sector streaming.
## Dry/flat and standalone T3 diagnostics use the unchanged base classes.
const Buildings=preload("res://game/world/tomsk/TomskBuildings.gd")
# OSM asphalt service way 136145230, verified dry, 10.9m car / 9.7m foot
# clearance to mapped footprints and ~1.2% local slope. The old origin was
# inside w136387950 after T4 (garage). No invented road or terrain edit.
const SAFE_XZ:=Vector2(-4.332,-10.427)
const SAFE_YAW:=0.01805
var buildings:Buildings
func _ready()->void:
	buildings=Buildings.new()
	add_child(buildings)
	super()
	var start:=gameplay_spawn()
	var foot:=start*Vector3(-2.2,0,1.10)
	prepare_focus(foot,start.origin)
func gameplay_spawn()->Transform3D:
	var p:=Vector3(SAFE_XZ.x,0,SAFE_XZ.y)
	p.y=height_at(p)+0.15
	return Transform3D(Basis(Vector3.UP,SAFE_YAW),p)
func prepare_focus(foot:Vector3,vehicle:Vector3)->void:
	super(foot,vehicle)
	if is_instance_valid(buildings) and buildings.is_inside_tree():
		buildings.prepare_focus(foot,vehicle)
