extends RefCounted
## Exact native Kevin mannequin sole-placement support. Offline extrema of
## the real skinned mesh, 6912 dense source-blend poses + 4550 independent
## poses, 34 vertices reproduce full sole min exactly on validation.
## Runtime translates only visual model, never any skeleton rotation/pose.
const SOURCE_POINTS := [
	[["RightToes",Vector3(0.042065419,0.088289097,0.030305307),1.000000000]],
	[["LeftFoot",Vector3(0.003382832,-0.089838266,-0.128051341),1.000000000]],
	[["RightFoot",Vector3(-0.003381848,-0.089840442,-0.128049836),1.000000000]],
	[["LeftFoot",Vector3(0.047196567,-0.072015002,-0.128051236),1.000000000]],
	[["RightFoot",Vector3(0.038858794,-0.074962005,-0.128049597),1.000000000]],
	[["LeftFoot",Vector3(0.062014386,-0.023583688,-0.128050789),1.000000000]],
	[["LeftToes",Vector3(-0.042067096,0.088298425,0.030308286),1.000000000]],
	[["RightFoot",Vector3(-0.047195092,-0.072016731,-0.128049821),1.000000000]],
	[["LeftFoot",Vector3(-0.038858280,-0.074958816,-0.128051132),1.000000000]],
	[["LeftToes",Vector3(0.072300546,0.049182162,0.030308181),1.000000000]],
	[["LeftToes",Vector3(0.043782346,0.093240082,0.030308207),1.000000000]],
	[["RightToes",Vector3(-0.043782532,0.093229011,0.030305078),1.000000000]],
	[["RightToes",Vector3(-0.072300240,0.049172297,0.030304993),1.000000000]],
	[["RightToes",Vector3(-0.001915835,0.117167041,0.024641730),1.000000000]],
	[["LeftToes",Vector3(-0.057659179,0.046821654,0.030308299),1.000000000]],
	[["RightToes",Vector3(-0.075477257,0.017790049,0.030304980),1.000000000]],
	[["RightFoot",Vector3(0.078696512,0.134506434,-0.128047824),1.000000000]],
	[["LeftToes",Vector3(0.001914918,0.117178276,0.024644762),1.000000000]],
	[["RightToes",Vector3(0.057527505,0.018748879,0.030305339),1.000000000]],
	[["RightToes",Vector3(0.057657246,0.046814248,0.030305343),1.000000000]],
	[["LeftToes",Vector3(-0.057529427,0.018755183,0.030308299),1.000000000]],
	[["RightFoot",Vector3(-0.057404112,0.138782024,-0.128048182),1.000000000]],
	[["LeftFoot",Vector3(0.057405677,0.138787359,-0.128049195),1.000000000]],
	[["LeftToes",Vector3(0.075477622,0.017798722,0.030308178),1.000000000]],
	[["RightFoot",Vector3(-0.062012743,-0.023586016,-0.128049478),1.000000000]],
	[["RightToes",Vector3(-0.001809321,0.117798492,0.015031548),1.000000000]],
	[["LeftFoot",Vector3(-0.055335164,-0.026703585,-0.128050640),1.000000000]],
	[["LeftToes",Vector3(0.001808420,0.117809787,0.015034543),1.000000000]],
	[["LeftToes",Vector3(0.001569234,0.110453293,-0.005357794),1.000000000]],
	[["LeftFoot",Vector3(-0.078696504,0.134514123,-0.128049031),1.000000000]],
	[["RightToes",Vector3(-0.001570128,0.110442221,-0.005360713),1.000000000]],
	[["RightFoot",Vector3(0.055335470,-0.026707951,-0.128049165),1.000000000]],
	[["LeftToes",Vector3(0.001215696,0.084072262,-0.024658877),1.000000000]],
	[["RightToes",Vector3(-0.001216561,0.084062159,-0.024661722),1.000000000]],
]
const MAX_OFFSET := .115
const CLEARANCE := .002
var probes:Array=[]
var ids:Array[int]=[]
var slots:Dictionary={}
var offset:=0.0
var last_min_y:=0.0

func configure(sk:Skeleton3D)->void:
 probes.clear();ids.clear();slots.clear();offset=0.0
 for src in SOURCE_POINTS:
  var vertex:Array=[]
  for w in src:
   var i:=sk.find_bone(w[0])
   if i<0:continue
   if not slots.has(i):slots[i]=ids.size();ids.append(i)
   vertex.append([slots[i],w[1],w[2]])
  if vertex.size()==src.size():probes.append(vertex)

func lowest_sole(sk:Skeleton3D)->float:
 if probes.is_empty():return 0.0
 var poses:Array[Transform3D]=[]
 for b in ids:poses.append(sk.get_bone_global_pose(b))
 var low:=INF
 for v in probes:
  var y:=0.0
  for w in v:y+=(poses[w[0]]*w[1]).y*w[2]
  low=minf(low,y)
 return low

func offset_for(sk:Skeleton3D,dt:float)->float:
 last_min_y=lowest_sole(sk)
 # Preserve flight phase: no upward placement when naturally clear.
 # Immediate required bound prevents hard surface penetration; release
 # has an intentionally short cap to avoid lingering airborne float.
 var required:=clampf(CLEARANCE-last_min_y,0.0,MAX_OFFSET)
 offset=maxf(required,move_toward(offset,0.0,dt*1.35))
 return offset

func release(dt:float)->float:
 offset=move_toward(offset,0.0,dt*4.0)
 return offset

func reset()->void:offset=0.0
