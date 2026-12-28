extends RefCounted
## Driver-door geometry is independently extracted from the source Sport97 GLBs.
## All anchors returned by this object are VEHICLE LOCAL, meters, -Z forward.
const HINGE := Vector3(-0.83,0.78,-0.553)
const HANDLE := Vector3(-0.923,0.930,0.612)
const SEAT := Vector3(-0.347,0.580,0.24)
const ARMATURE_SILL := Vector3(-0.83,0.35,0.08)
const DOOR_MAX := 68.0
const WHEEL_CENTER := Vector3(-0.3471,0.94251,0.00881)
const WHEEL_TILT := -0.283
var body: RigidBody3D
var pivot: Node3D
var interior: MeshInstance3D
var exterior: MeshInstance3D
var shell: MeshInstance3D
var wheel: Node3D
var seat_position := SEAT
var ratio := 0.0
var ready := false
## Deliberate debug opt-in only: animation fit is not yet a release candidate.
var allow_unvalidated := false
func bind(vehicle: RigidBody3D) -> bool:
 body = vehicle
 ready = false
 if not allow_unvalidated: return false
 if vehicle == null or not vehicle.is_inside_tree() or not ("spec" in vehicle) or vehicle.spec.hatch or vehicle.spec.offroad:
  return false
 shell = vehicle.get_node_or_null("VisualBody/Shell") as MeshInstance3D
 if shell == null: return false
 pivot = shell.get_node_or_null("DoorLeftPivot") as Node3D
 exterior = shell.get_node_or_null("DoorLeftPivot/DoorLeftShell") as MeshInstance3D
 interior = vehicle.find_child("DoorLeftInner",true,false) as MeshInstance3D
 var cabinet = vehicle.get_node_or_null("VisualBody")
 if cabinet != null:
  for child in cabinet.get_children():
   if "wheel" in child and child.wheel is Node3D:
    wheel = child.wheel
 if pivot == null or exterior == null or interior == null or wheel == null:
  return false
 if not pivot.is_ancestor_of(interior):
  interior.reparent(pivot,true)
 ready = true
 set_door_ratio(0.0)
 return true
func is_ready() -> bool:
 return ready and is_instance_valid(body) and is_instance_valid(pivot) and is_instance_valid(interior) and is_instance_valid(wheel)
func set_door_ratio(q:float) -> void:
 ratio = clampf(q,0.0,1.0)
 if not is_ready(): return
 pivot.rotation.y = -deg_to_rad(DOOR_MAX)*ratio
 exterior.lod_bias = shell.lod_bias
 exterior.layers = shell.layers
func get_door_ratio()->float:
 return ratio
func get_anchor(key:StringName)->Transform3D:
 var pos := Vector3.ZERO
 match key:
  &"hinge_left":pos=HINGE
  &"handle_left":pos=HINGE + Basis(Vector3.UP,-deg_to_rad(DOOR_MAX)*ratio)*(HANDLE-HINGE)
  &"sill_left":pos=ARMATURE_SILL
  &"seat_driver":pos=seat_position
  &"approach_left":pos=Vector3(-1.48,0.0,0.81)
  &"exit_left":pos=Vector3(-1.48,0.0,0.81)
  &"camera_focus":pos=Vector3(0,0.98,0.12)
  &"wheel_grip_l",&"wheel_grip_r":
   # steering GLB physical rim extends to +/-0.187m. Target lies in
   # the actual rotating wheel plane, near 9 and 3 o'clock.
   var local_grip := Vector3(-0.158 if key==&"wheel_grip_l" else 0.158,0.022,0.012)
   if is_instance_valid(wheel):
    pos=body.to_local(wheel.to_global(local_grip))
   else:
    pos=WHEEL_CENTER+Basis(Vector3.RIGHT,WHEEL_TILT)*local_grip
  _:return Transform3D(Basis.IDENTITY, Vector3.INF)
 return Transform3D(Basis.IDENTITY,pos)
func approach_points()->Array[Vector3]:
 return [Vector3(-1.58,0,-2.61),Vector3(1.58,0,-2.61),Vector3(-1.58,0,2.52),Vector3(1.58,0,2.52)]
func get_door_sweep()->Dictionary:
 # Axis-aligned union of all door poses 0..68 degrees including mirror/glass.
 return {"center":Vector3(-1.315,0.853,0.023),"size":Vector3(1.66,1.20,1.61),"basis":Basis.IDENTITY}
