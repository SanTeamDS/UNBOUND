extends Control
## One actual settings service; choices hidden if current renderer cannot use them.
signal closed

const BG=Color(.026,.047,.06,.98)
const CARD=Color(.060,.093,.111,.98)
const BORDER=Color(.26,.40,.44,.8)
const TEXT=Color(.94,.96,.96)
const MUTED=Color(.60,.69,.71)
const ACCENT=Color(.35,.86,.73)
const OFF_ON=["Выкл.","Вкл."]
const BOOL=[false,true]
# [key, label, values, short names]; runtime service filters unavailable values.
const PAGES=[
    [["preset","Профиль",[0,1,2,3],["Low","Medium","High","Ультра+"]],["fps","Лимит FPS",[30,45,60,90,120,0],["30","45","60","90","120","Нет"]],["scale","Разрешение 3D",[.5,.65,.75,.85,1.,1.25,1.5],["50%","65%","75%","85%","100%","125%","150%"]],["aa","Сглаживание",["off","fxaa","msaa2","msaa4","taa"],["Off","FXAA","MSAA 2×","MSAA 4×","TAA"]],["vsync","VSync",BOOL,OFF_ON],["adaptive","Авторазрешение",BOOL,OFF_ON]],
    [["time","Время суток",[0,1,2,3,4],["День","Ночь","Рассвет","Закат","Цикл"]],["weather","Погода",[0,1,2,3,4,5,6,7,8],preload("res://game/services/WeatherProfile.gd").LABELS],["density","Плотность",[0,1,2],["Normal","Dense","Stress"]],["detail","Детализация",[0,1,2],["Low","Med","High"]],["lamps","Фонари",BOOL,OFF_ON],["quality","Эффекты погоды",[0,1,2],["Low","Med","High"]]],
    [["shadow","Карта теней",[0,1024,2048,4096],["Off","1024","2048","4096"]],["distance","Дальность теней",[20.,35.,55.,75.,100.,150.],["20","35","55","75","100","150"]],["cascades","Каскады",[1,2,4],["1","2","4"]],["af","Фильтрация",[0,1,2,3,4],["Off","2×","4×","8×","16×"]],["probe","Локальные отражения",BOOL,OFF_ON],["glow","Свечение",BOOL,OFF_ON]],
    [["filter","Реконструкция",["bilinear","fsr1","fsr2"],["Linear","FSR 1","FSR 2"]],["sharpness","Резкость",[.25,.5,1.,1.5,2.],[".25",".5","1","1.5","2"]],["ssao","SSAO",BOOL,OFF_ON],["ssr","SSR",BOOL,OFF_ON],["gi","SDFGI",BOOL,OFF_ON],["ssil","SSIL",BOOL,OFF_ON]],
    [["ssao_quality","Качество SSAO",[0,1,2],["Выкл.","Среднее","Высокое"]],["ssr_quality","Качество SSR",[0,1,2],["Выкл.","Среднее","Высокое"]],["shadow_softness","Мягкость теней",[0,1,2],["Резкие","Баланс","Мягкие"]],["motion_blur_strength","Сила размытия",[0.0,.25,.5,.75,1.0],["0","25","50","75","100"]]],
    [["dlss","DLSS",["off","quality","balanced","performance","ultra_performance"],["Выкл.","Качество","Баланс","Производительность","Ультра-производительность"]],["dlss_mode","Режим DLSS",["quality","balanced","performance","ultra_performance"],["Качество","Баланс","Производительность","Ультра-производительность"]],["dlss_sharpness","Резкость DLSS",[0.0,.25,.5,.75,1.0],["0","25","50","75","100"]],["frame_generation","Генерация кадров",BOOL,OFF_ON],["reflex","NVIDIA Reflex",BOOL,OFF_ON]],
    [["rtgi_quality","Качество RTGI",[0,1,2],["Быстродействие","Баланс","Качество"]],["rt_shadow_quality","Качество RT-теней",[0,1,2],["Быстродействие","Баланс","Качество"]],["rt_reflection_quality","Качество RT-отражений",[0,1,2],["Быстродействие","Баланс","Качество"]],["rt_shadows","RT-тени",BOOL,OFF_ON],["rtgi","RT-глобальное освещение",BOOL,OFF_ON],["rt_wet_road","RT-отражения",BOOL,OFF_ON]],
    [["fog","Объёмный туман",BOOL,OFF_ON],["auto_exposure","Автоэкспозиция",BOOL,OFF_ON],["color_grade","Цветокоррекция",BOOL,OFF_ON],["motion_blur","Размытие",BOOL,OFF_ON],["effects","Частицы и брызги",BOOL,OFF_ON],["road_volume","Звук дороги",[0.,.25,.5,.75,1.],["0","25","50","75","100"]]],
    [["wipers","Дворники",[0,1,2,3],["Авто","Выкл.","Медл.","Быстро"]],["finish","Отделка кузова",[0,1,2],["Low","Med","High"]],["dirt","Загрязнение",[0.,.25,.5,.75,1.],["0","25","50","75","100"]],["coat","Лак кузова",BOOL,OFF_ON]]
]
const TABS=["Экран","Мир","Тени и свет","Forward+","Расширенные","DLSS / кадры","RT-качество","Эффекты","Автомобиль"]
var service: Node
var page := 0
var font: Font
var rects: Dictionary={}
var styles: Dictionary={}
var rows: Array=[]
var cursor:=0
var options: Array[int]=[]
var pending:=0
var stick:=Vector2.ZERO
var held:=false
var pad:=-1
var profile := -1

