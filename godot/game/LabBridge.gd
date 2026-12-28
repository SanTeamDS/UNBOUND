extends Node3D
## The actual original DrivingLab remains untouched; this wrapper only adds return.
func _ready()->void:
    var lab:=preload("res://lab/DrivingLab.tscn").instantiate()
    add_child(lab)
    var canvas:=CanvasLayer.new()
    canvas.layer=50
    add_child(canvas)
    var button:Button=preload("res://game/ui/LabExitButton.gd").new()
    button.name="CityReturn"
    button.text="‹ CITY"
    button.process_mode=Node.PROCESS_MODE_ALWAYS
    button.anchor_left=.5;button.anchor_right=.5
    button.offset_left=-65;button.offset_right=65
    button.offset_top=10;button.offset_bottom=53
    canvas.add_child(button)
    button.pressed.connect(return_city)
func return_city()->void:
    get_tree().paused=false
    get_tree().change_scene_to_file("res://game/World.tscn")
