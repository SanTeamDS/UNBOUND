extends SceneTree

const WorldScript := preload("res://game/World.gd")

func _initialize() -> void:
    var world := WorldScript.new()
    var doors := [
        "res://game/world/doors/DoorPractice.gd",
        "res://game/world/doors/SingleDoor.tscn",
        "res://game/world/doors/DoubleGlassDoor.tscn"
    ]
    var ok: bool = world.get("rc12_physics") == false
    for path in doors:
        ok = ok and ResourceLoader.exists(path)
    print("Runtime blocker checks ", 1 if ok else 0, ", failures ", 0 if ok else 1)
    world.free()
    quit(0 if ok else 1)
