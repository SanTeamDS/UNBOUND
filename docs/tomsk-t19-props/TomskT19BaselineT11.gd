extends SceneTree
const T11=preload("res://game/world/tomsk/t11/TomskT11Infrastructure.gd")
func _initialize()->void:
	var s:=T11.new();var d={}
	for k in ["signal","give_way","stop","stop_marker","bus_shelter"]:
		var m:=s.make_model(k);var a:=m.get_aabb();d[k]={"min":[a.position.x,a.position.y,a.position.z],"max":[a.end.x,a.end.y,a.end.z]}
	s.free();var out:=FileAccess.open("res://baseline-t11.json",FileAccess.WRITE);out.store_string(JSON.stringify(d,"  "));quit()