func _ready() -> void:
    process_mode=Node.PROCESS_MODE_ALWAYS
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    font=ThemeDB.fallback_font
    for row in [["panel",BG,18,BORDER],["card",CARD,11,Color(.19,.28,.31,.45)],["chip",Color(.09,.13,.15,.98),9,Color(.26,.34,.36,.65)],["active",Color(.08,.31,.27,1),9,ACCENT],["tab",Color(.06,.12,.14,1),11,Color(.17,.3,.32,.6)]]:
        var st:=StyleBoxFlat.new()
        st.bg_color=row[1];st.set_corner_radius_all(row[2]);st.set_border_width_all(1);st.border_color=row[3];styles[row[0]]=st
    resized.connect(queue_redraw)
    hide()

func bind_service(p: Node) -> void:
    service=p
    if service.has_signal("settings_changed"):
        service.settings_changed.connect(func(_state:Dictionary): queue_redraw())
    queue_redraw()

func open_menu(device: int = -1) -> void:
    if is_instance_valid(service):
        pad=device
        stick=Vector2.ZERO
        held=false
        options.clear()
        _section(0)
        show()
        queue_redraw()

func close_menu() -> void:
    if not visible: return
    options.clear()
    hide()
    closed.emit()

func back() -> void:
    if options.is_empty():
        close_menu()
    else:
        options.clear()
        rects.clear()
        queue_redraw()

func _value(key:String,value:Variant) -> void:
    if not is_instance_valid(service):return
    if key=="preset":
        if value==3 and not service.forward: return
        profile=int(value)
        var presets: Array=[
            {"scale":.65,"aa":"fxaa","shadow":1024,"distance":35.0,"cascades":1,"density":0,"detail":0,"quality":0,"probe":false,"glow":false,"af":1,"adaptive":false},
            {"scale":.85,"aa":"fxaa","shadow":2048,"distance":45.0,"cascades":2,"density":1,"detail":1,"quality":1,"probe":false,"glow":false,"af":2,"adaptive":false},
            {"scale":1.0,"aa":"fxaa","shadow":2048,"distance":55.0,"cascades":2,"density":1,"detail":2,"quality":2,"probe":false,"glow":false,"af":3,"adaptive":false},
            {"scale":1.0,"aa":"msaa4","shadow":4096,"distance":100.0,"cascades":4,"density":1,"detail":2,"quality":2,"probe":true,"glow":false,"af":4,"adaptive":false}]
        presets[profile].merge({"finish":[0,1,2,2][profile],"coat":profile>0})
        if service.forward:
            presets[profile].merge({"filter":"bilinear","ssao":profile==3,"ssr":profile==3,
                "gi":false,"ssil":false,"fog":false,"auto_exposure":false,"motion_blur":false,"color_grade":false})
        service.apply_settings(presets[profile])
    else:
        profile=-1
        service.set_quality(key,value)
    service.save_settings()
    queue_redraw()

