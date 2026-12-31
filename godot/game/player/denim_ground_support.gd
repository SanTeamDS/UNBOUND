extends RefCounted
## Low-cost visible Denim support. No driver bone, capsule, camera or gameplay writes.
var actor
var rig
var session
var sk:Skeleton3D
var bones:=PackedInt32Array()
var skin_points:Array=[[],[]]
var cast_ids:Array=[[],[]]
var plane_count:Array[int]=[0,0]
var chains:Array=[]
var rotations:Array[Transform3D]=[]
var q:PhysicsRayQueryParameters3D
var adjusted:Array[float]=[0.,0.]
var ray_count:=0
var active:=false
var lows:Array[float]=[0.,0.]
var cpu_us:=0

func configure(display,r,p,s)->bool:
 active=false;reset();bones.clear();rotations.clear();chains.clear()
 for side in 2:
  skin_points[side].clear();cast_ids[side].clear()
 rig=r;actor=p;session=s;sk=display.skeleton
 var mesh=display.find_child("Boots",true,false) as MeshInstance3D
 if mesh==null or mesh.skin==null:return false
 var verts:=PackedVector3Array();var weights:=PackedFloat32Array();var ids:=PackedInt32Array()
 for i in mesh.mesh.get_surface_count():
  var mat=mesh.mesh.surface_get_material(i)
  if mat!=null and String(mat.resource_name)=="Rubber":
   var a=mesh.mesh.surface_get_arrays(i);verts=a[Mesh.ARRAY_VERTEX];weights=a[Mesh.ARRAY_WEIGHTS];ids=a[Mesh.ARRAY_BONES];break
 if verts.is_empty() or ids.size()!=4*verts.size():return false
 for side in 2:
  var prefix:String=["Left","Right"][side]
  var leg:Array[int]=[sk.find_bone(prefix+"UpperLeg"),sk.find_bone(prefix+"LowerLeg"),sk.find_bone(prefix+"Foot")]
  if leg.min()<0:return false
  chains.append(leg)
  var selected:=PackedInt32Array()
  var low:=INF;var zmin:=INF;var zmax:=-INF
  var candidates:=PackedInt32Array()
  for i in verts.size():
   var j=ids[4*i];var joint=String(mesh.skin.get_bind_name(j))
   if not joint.begins_with(prefix):continue
   candidates.append(i);low=minf(low,verts[i].y);zmin=minf(zmin,verts[i].z);zmax=maxf(zmax,verts[i].z)
  for pad in 2:
   for direction in 12:
    var angle:=TAU*direction/12.
    var n:=Vector2(cos(angle),sin(angle))
    var best:=-INF;var index:=-1
    for i in candidates:
     var v:=verts[i]
     if v.y>low+.001 or int(v.z>(zmin+zmax)*.5)!=pad:continue
     var dot:=n.dot(Vector2(v.x,v.z))
     if dot>best:best=dot;index=i
    if index>=0 and not selected.has(index):selected.append(index)
  # A few rays find the treads. All outsole perimeter points are checked
  # against the real top face of each box hit, including its sharp edges.
  var ray_idx=selected.duplicate()
  plane_count[side]=selected.size()
  for i in candidates:
   if verts[i].y>low+.001:continue
   var duplicate:=false
   for other in selected:
    if verts[other].distance_squared_to(verts[i])<.0000005:
     duplicate=true;break
   if not duplicate:selected.append(i)
  for j in range(0,ray_idx.size(),2):cast_ids[side].append(selected.find(ray_idx[j]))
  for i in selected:
   var entry:=[]
   for j in range(4*i,4*i+4):
    var w:=weights[j]
    if w<=.00001:continue
    var joint:=sk.find_bone(mesh.skin.get_bind_name(ids[j]))
    if joint<0:joint=mesh.skin.get_bind_bone(ids[j])
    if joint<0:return false
    var slot:=bones.find(joint)
    if slot<0:slot=bones.size();bones.append(joint);rotations.append(Transform3D())
    entry.append([slot,mesh.skin.get_bind_pose(ids[j])*verts[i],w])
   skin_points[side].append(entry)
 if skin_points[0].is_empty() or skin_points[1].is_empty():return false
 q=PhysicsRayQueryParameters3D.new();q.collision_mask=1;q.exclude=[actor.get_rid()];active=true;return true

func reset():
 adjusted[0]=0.;adjusted[1]=0.;ray_count=0;cpu_us=0

