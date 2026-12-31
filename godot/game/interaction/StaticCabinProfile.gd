extends RefCounted
## Existing Hatch/Offroad shell + measured driver cushion and steering GLB.
## No articulated door node exists. Functional transfer is concealed by fade;
## do not advertise a physically animated door or a validated human seat pose.
var body: RigidBody3D
var shell: MeshInstance3D
var wheel: Node3D
var side := -1
var ready := false
var tall := false
var seat := Vector3.ZERO
var handle := Vector3.ZERO
var clearance := 1.52
var front := -2.57
var rear := 2.45
var door_z := 0.05

func bind(v:RigidBody3D)->bool:
 body=v;ready=false
 if not is_instance_valid(v) or not v.is_inside_tree() or not (v.spec.hatch or v.spec.offroad):return false
 tall=v.spec.offroad
 shell=v.get_node_or_null("VisualBody/Shell") as MeshInstance3D
 wheel=v.get_node_or_null("VisualBody/Steering")
 # Measurements from actual original upholstery triangles, using local GLB
 # seat center at the steering X, upper face, then exact body model scale.
 # Hatch cushion 0.893 at x=-.382,z=.15. Offroad upper sage twill
 # 1.2962 at x=-.477,z=-.15; the source GLB has nonuniform scale.
 if tall:
  seat=Vector3(-.477,1.2962,-.15)*v.spec.model_scale
  handle=Vector3(-1.04,1.60,-.12)*v.spec.model_scale
  clearance=1.60;front=-2.85;rear=2.90
  door_z=-.11
 else:
  seat=Vector3(-.382,.893,.15)
  handle=Vector3(-.853,1.037,.05)
  clearance=1.48;front=-2.57;rear=2.48
  door_z=.05
 # Reject a different shell or steering column instead of using stale anchors.
 if not shell or not shell.mesh or not wheel:return false
 var expected:=Vector3(-.477,1.728,-.360) if tall else Vector3(-.382,1.134,-.123)
 var actual:=v.to_local(wheel.global_position)
 if actual.distance_to(expected*v.spec.model_scale)>.005:return false
 var upholstery:="sage twill" if tall else "Graphite_woven_upholstery"
 for i in shell.mesh.get_surface_count():
  var material:=shell.mesh.surface_get_material(i)
  if material and material.resource_name.contains(upholstery):
   ready=true
   break
 return ready
func is_ready()->bool:return ready and is_instance_valid(body) and is_instance_valid(shell) and is_instance_valid(wheel)
func transfer_only()->bool:return true
func set_access_side(s:int)->void:side=-1 if s<0 else 1
func access_sides()->Array[int]:return [-1,1]
func approach_for(s:int)->Vector3:return Vector3(clearance*float(s),0.,door_z)
func set_door_ratio(_q:float)->void:pass
func get_anchor(key:StringName)->Transform3D:
 var pos:=Vector3.ZERO
 match key:
  &"seat_driver":pos=seat
  &"approach_left",&"exit_left":pos=approach_for(side)
  &"handle_left":pos=Vector3(absf(handle.x)*side,handle.y,handle.z)
  &"sill_left":pos=Vector3(absf(handle.x)*side,seat.y-.38,door_z)
  &"camera_focus":pos=Vector3(0,seat.y+.20,seat.z)
  &"wheel_grip_l",&"wheel_grip_r":
   pos=body.to_local(wheel.to_global(Vector3(-.14 if key==&"wheel_grip_l" else .14,0.,0.)))
  _:return Transform3D(Basis.IDENTITY,Vector3.INF)
 return Transform3D(Basis.IDENTITY,pos)
func approach_points()->Array[Vector3]:
 return [Vector3(-clearance-.18,0,front),Vector3(clearance+.18,0,front),Vector3(-clearance-.18,0,rear),Vector3(clearance+.18,0,rear)]
func get_door_sweep()->Dictionary:
 # Conservative reserved side access space adjacent to actual existing
 # fixed shell; this is NOT a fictional moving door mesh.
 return {"center":Vector3(side*(clearance-.13),1.0 if tall else .91,door_z),"size":Vector3(.80,1.35,1.02),"basis":Basis.IDENTITY}