func _section(index: int) -> void:
    page=posmod(index,TABS.size())
    cursor=0
    rows.clear()
    rects.clear()
    for row in PAGES[page]:
        if row[0]=="preset" or service.available(row[0]) or (service.has_method("supported") and service.supported(row[0])):
            rows.append(row)
    queue_redraw()

func _accept() -> void:
    if rows.is_empty(): return
    var row: Array=rows[cursor]
    var key: String=row[0]
    if service.has_method("is_feature_available") and not service.is_feature_available(key):
        options.clear()
        queue_redraw()
        return
    if options.is_empty():
        var allowed: Array=service.allowed_values(key) if key!="preset" else []
        for i in row[2].size():
            if not allowed.is_empty() and row[2][i] not in allowed: continue
            if key=="scale" and row[2][i]>1.0 and service.mobile: continue
            if key=="preset" and i==3 and not service.forward: continue
            options.append(i)
        var current: Variant=profile if key=="preset" else service.settings_snapshot().get(key)
        pending=maxi(0,options.find(row[2].find(current)))
    else:
        var value: Variant=row[2][options[pending]]
        options.clear()
        _value(key,value)
    rects.clear()
    queue_redraw()

func _move(dir: Vector2i) -> void:
    if not options.is_empty():
        pending=posmod(pending+dir.x+dir.y,options.size())
    elif dir.x:
        _section(page+dir.x)
    elif not rows.is_empty():
        cursor=posmod(cursor+dir.y,rows.size())
    queue_redraw()

func _input(event:InputEvent) -> void:
    if not is_visible_in_tree(): return
    get_viewport().set_input_as_handled()
    if event is InputEventScreenTouch:
        if event.pressed and not event.canceled: _press_at(event.position)
    elif event is InputEventMouseButton:
        if event.button_index==MOUSE_BUTTON_LEFT and event.pressed: _press_at(event.position)
    elif event is InputEventKey and event.pressed and not event.echo:
        match event.keycode if event.keycode else event.physical_keycode:
            KEY_ESCAPE: back()
            KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _accept()
            KEY_UP: _move(Vector2i.UP)
            KEY_DOWN: _move(Vector2i.DOWN)
            KEY_LEFT: _move(Vector2i.LEFT)
            KEY_RIGHT: _move(Vector2i.RIGHT)
    elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
        if pad>=0 and event.device!=pad: return
        if event is InputEventJoypadMotion:
            if event.axis not in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]: return
            stick[event.axis]=event.axis_value
            if stick.length()<0.36: held=false
            elif not held and absf(event.axis_value)>0.65:
                held=true
                pad=event.device
                _move((Vector2i.RIGHT if event.axis==JOY_AXIS_LEFT_X else Vector2i.DOWN)*int(signf(event.axis_value)))
            return
        if not event.pressed: return
        pad=event.device
        match event.button_index:
            JOY_BUTTON_A: _accept()
            JOY_BUTTON_B: back()
            JOY_BUTTON_DPAD_UP: _move(Vector2i.UP)
            JOY_BUTTON_DPAD_DOWN: _move(Vector2i.DOWN)
            JOY_BUTTON_DPAD_LEFT: _move(Vector2i.LEFT)
            JOY_BUTTON_DPAD_RIGHT: _move(Vector2i.RIGHT)
            JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
                if options.is_empty(): _section(page+(-1 if event.button_index==JOY_BUTTON_LEFT_SHOULDER else 1))

func _press_at(pos:Vector2) -> void:
    for key in rects:
        if not (rects[key] as Rect2).has_point(pos): continue
        if key=="back": back()
        elif key.begins_with("page_"): _section(int(key.get_slice("_",1)))
        elif key=="profiles":
            _section(0)
            _accept()
        elif key.begins_with("row_"):
            cursor=int(key.get_slice("_",1))
            _accept()
        elif key.begins_with("item_"):
            pending=int(key.get_slice("_",1))
            _accept()
        return
    if not options.is_empty() and not rects.is_empty(): back()

