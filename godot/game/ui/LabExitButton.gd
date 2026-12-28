extends Button
func _input(event:InputEvent)->void:
    if event is InputEventScreenTouch and event.pressed and not event.canceled and get_global_rect().has_point(event.position):
        get_viewport().set_input_as_handled()
        pressed.emit()
