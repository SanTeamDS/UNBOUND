extends RefCounted
## Exact metric ring parity. A small horizontal-bin index limits the scan to
## segments crossing the query's Z, while arithmetic remains scalar float64
## in query-local coordinates (not an approximate world-coordinate predicate).
const BIN_M:float=64.0
const EDGE_M:float=0.000001
var _points:PackedVector2Array
var _bins:Dictionary={}
func _init(points:PackedVector2Array)->void:
	_points=points
	if points.size()<3:return
	for i in points.size():
		var a:=points[(i+points.size()-1)%points.size()]
		var b:=points[i]
		var lo:=floori((minf(a.y,b.y)-EDGE_M)/BIN_M)
		var hi:=floori((maxf(a.y,b.y)+EDGE_M)/BIN_M)
		for k in range(lo,hi+1):
			if not _bins.has(k):_bins[k]=[]
			_bins[k].append(i)
func contains(point:Vector2)->bool:
	var n:=_points.size()
	if n<3:return false
	var k:=floori(float(point.y)/BIN_M)
	if not _bins.has(k):return false
	var px:float=point.x;var pz:float=point.y
	var inside:=false
	for i:int in _bins[k]:
		var a:=_points[(i+n-1)%n];var b:=_points[i]
		var ax:float=float(a.x)-px;var az:float=float(a.y)-pz
		var bx:float=float(b.x)-px;var bz:float=float(b.y)-pz
		var ex:float=bx-ax;var ez:float=bz-az
		var ll:float=ex*ex+ez*ez
		if ll>1e-15:
			var cross:float=ax*bz-az*bx
			var dot:float=-(ax*ex+az*ez)
			if cross*cross<=EDGE_M*EDGE_M*ll and dot>=0.0 and dot<=ll:return true
		if (az>0.0)!=(bz>0.0):
			var x_at:float=ax+(bx-ax)*(-az)/(bz-az)
			if x_at>0.0:inside=not inside
	return inside