func _text(s:String,pos:Vector2,px:int,color:Color=TEXT) -> void:
    draw_string(font,pos,s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)
func _center(s:String,r:Rect2,px:int,color:Color=TEXT) -> void:
    _text(s,Vector2(r.get_center().x-font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x*.5,r.get_center().y+px*.35),px,color)

func _draw() -> void:
    if not visible or font==null or not is_instance_valid(service):return
    rects.clear()
    var state:Dictionary=service.settings_snapshot()
    draw_rect(Rect2(Vector2.ZERO,size),Color(.008,.015,.022,.78))
    var w:=minf(1080.,size.x-52.);var h:=minf(620.,size.y-42.);var p:=Rect2(size*.5-Vector2(w,h)*.5,Vector2(w,h))
    draw_style_box(styles.panel,p)
    var s:=clampf(minf(w/1080.,h/620.),.45,1.0);var x:=p.position.x+24*s
    _text("UNBOUND / INTEGRATION",Vector2(x,p.position.y+26*s),roundi(13*s),ACCENT)
    _text("Настройки графики",Vector2(x,p.position.y+59*s),roundi(28*s))
    var back:=Rect2(Vector2(p.end.x-128*s,p.position.y+17*s),Vector2(103*s,37*s))
    draw_style_box(styles.chip,back);_center("‹ Назад",back,roundi(15*s));rects.back=back
    var nav_w:=180*s
    for i in TABS.size():
        var tab:=Rect2(Vector2(x,p.position.y+(96+i*60)*s),Vector2(nav_w,50*s));draw_style_box(styles.active if i==page else styles.tab,tab)
        _text(TABS[i],tab.position+Vector2(14*s,31*s),roundi(16*s),ACCENT if i==page else TEXT);rects["page_%d"%i]=tab
    var profiles:=Rect2(Vector2(x,p.end.y-65*s),Vector2(nav_w,41*s))
    draw_style_box(styles.chip,profiles)
    _center("Профили",profiles,roundi(15*s))
    rects.profiles=profiles
    var right:=p.position.x+214*s;var rw:=p.end.x-right-24*s
    if rows.is_empty():
        _text("Этот рендерер не поддерживает параметры раздела.",Vector2(right,p.position.y+130*s),roundi(18*s),MUTED)
        return
    var rh:=minf(84*s,(h-145*s)/float(rows.size()))
    for i in rows.size():
        var row:Array=rows[i];var key:String=row[0];var card:=Rect2(right,p.position.y+86*s+i*rh,rw,rh-6*s)
        draw_style_box(styles.active if i==cursor else styles.card,card)
        rects["row_%d"%i]=card
        _text(row[1],card.position+Vector2(15*s,card.size.y*.5+6*s),roundi(17*s))
        var value: Variant=profile if key=="preset" else state.get(key)
        var selected: int=row[2].find(value)
        var caption: String=row[3][selected] if selected>=0 else ("Свой" if key=="preset" else str(value))
        if service.has_method("is_feature_available") and not service.is_feature_available(key):
            caption="Скоро"
        var field:=Rect2(card.end.x-250*s,card.get_center().y-21*s,234*s,42*s)
        draw_style_box(styles.chip,field)
        _center(caption+"   ▾",field,roundi(16*s))
    _text("Сохраняется автоматически   •   "+str(service.get("renderer")).to_upper(),Vector2(right,p.end.y-18*s),roundi(13*s),MUTED)
    if options.is_empty(): return
    rects.clear()
    draw_rect(Rect2(Vector2.ZERO,size),Color(0,0,0,.62))
    var box_size:=Vector2(420,76+options.size()*54)*s
    var box:=Rect2((size-box_size)*.5,box_size)
    draw_style_box(styles.panel,box)
    _text(rows[cursor][1],box.position+Vector2(20,37)*s,roundi(18*s))
    for i in options.size():
        var item:=Rect2(box.position+Vector2(16,56+i*54)*s,Vector2(388,48)*s)
        draw_style_box(styles.active if i==pending else styles.chip,item)
        _center(rows[cursor][3][options[i]],item,roundi(17*s))
        rects["item_%d"%i]=item
