extends SceneTree
const P=preload("res://game/world/tomsk/t19/TomskT19Props.gd")
var err:=0
func _initialize()->void:call_deferred("go")
func go()->void:
	var rows=[]
	for k in P.TYPES:
		var near:=P.mesh(k,false);var far:=P.mesh(k,true)
		if near==null or far==null or near.get_surface_count()==0 or far.get_surface_count()==0:printerr("Missing ",k);err+=1;continue
		var vals=[]
		for m in [near,far]:
			var tris:=0;var bad:=0
			for i in m.get_surface_count():
				var a:Array=m.surface_get_arrays(i);var v:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var n:PackedVector3Array=a[Mesh.ARRAY_NORMAL];var col:PackedColorArray=a[Mesh.ARRAY_COLOR]
				tris+=floori(v.size()/3.)
				for j in range(0,v.size(),3):
					var normal:Vector3=-(v[j+1]-v[j]).cross(v[j+2]-v[j])
					if not v[j].is_finite() or not v[j+1].is_finite() or not v[j+2].is_finite() or col.size()!=v.size() or normal.length_squared()<1e-14 or normal.dot(n[j])<=0.:bad+=1
			var aabb:AABB=m.get_aabb()
			vals.append({"triangles":tris,"surfaces":m.get_surface_count(),"min":[aabb.position.x,aabb.position.y,aabb.position.z],"max":[aabb.end.x,aabb.end.y,aabb.end.z],"invalid_triangles":bad})
			if bad!=0 or tris<=0:err+=1
		if int(vals[1].triangles)>=int(vals[0].triangles):err+=1;printerr("Bad LOD ",k)
		if P.mesh(k,false)!=near or P.mesh(k,true)!=far:err+=1
		rows.append({"kind":k,"near":vals[0],"far":vals[1]})
	var out:=FileAccess.open("res://mesh-report.json",FileAccess.WRITE);out.store_string(JSON.stringify({"models":rows,"errors":err},"  "))
	print("T19 types=",rows.size()," cache=",P.cache.size()," errors=",err);quit(1 if err else 0)
