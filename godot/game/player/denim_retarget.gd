extends RefCounted
## Standalone staged display-rig adapter. Never modifies the gameplay driver.
## Both skeletons are in the same character model space, +Y up, +Z facial front.
## Call after driver pose, articulation, hand/foot IK. No controller dependency.
## Configure once; no bone-name searches or allocation in the pose loop.
var _src:Skeleton3D
var _dst:Skeleton3D
var _ordered:=PackedInt32Array()
var _src_index:=PackedInt32Array()
var _source_rest_inv:Array[Quaternion]=[]
var _dst_rest_rot:Array[Quaternion]=[]
var _pose_global:Array[Quaternion]=[]
var _pelvis_index:=-1
var _root_index:=-1
func configure(source:Skeleton3D,target:Skeleton3D)->bool:
 if not is_instance_valid(source) or not is_instance_valid(target) or source==target:return false
 _src=source;_dst=target;_ordered.clear()
 var n:=target.get_bone_count()
 _src_index.resize(n);_source_rest_inv.resize(n);_dst_rest_rot.resize(n);_pose_global.resize(n)
 for i in n:
  var source_id:=source.find_bone(target.get_bone_name(i))
  if source_id<0:return false
  _src_index[i]=source_id
  _source_rest_inv[i]=source.get_bone_global_rest(source_id).basis.orthonormalized().get_rotation_quaternion().inverse()
  _dst_rest_rot[i]=target.get_bone_global_rest(i).basis.orthonormalized().get_rotation_quaternion()
  _pose_global[i]=Quaternion.IDENTITY
 for r in target.get_parentless_bones():_append_preorder(r)
 _pelvis_index=target.find_bone("Hips");_root_index=target.find_bone("Root")
 return _ordered.size()==n and _root_index>=0 and _pelvis_index>=0
func _append_preorder(bone:int)->void:
 _ordered.append(bone)
 for child in _dst.get_bone_children(bone):_append_preorder(child)
func apply()->void:
 if not is_instance_valid(_src) or not is_instance_valid(_dst):return
 for i in _ordered:
  var s:=_src_index[i]
  var p:=_dst.get_bone_parent(i)
  var src_global:=_src.get_bone_global_pose(s)
  var global_q:Quaternion=(src_global.basis.orthonormalized().get_rotation_quaternion()*_source_rest_inv[i]*_dst_rest_rot[i]).normalized()
  _pose_global[i]=global_q
  _dst.set_bone_pose_rotation(i,(_pose_global[p].inverse()*global_q).normalized() if p>=0 else global_q)
  if i==_root_index or i==_pelvis_index:
   # Root/hip displacements transfer; all limb lengths are the new model's own.
   var world_pos:=src_global.origin+_dst.get_bone_global_rest(i).origin-_src.get_bone_global_rest(s).origin
   var local_pos:=(_dst.get_bone_global_pose(p).affine_inverse()*world_pos) if p>=0 else world_pos
   _dst.set_bone_pose_position(i,local_pos)