func apply(dt:float):
 ray_count=0
 if not active or not actor.is_processing() or not actor.grounded or actor.action not in ["free","idle"] or rig._state_key!="ground" or rig._park_active or (rig._leaving_parkour and rig._blend_elapsed<rig._blend_duration) or (session!=null and session.state!="foot"):
  reset();return
 var start:=Time.get_ticks_usec()
 var terrain:bool=actor.get_terrain_foot_support()
 var n:Vector3=actor.get_floor_normal() if actor.is_on_floor() else Vector3.UP
 var slope:=n.y<.999
 var contacts:Array[float]=rig.get_foot_contacts()
 var speed:=Vector2(actor.velocity.x,actor.velocity.z).length()
 var plane_only:bool=not terrain and not slope
 var space:=actor.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
 var base:=actor.global_position as Vector3
 if plane_only or slope:
  var hit:=cast_floor(space,base)
  if hit.is_empty():reset();return
  base=hit.position;n=hit.normal
  if slope and n.y<.999:plane_only=true
 for b in bones.size():rotations[b]=sk.global_transform*sk.get_bone_global_pose(bones[b])
 for side in 2:
  var raw:=INF
  var pts:=PackedVector3Array()
  var count:int=plane_count[side] if plane_only else skin_points[side].size()
  for i in count:
   var probe:Array=skin_points[side][i]
   var world:=Vector3.ZERO
   for w in probe:world+=(rotations[w[0]]*w[1])*w[2]
   if not plane_only:pts.append(world)
   if plane_only:raw=minf(raw,n.dot(world-base)/maxf(n.y,.5))
  if not plane_only:
   var boxes:Dictionary={}
   for ix in cast_ids[side]:
    var point:=pts[int(ix)];var hit:=cast_floor(space,point)
    if hit.is_empty() or hit.normal.y<.58:continue
    raw=minf(raw,point.y-float(hit.position.y))
    var obj:=hit.collider as CollisionObject3D
    if not obj:continue
    var shape_index:=int(hit.shape);var owner_id:=obj.shape_find_owner(shape_index)
    var id:=[obj.get_instance_id(),shape_index]
    if boxes.has(id):continue
    var shape=obj.shape_owner_get_owner(owner_id) as CollisionShape3D
    if not shape or not shape.shape is BoxShape3D or shape.global_basis.y.normalized().y<.98:continue
    boxes[id]=true
    var inv:Transform3D=shape.global_transform.affine_inverse()
    var half:Vector3=shape.shape.size*.5
    var vertical:Vector3=inv.basis*Vector3.UP
    for v in pts:
     var loc:Vector3=inv*v;var gap:float=(loc.y-half.y)/vertical.y
     var at:Vector3=loc-vertical*gap
     if absf(at.x)<=half.x+.0005 and absf(at.z)<=half.z+.0005 and absf(gap)<.32:raw=minf(raw,gap)
  lows[side]=raw
  var goal:=0.
  var clearance:=.002 if plane_only else .005
  if raw<clearance:goal=minf(.080,clearance-raw)
  elif actor.action=="free" and plane_only and not slope and raw<.075 and speed<3.8:
   goal=-minf(.030,maxf(0.,raw-.004))*smoothstep(.42,.9,contacts[side])
  var rate:=3.6 if goal>0.0 else .30
  adjusted[side]=move_toward(adjusted[side],goal,rate*dt)
  if raw<.04:adjusted[side]=maxf(adjusted[side],minf(goal,.003-raw))
  if absf(adjusted[side])>.00015:_offset_ankle(chains[side],adjusted[side])
 cpu_us=Time.get_ticks_usec()-start

func cast_floor(space:PhysicsDirectSpaceState3D,p:Vector3)->Dictionary:
 q.from=p+Vector3.UP*.28;q.to=p-Vector3.UP*.43;ray_count+=1
 return space.intersect_ray(q)

func _rotate(id:int,from:Vector3,to:Vector3):
 if from.length_squared()<.000001 or to.length_squared()<.000001:return
 var orientation:=sk.get_bone_global_pose(id).basis.get_rotation_quaternion()
 var parent:=sk.get_bone_global_pose(sk.get_bone_parent(id)).basis.get_rotation_quaternion()
 sk.set_bone_pose_rotation(id,(parent.inverse()*Quaternion(from.normalized(),to.normalized())*orientation).normalized())

func _offset_ankle(chain:Array,y:float):
 var h:=int(chain[0]);var k:=int(chain[1]);var f:=int(chain[2])
 var a:=sk.get_bone_global_pose(h).origin;var b:=sk.get_bone_global_pose(k).origin
 var foot:=sk.get_bone_global_pose(f);var c:=foot.origin
 var u:=a.distance_to(b);var l:=b.distance_to(c);var axis:=a.direction_to(c);var pole:=(b-a).slide(axis)
 if pole.length_squared()<.00010:return
 var goal:=c+sk.global_basis.inverse()*Vector3.UP*y
 axis=a.direction_to(goal)
 var d:=clampf(a.distance_to(goal),absf(u-l)+.003,maxf(a.distance_to(c),u+l-.0015));goal=a+axis*d
 pole=pole.slide(axis);if pole.length_squared()<.00008:return
 var along:=(u*u-l*l+d*d)/(2.*d)
 var target:=a+axis*along+pole.normalized()*sqrt(maxf(0.,u*u-along*along))
 _rotate(h,b-a,target-a)
 b=sk.get_bone_global_pose(k).origin;c=sk.get_bone_global_pose(f).origin
 _rotate(k,c-b,goal-b)
 var parent:=sk.get_bone_global_pose(k).basis.get_rotation_quaternion()
 sk.set_bone_pose_rotation(f,(parent.inverse()*foot.basis.get_rotation_quaternion()).normalized())
