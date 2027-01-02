extends Resource
@export var tiles:Dictionary={}
const DIM=Vector2(19827.137455,21293.931121)
var cache:Dictionary={}
var order:Array[int]=[]
func tile(p:Vector2)->PackedByteArray:
	var c:=Vector2i((p/500.).floor())
	if c.x<0 or c.x>=40 or c.y<0 or c.y>=43:return PackedByteArray()
	var id:=c.y*40+c.x
	if not tiles.has(id):return PackedByteArray()
	if not cache.has(id):
		var raw:PackedByteArray=tiles[id].decompress(64548,FileAccess.COMPRESSION_DEFLATE)
		if raw.size()!=64548:return PackedByteArray()
		if order.size()>=8:cache.erase(order.pop_front())
		order.append(id);cache[id]=raw
	return cache[id]
func material_at(pos:Vector3)->String:
	var p:=Vector2(pos.x,pos.z)+DIM*.5
	var bytes:=tile(p)
	if bytes.is_empty():return "soil"
	var x:=floori(fposmod(p.x,500.)*.5);var z:=floori(fposmod(p.y,500.)*.5)
	return ["soil","hard","gravel","grass"][mini(3,bytes[z*250+x])]
func canopy_near(pos:Vector3)->Vector3:
	var pp:=Vector2(pos.x,pos.z)+DIM*.5;var binp:Vector2=(pp/15.625).floor()
	var best:=26.*26.;var result:=Vector3.INF
	for v in range(-2,3):
		for u in range(-2,3):
			var gp:Vector2=(binp+Vector2(u,v))*15.625
			var data:=tile(gp+Vector2.ONE*.01)
			if data.is_empty():continue
			var x:=floori(fposmod(gp.x+.01,500.)/15.625);var z:=floori(fposmod(gp.y+.01,500.)/15.625)
			var k:=62500+2*(32*z+x)
			if data[k]==0:continue
			var q:Vector2=gp+Vector2(data[k]-1,data[k+1]-1)*(15.625/254.)
			var d:=pp.distance_squared_to(q)
			if d<best:
				best=d;q-=DIM*.5;result=Vector3(q.x,pos.y+3.,q.y)
	return result
