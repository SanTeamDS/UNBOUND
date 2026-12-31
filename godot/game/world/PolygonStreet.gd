extends "res://game/world/slice_district/district.gd"
## Same builders, breakaway lights and loose bodies as Riverside.
## The central aisle along Z=0 stays clear for driving into the district.

func _city(_on_course:bool) -> void:
	_loose("bin",Vector3(-5,.04,-6))
	_loose("bin",Vector3(-6.1,.04,-6))
	bench(-9,-6,0)
	shelter(-14,-6,0)
	lamp(-18,-6,1,true)
	rail(-22,-6,4.2,0)
	tree(-19,-14,5.5,1182)
	tree(-12,-14,6.3,2173)
	bench(-15.5,-14,0)
	_loose("cone",Vector3(-5,.03,6))
	_loose("cone",Vector3(-6,.03,6))
	_loose("crate",Vector3(-8.5,.03,6))
	crate_stack(-12,6,0,0)
	cycle(-16,6,PI/2,"quay")
	cycle(-19,6,PI/2,"red")
	lamp(-23,6,-1,true)
	shelter(-28,6,PI)
	_local(0,0)

func describe(practice:Node3D) -> void:
	for entry in [
		["Мусорные баки",-5.55,1.42,-6],["Лавочка",-9,1.32,-6],
		["Остановка",-14,3.18,-6],["Фонарь",-18,2.1,-6],
		["Ограждение",-22,1.55,-6],["Деревья",-15.5,3,-14],
		["Конусы",-5.5,.96,6],["Ящик",-8.5,1,6],
		["Поддон с ящиками",-12,1.52,6],["Велосипеды",-17.5,1.55,6],
		["Фонарь",-23,2.1,6],["Остановка",-28,3.18,6]
	]:
		practice.label(entry[0],Vector3(entry[1],entry[2],entry[3]),.004,16)

func reset_props() -> void:
	for child in get_children():
		if child.is_in_group("district_loose_prop"):
			child.reset_home()
