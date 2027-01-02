extends SceneTree

const Weather := preload("res://game/services/WeatherProfile.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.vehicle_audio.bind_vehicle(null)
	for i in 12: await physics_frame
	var p = w.presentation
	var menu = w.menu
	menu.state.weather_fx = 2
	var rain = w.get_node("Rain")
	check(menu.controls.weather.item_count == Weather.LABELS.size(),"All profiles selectable")
	for mode in Weather.LABELS.size():
		menu._change(mode,"weather")
		var rates := Weather.rates(mode)
		check(is_equal_approx(rates.y,w.car.road_wetness),"Tyre film %d"%mode)
		check(is_equal_approx(rates.x,rain._rain),"Rain %d"%mode)
		check(menu._value("weather") == Weather.LABELS[mode],"Label %d"%mode)
		menu._change(1,"weather_cycle")
		w._advance_weather_cycle(.25)
		check(absf(w.road_water-rates.y)<.012 and absf(w.current_rain()-rates.x)<.012,"Continuous start %d"%mode)
		menu._change(mode,"weather")
		check(menu.state.weather_cycle == 0,"Manual override %d"%mode)
	menu._change(Weather.OVERCAST,"weather")
	check(w.road_water == 0 and not rain._fall.visible and p.climate.cloud > .9,"Dry cloud cover")
	menu._change(Weather.HAZE,"weather")
	var reach: float = p.env.fog_depth_end
	menu._change(Weather.FOG,"weather")
	check(p.env.fog_depth_end < reach and p.env.fog_depth_begin > 2 and p.env.fog_density > .9,"Dense fog, protected near field")
	check(not rain._fall.visible and rain._rain == 0.0,"No rain in fog")
	menu._change(Weather.WET,"weather")
	w._dry_road(77.0)
	var film: float = w.road_water
	menu._change(1,"weather_cycle")
	check(absf(film-w.road_water)<.001,"No jump from partly evaporated road")
	menu._change(Weather.STORM,"weather")
	var storm = p._storm
	storm._next = 0.0
	p._update_atmosphere(.08)
	check(storm._light.visible and storm._delay > 1.0,"Lightning precedes thunder")
	p._update_atmosphere(.8)
	check(not storm._light.visible and storm._delay > 0,"Transient light decays")
	menu._change(Weather.CLEAR,"weather")
	check(storm._delay < 0 and not storm._thunder.playing and not rain._fall.visible,"Clean dry reset")
	menu.state.weather_fx = 0
	menu._change(Weather.STORM,"weather")
	storm._next = 0.0
	p._update_atmosphere(.08)
	check(not storm._light.visible and w.road_water==1.0,"No flash at minimum detail")
	menu._change(Weather.CLEAR,"weather")
	menu._change(1,"weather_cycle")
	w._advance_weather_cycle(40)
	check(p.climate.cloud>.9 and w.road_water==0,"Clouds before rain")
	w._advance_weather_cycle(226)
	check(p.climate.mist>.99 and w.current_rain()==0,"Fog follows rain")
	menu.open()
	menu._change(Weather.STORM,"weather")
	menu._cancel()
	check(p.climate.mist>.99 and menu.state.weather_cycle==1,"Cancel restores front")
	var wheel = w.radial
	wheel.open(4)
	wheel.choose(wheel.items.find("more"))
	wheel.choose(wheel.items.find("weather8"))
	check(not wheel.visible and p.climate.storm==1 and menu.state.weather_cycle==0,"Storm from radial menu")
	menu._change(Weather.CLEAR,"weather")
	w.queue_free()
	await process_frame
	# Dummy playback retires voices on wall time even under --fixed-fps.
	var deadline := Time.get_ticks_msec()+200
	while Time.get_ticks_msec()<deadline:
		OS.delay_msec(4)
		await process_frame
	print("Weather front failures ",failures)
	quit(int(failures>0))
