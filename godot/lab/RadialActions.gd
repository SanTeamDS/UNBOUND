extends RefCounted

# Stable action IDs are shared by the normal wheel and saved favorites.
var pages:Dictionary
var entries:Dictionary
var current:int

func add(id:String, title:String, detail:String, icon:String, active:=false, target:=-1)->void:
	entries[id]={"id":id,"title":title,"detail":detail,"icon":icon,"active":active,"target":target}
	pages[current].append(id)

func group(index:int)->void:
	current=index
	pages[index]=[]

func option(key:String, values:Array, index:int, icon:String)->void:
	for i in values.size():
		add(key+str(i),values[i],"Выбрано" if i==index else "",icon,i==index)

func build(lab:Node, favorites:Array, speed:int)->void:
	pages={}
	entries={}
	var city:=lab.has_method("select_map")
	var driving:bool=not city or lab._driving()
	var nav=lab.city_navigation if city else null
	var atlas:bool=nav!=null and nav.enabled and nav.db.loaded
	var m=lab.menu
	var state=m.state
	var weather:Array=m.options_for("weather")
	var times:Array=m.ROWS.night[1]
	var wipes:Array=m.ROWS.wipers[1]
	var views:=["Ближняя","Дальняя","Капот","Салон"]
	var yes:=["Выкл.","Вкл."]
	var box:="МКПП" if state.manual else "АКПП"
	group(-1)
	if driving:
		add("modes","Вождение",m.mode_title(lab.drive_mode),"drive",false,0)
		add("views","Камера",views[lab.camera_mode],"camera",false,1)
		add("lighting","Свет","Фары · "+yes[int(lab.headlights)],"lights",lab.headlights,2)
		if city:add("glass","Дворники",wipes[state.wipers],"wipers",state.wipers>1,7)
		add("data","Телеметрия",m.ROWS.telemetry[1][state.telemetry],"telemetry",lab.telemetry.recording,3)
		add("environment","Окружение",weather[state.weather],"weather",false,4)
		if city:
			if atlas:add("nav","Навигация","Томск","navigation",false,8)
			else:add("stats","Статистика","Сессия","stats")
		add("car","Автомобиль",box,"vehicle",false,5)
		group(0)
		for i in m.MODES.size():
			add("drive"+str(i),m.mode_title(i),["Плавная тяга","Быстрый отклик","Контрруление","Баланс"][i],"drive",lab.drive_mode==i)
		add("assists","Помощники","Изменены" if m.modified() else "По режиму","settings")
		group(1)
		option("view",views,lab.camera_mode,"camera")
		group(2)
		var lights=lab.road_lights
		for i in 6:
			var enabled:bool=[lab.headlights,lights.high,lights.signal_mode==1,lights.signal_mode==2,lights.signal_mode==-1,state.wipers>1][i]
			add(["head","high","right","hazard","left","wipe"][i],["Фары","Дальний","Правый","Аварийка","Левый","Дворники"][i],wipes[state.wipers] if i==5 else yes[int(enabled)],["lights","high","right","hazard","left","wipers"][i],enabled)
		group(3)
		option("panel",["Скрыть","Динамика","Колёса"],state.telemetry,"telemetry")
		add("record","Остановить" if lab.telemetry.recording else "Записать","CSV","record",lab.telemetry.recording)
		group(5)
		add("engine","Заглушить" if lab.car.engine_running else "Запустить","Двигатель","engine",lab.car.engine_running)
		add("gearbox","АКПП" if state.manual else "МКПП","Сейчас "+box,"gearbox")
		if city:
			add("reset","Вернуть авто","На старт","reset")
			add("helpers","Помощники","Настроить","settings")
		else:
			add("course","Площадка" if lab.has_node("TestCourse") else "Трасса","На старт","location")
			add("settings","Настройки","Игра и графика","settings")
		group(7)
		option("wiper",wipes,state.wipers,"wipers")
	else:
		var distance:=roundi(lab.player.global_position.distance_to(lab.car.global_position))
		add("locate","Найти авто" if not lab.hud.track_car else "Скрыть авто","%d м"%distance,"car_pin",lab.hud.track_car)
		add("environment","Погода",weather[state.weather],"weather",false,4)
		add("daytime","Время суток",times[state.night],"time",false,9)
		add("stats","Статистика","Сессия","stats")
		add("hints","Подсказки",yes[int(lab.hud.show_foot_hints)],"hud",lab.hud.show_foot_hints)
		if atlas:add("nav","Навигация","Томск","navigation",false,8)
	if atlas:
		group(8)
		add("atlas","Карта города","Томск","navigation")
		add("mini","Миникарта",yes[int(nav.mini_on)],"location",nav.mini_on)
		add("north","Ориентация","По курсу" if nav.heading_up else "Север","compass")
		add("radius","Радиус",["50 м","100 м","200 м","400 м"][nav.zoom_idx],"navigation")
		add("street","Улица",yes[int(nav.street_on)],"hud",nav.street_on)
		if nav.full.destination.is_finite():add("clear","Снять метку","Цель","reset")
		else:add("pin","Поставить","Метка здесь","location")
	group(4)
	for i in mini(4,weather.size()):
		add("weather"+str(i),weather[i],["Ясно","Влажно","Умеренный","Сильный"][i],"weather" if i<2 else "rain",state.weather==i)
	if weather.size()>4:
		add("more","Ещё погода","Туман, гроза","fog",state.weather>3,10)
		add("auto","Автосмена",yes[int(state.weather_cycle)],"time",bool(state.weather_cycle))
	if driving:add("daytime","Время суток",times[state.night],"time",false,9)
	group(10)
	for i in range(4,weather.size()):
		add("weather"+str(i),weather[i],"", "fog" if i<7 else "rain",state.weather==i)
	group(9)
	option("night",times,state.night,"time")
	group(6)
	if city:
		for i in lab.MAPS.size():
			add("map"+str(i),lab.MAPS[i],["Riverside","Без препятствий","Тестовые трассы","19,83 × 21,29 км"][i],"location",lab.map_index==i)
		add("stress","Стресс-тест","Автозаезд · 3 круга","telemetry")
	group(11)
	for key in favorites:
		if entries.has(key) and entries[key].target<0 and key not in pages[6] and key not in pages[11]:pages[11].append(key)
	group(12)
	add("pause","Пауза","По умолчанию","time",speed==0)
	add("slow","Замедление","25 % скорости","time",speed==1)
	add("live","Без паузы","Мир движется","time",speed==2)
	group(13)
	add("cancel","Отмена","Вернуться","cancel")
	add("confirm","Подтвердить","Выполнить","confirm")
