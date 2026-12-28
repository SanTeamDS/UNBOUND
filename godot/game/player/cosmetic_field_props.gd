extends RefCounted
## Purely ornamental, inert field equipment shells. Local positions match the anchor's authored palm sockets.
## All bevels, inserts and embossed details in each shell share a single vertex-color PBR surface.
const INK=Color(.085,.12,.15)
const PAINT=Color(.265,.325,.345)
const EDGE=Color(.47,.52,.52)
const CORD=Color(.16,.125,.095)
const BRASS=Color(.61,.43,.20)
const SIGNAL=Color(.74,.295,.12)
const GLASS=Color(.12,.58,.64)
var verts:=PackedVector3Array()
var norms:=PackedVector3Array()
var colors:=PackedColorArray()
func tri(a:Vector3,b:Vector3,c:Vector3,col:Color,center:Vector3)->void:
 var n:Vector3=(b-a).cross(c-a).normalized()
 if n.length_squared()<.9:return
 if n.dot((a+b+c)/3.-center)<0.:tri(a,c,b,col,center);return
 for v:Vector3 in [a,c,b]:verts.append(v);norms.append(n);colors.append(col.srgb_to_linear())
# A sealed soft-cornered prism, with independent profile stations and deliberate edge break.
# Each station = (axial coordinate, center in second dimension, half-height, half-width).
func shell(stations:Array,axis:int,mat:Color,offset:Vector3=Vector3.ZERO)->void:
 var rings:Array=[];var center:=Vector3.ZERO
 for s:Vector4 in stations:
  var ring:Array[Vector3]=[]
  var e:=minf(s.z,s.w)*.46
  for d:Vector2 in [Vector2(s.z,s.w-e),Vector2(s.z-e,s.w),Vector2(-s.z+e,s.w),Vector2(-s.z,s.w-e),Vector2(-s.z,-s.w+e),Vector2(-s.z+e,-s.w),Vector2(s.z-e,-s.w),Vector2(s.z,-s.w+e)]:
   var p:=Vector3(s.x,s.y+d.x,d.y) if axis==0 else Vector3(s.y+d.x,s.x,d.y)
   ring.append(p+offset);center+=p+offset
  rings.append(ring)
 center/=float(stations.size()*8)
 for k in range(rings.size()-1):
  for j in 8:
   var a:Vector3=rings[k][j];var b:Vector3=rings[k][(j+1)%8];var c:Vector3=rings[k+1][(j+1)%8];var d:Vector3=rings[k+1][j]
   tri(a,b,c,mat,center);tri(a,c,d,mat,center)
 for k in [0,rings.size()-1]:
  for j in range(1,7):tri(rings[k][0],rings[k][j],rings[k][j+1],mat,center)
func ribbon(a:float,b:float,y:float,h:float,w:float,c:Color,axis:int=0,offset:Vector3=Vector3.ZERO)->void:
 var bevel:=minf((b-a)*.16,minf(h,w)*.35)
 shell([Vector4(a,y,h*.82,w*.84),Vector4(a+bevel,y,h,w),Vector4(b-bevel,y,h,w),Vector4(b,y,h*.82,w*.84)],axis,c,offset)
func handle(height:float)->void:
 shell([Vector4(-height*.50,.016,.018,.014),Vector4(-height*.41,.016,.021,.018),Vector4(.005,.007,.023,.019),Vector4(height*.52,-.003,.022,.017)],1,CORD)
 for n in 5:
  var y:float=lerpf(-height*.4,height*.35,n/5.)
  ribbon(y,y+.0035,lerpf(.015,0.,n/5.),.022,.019,INK,1)
func build(parent:Node3D,mode:int)->void:
 verts.clear();norms.clear();colors.clear()
 handle(.122)
 match mode:
  1:
   shell([Vector4(-.153,.071,.016,.013),Vector4(-.143,.072,.022,.019),Vector4(-.068,.073,.023,.021),Vector4(.014,.068,.025,.021),Vector4(.030,.064,.017,.017)],0,PAINT)
   ribbon(-.137,-.127,.072,.023,.020,BRASS)
   ribbon(-.110,-.049,.092,.004,.014,INK)
   for z in [-.0205,.0205]:
    ribbon(-.105,-.023,.074,.006,.0018,INK,0,Vector3(0,0,z))
    for k in 3:ribbon(-.092+k*.018,-.085+k*.018,.074,.003,.0019,SIGNAL,0,Vector3(0,0,z*1.04))
   ribbon(-.155,-.151,.072,.009,.009,GLASS)
  2:
   shell([Vector4(-.421,.064,.012,.014),Vector4(-.403,.064,.018,.023),Vector4(-.337,.065,.028,.026),Vector4(-.121,.067,.028,.026),Vector4(-.060,.073,.032,.030),Vector4(.060,.068,.021,.023),Vector4(.105,.066,.013,.017)],0,INK)
   shell([Vector4(-.321,.073,.011,.024),Vector4(-.296,.078,.018,.030),Vector4(-.166,.081,.017,.030),Vector4(-.140,.077,.009,.026)],0,PAINT)
   ribbon(-.397,-.382,.064,.019,.024,BRASS)
   ribbon(-.068,.032,.091,.012,.025,PAINT)
   for z in [-.0305,.0305]:
    ribbon(-.263,-.188,.080,.006,.0016,SIGNAL,0,Vector3(0,0,z))
   for k in 6:ribbon(-.132+k*.011,-.128+k*.011,.061,.029,.027,EDGE)
   ribbon(-.422,-.418,.064,.009,.010,GLASS)
  3:
   # The broad rounded insert is a nonfunctional blunt game token.
   shell([Vector4(.053,.002,.025,.012),Vector4(.074,.001,.025,.011),Vector4(.140,-.007,.019,.010),Vector4(.180,-.012,.013,.008),Vector4(.192,-.014,.006,.005)],1,EDGE)
   ribbon(.044,.059,0.,.034,.018,BRASS,1)
   ribbon(.073,.155,-.008,.003,.002,INK,1,Vector3(0,0,.009))
 var ar:Array=[];ar.resize(Mesh.ARRAY_MAX);ar[Mesh.ARRAY_VERTEX]=verts;ar[Mesh.ARRAY_NORMAL]=norms;ar[Mesh.ARRAY_COLOR]=colors
 var m:=ArrayMesh.new();m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,ar)
 var mat:=StandardMaterial3D.new();mat.vertex_color_use_as_albedo=true;mat.roughness=.54;mat.metallic=.24;m.surface_set_material(0,mat)
 var mi:=MeshInstance3D.new();mi.mesh=m;mi.name="SealedFieldShell";parent.add_child(mi)
