extends "res://game/player/native_humanoid.gd"
## Test-only control: identical runtime class, only the wrist redistribution
## stage inside gait_apply is intentionally absent.
func gait_apply(pose:Dictionary)->void:
	for i in skeleton.get_bone_count():
		skeleton.set_bone_pose_position(i,pose.positions[i])
		skeleton.set_bone_pose_rotation(i,pose.rotations[i])
		skeleton.set_bone_pose_scale(i,pose.scales[i])
	skeleton.force_update_all_bone_transforms()
