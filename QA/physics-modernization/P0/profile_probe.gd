extends SceneTree

func _initialize() -> void:
	var actual := ProjectSettings.globalize_path("user://").replace("\\","/").trim_suffix("/").to_lower()
	var root := OS.get_environment("UNBOUND_P0_PROFILE").replace("\\","/").trim_suffix("/").to_lower()
	print("QA_PROFILE_ISOLATED=", not root.is_empty() and actual.begins_with(root + "/"))
	print("ENGINE=", Engine.get_version_info().string, " hz=", Engine.physics_ticks_per_second, " jolt=", ProjectSettings.get_setting("physics/3d/physics_engine"), " scene=", ProjectSettings.get_setting("application/run/main_scene"))
	quit(0 if not root.is_empty() and actual.begins_with(root + "/") else 3)
