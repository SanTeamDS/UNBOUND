extends RefCounted
# Test build only. A missing QA runtime or non-debug export is always stock.
static func _state() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	return loop.root.get_node_or_null("QAPhysicsAB") if loop else null

static func p1() -> bool:
	var state := _state()
	return OS.is_debug_build() and is_instance_valid(state) and bool(state.get("experimental_tires"))

static func p3() -> bool:
	var state := _state()
	return OS.is_debug_build() and is_instance_valid(state) and bool(state.get("experimental_counter"))
