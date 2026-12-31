extends "res://game/world/slice_district/district.gd"

# Keep a clear route from spawn along x=0, including the two curb cuts.
const ROAD_Z := 67.0
const HOUSES := [
	# x, z, width, depth, height, yaw, masonry, sign, caption
	[-48,106,12.1,10.4,8.65,0,1,3,"Дом с балконами"],
	[-24,106,14.3,9.6,6.65,0,2,14,"Светлый кирпич"],
	[24,106,15.50,9.21,6.5,0,0,5,"Кирпичный корпус"],
	[48,106,16.20,9.8,7.98,0,1,12,"Штукатурка"],
	[-48,142,13.20,11.33,7.94,PI,1,2,"Магазин"],
	[-24,142,13.2,13.29,10.24,PI,0,10,"Рынок с часами"],
	[0,142,14.22,11.29,8.13,PI,3,4,"Бетонный корпус"],
	[24,142,14.67,10.71,7.94,PI,1,11,"Дом с балконами"],
	[48,142,12.25,10.3,6.40,PI,2,3,"Угловой магазин"]
]

func _city(_on_course:bool) -> void:
	_displays()
	_roads(ROAD_Z,true)
	for h in HOUSES:
		building(h[0],h[1],h[2],h[3],h[4],h[5],h[6],h[7])
		if h[6]==1 and h[7] in [3,11]:
			balconies(h[0],h[1],h[5],h[2],h[3])
		if h[7]==10:
			market_clock(h[0],h[1])
	factory(-77,106)
	tower(70,106)
	# Individual facade modules and roof fittings alongside the material strips.
	_local(44,30,PI)
	box("cast",Vector3(0,1.4,0),Vector3(8,2.8,.3),true)
	balconies(44,30,PI,8,.3,1.15)
	for x in [54,64]:
		_local(x,30,PI)
		box("brick",Vector3(0,1.6,0),Vector3(8.6,3.2,.3),true)
		_awning(9,.15,x==54)
	_local(74,30,PI)
	_roof_unit(-3,-1.3,0)
	_roof_unit(2.64,-1.9,0)
	preload("slice_district/RoofDressing.gd").add(self,12,10,-.15,1,3)

func _displays() -> void:
	# Two tiers facing the approach. Give each sign its own solid backing.
	for i in 8:
		_local(-5.5-i*4,16,PI)
		box("iron",Vector3(0,.36,0),Vector3(.13,.72,.13),true)
		box("base",Vector3(0,.06,0),Vector3(1,.12,.6),true)
		for row in 2:
			var p := Vector3(0,1.08+row*1.05,0)
			sign_panel(i+8*row,p,3.4)
			_shape("box",base_transform.translated_local(p),Vector3(3.48,.92,.09))
		_local(-5.5-i*4,26,PI)
		box("cast",Vector3(0,1.4,0),Vector3(3.6,2.8,.26),true)
		# The city chooses the upper floor atlas row by window elevation.
		# Lower the entire assembly so those panes can be inspected on foot.
		var drop := 0.0 if i<5 else 3.8
		base_transform.origin.y = -drop
		_window(0,1.45+drop,.13,2.95,2.05,i if i<5 else i-5)

func describe(practice:Node3D) -> void:
	practice.label("Вывески • Витрины",Vector3(-7,3.8,15),.007,32)
	practice.label("Дороги  40 м   •   Здания  100 м",Vector3(0,4,12),.006,24)
	for i in 8:
		practice.label("Витрина %02d" % (i+1) if i<5 else "Окно %02d" % (i-4),
			Vector3(-5.5-i*4,3.15,26),.004,13)
	practice.label("Дорожная разметка",Vector3(0,3.5,46),.008,38)
	practice.label("Тротуар • Бордюр 11,6 см",Vector3(-30,2,64),.005,24)
	practice.label("Переход",Vector3(23.4,2.4,83.8),.006,24)
	practice.label("Люк",Vector3(1.4,1.4,80.92),.004,12)
	practice.label("Здания  •  Проезд между рядами",Vector3(0,4,102),.009,58)
	for i in HOUSES.size():
		var h:Array = HOUSES[i]
		var front:float = h[1]+cos(h[5])*(h[3]*.5+3)
		practice.label("%02d   %s" % [i+1,h[8]],Vector3(h[0],2.2,front),.005,23)
	practice.label("10   Завод",Vector3(-77,2.2,115),.006,34)
	practice.label("11   Водонапорная башня",Vector3(70,2.2,112),.006,34)
	practice.label("Балконы",Vector3(44,3.3,30),.005,24)
	practice.label("Козырьки",Vector3(59,3.8,30),.006,30)
	practice.label("Вентиляция • Антенна",Vector3(74,3.4,30),.006,30)
