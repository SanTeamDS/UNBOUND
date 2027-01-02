extends RefCounted
## QA-only, present only in isolated T7 test project. The ordinary World path
## does not load any experimental data without --tomsk-t7-patch.
var faces:Dictionary={}
var refs:Dictionary={}
const BIN:float=8.0
func load_patch()->void:
	if not OS.get_cmdline_user_args().has("--tomsk-t7-patch"):return
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7Terrain.json"))
	assert(data is Dictionary and data.size()==2)
	for key:String in data:
		var id:=int(key)
		var count:=int(data[key].count)
		var bytes:=Marshalls.base64_to_raw(str(data[key].blob)).decompress(count*12,FileAccess.COMPRESSION_DEFLATE).to_float32_array()
		assert(bytes.size()==count*3 and count%3==0)
		var points:=PackedVector3Array()
		points.resize(count)
		for j in count:points[j]=Vector3(bytes[j*3],bytes[j*3+1],bytes[j*3+2])
		faces[id]=points
		var spatial:Dictionary={}
		for j in range(0,count,3):
			var a:=Vector2(points[j].x,points[j].z)
			var b:=Vector2(points[j+1].x,points[j+1].z)
			var c:=Vector2(points[j+2].x,points[j+2].z)
			var lo:=Vector2i((a.min(b).min(c)/BIN).floor())
			var hi:=Vector2i((a.max(b).max(c)/BIN).floor())
			for z in range(lo.y,hi.y+1):
				for x in range(lo.x,hi.x+1):
					var bin:=Vector2i(x,z)
					if not spatial.has(bin):spatial[bin]=[]
					spatial[bin].append(j)
		refs[id]=spatial
func height_at(id:int,p:Vector3)->float:
	var f:PackedVector3Array=faces[id]
	var spatial:Dictionary=refs[id]
	var bin:=Vector2i((Vector2(p.x,p.z)/BIN).floor())
	for j:int in spatial.get(bin,[]):
		var a:=f[j];var b:=f[j+1];var c:=f[j+2]
		# Scalar float arithmetic avoids independent short-vector truncation.
		var ux:float=float(b.x)-float(a.x);var uz:float=float(b.z)-float(a.z)
		var vx:float=float(c.x)-float(a.x);var vz:float=float(c.z)-float(a.z)
		var wx:float=float(p.x)-float(a.x);var wz:float=float(p.z)-float(a.z)
		var den:=ux*vz-uz*vx
		if absf(den)<1e-12:continue
		var s:float=(wx*vz-wz*vx)/den;var t:float=(ux*wz-uz*wx)/den
		if s>=-0.00001 and t>=-0.00001 and s+t<=1.00001:return float(a.y)+s*(float(b.y)-float(a.y))+t*(float(c.y)-float(a.y))
	return NAN

