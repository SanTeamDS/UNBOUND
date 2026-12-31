extends "res://game/interaction/SportSeatProfile.gd"
## RC7 temporary presentation policy. Inherit the actual Sport97 seat,
## left door anchor, sweep and geometry checks verbatim. Keep RC6's original
## animated profile, pose solver, door nodes and assets available for restore.
func transfer_only()->bool:return true
func access_sides()->Array[int]:return [-1]
func approach_for(side:int)->Vector3:
 return get_anchor("approach_left").origin if side==-1 else Vector3.INF
func set_access_side(_side:int)->void:pass
