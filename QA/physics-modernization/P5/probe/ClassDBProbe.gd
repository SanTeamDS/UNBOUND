extends SceneTree
# Reflection only. No scene, bodies, world registration or tick measurements.
func _init() -> void:
    var classes: Array[String] = []
    for c in ClassDB.get_class_list():
        var n := String(c)
        if "Vehicle" in n or "Jolt" in n:
            classes.append(n)
    classes.sort()
    var candidates: Array[String] = []
    var joint_factories: Array[String] = []
    for owner in ["PhysicsServer3D", "PhysicsDirectSpaceState3D", "PhysicsDirectBodyState3D", "World3D", "RigidBody3D"]:
        for m: Dictionary in ClassDB.class_get_method_list(owner, true):
            var n := String(m["name"])
            if owner == "PhysicsServer3D" and n.begins_with("joint_make_"):
                joint_factories.append(n)
            if "vehicle" in n or "jolt" in n or "native" in n or "physics_system" in n or "step_listener" in n:
                candidates.append(owner + "." + n)
    joint_factories.sort()
    candidates.sort()
    var version := Engine.get_version_info()
    var sanity := ClassDB.class_exists("VehicleBody3D") and ClassDB.class_has_method("PhysicsServer3D", "space_get_direct_state") and joint_factories.has("joint_make_hinge")
    var unusual_class := false
    for c in classes:
        if c != "VehicleBody3D" and c != "VehicleWheel3D":
            unusual_class = true
    var expected := int(version.major) == 4 and int(version.minor) == 8
    var result := "NO_PUBLIC_CANDIDATE_FOUND"
    if not sanity or not expected:
        result = "INCONCLUSIVE_WRONG_ENGINE_OR_MISSING_CONTROLS"
    elif unusual_class or not candidates.is_empty():
        result = "MANUALLY_INSPECT_NAMES_NOT_PROOF_OF_SUPPORT"
    var report := {"result": result, "version": version, "probe_backend_setting": ProjectSettings.get_setting("physics/3d/physics_engine"), "visible_vehicle_or_jolt_classes": classes, "joint_factories": joint_factories, "possible_bridge_methods": candidates, "positive_controls": sanity, "gameplay_run": false, "benchmark_run": false}
    print("P5_CLASSDB " + JSON.stringify(report))
    quit(0 if sanity and expected else 2)
