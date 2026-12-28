extends Control
## One actual settings service; choices hidden if current renderer cannot use them.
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
    [["preset","Профиль",[0,1,2],["Low","Medium","High"]],["fps","Лимит FPS",[30,45,60,90,120,0],["30","45","60","90","120","Нет"]],["scale","Разрешение 3D",[.5,.65,.75,.85,1.,1.25,1.5],["50%","65%","75%","85%","100%","125%","150%"]],["aa","Сглаживание",["off","fxaa","msaa2","msaa4","taa"],["Off","FXAA","MSAA 2×","MSAA 4×","TAA"]],["vsync","VSync",BOOL,OFF_ON],["adaptive","Авторазрешение",BOOL,OFF_ON]],
    [["time","Время суток",[0,1,2,3,4],["День","Ночь","Рассвет","Закат","Цикл"]],["weather","Погода",[0,1,2,3],["Сухо","Мокро","Дождь","Ливень"]],["density","Плотность",[0,1,2],["Normal","Dense","Stress"]],["detail","Детализация",[0,1,2],["Low","Med","High"]],["lamps","Фонари",BOOL,OFF_ON],["quality","Эффекты погоды",[0,1,2],["Low","Med","High"]]],
    [["shadow","Карта теней",[0,1024,2048,4096],["Off","1024","2048","4096"]],["distance","Дальность теней",[20.,35.,55.,75.,100.,150.],["20","35","55","75","100","150"]],["cascades","Каскады",[1,2,4],["1","2","4"]],["af","Фильтрация",[0,1,2,3,4],["Off","2×","4×","8×","16×"]],["probe","Локальные отражения",BOOL,OFF_ON],["glow","Свечение",BOOL,OFF_ON]],
    [["filter","Реконструкция",["bilinear","fsr1","fsr2"],["Linear","FSR 1","FSR 2"]],["sharpness","Резкость",[.25,.5,1.,1.5,2.],[".25",".5","1","1.5","2"]],["ssao","SSAO",BOOL,OFF_ON],["ssr","SSR",BOOL,OFF_ON],["gi","SDFGI",BOOL,OFF_ON],["ssil","SSIL",BOOL,OFF_ON]],
    [["fog","Объёмный туман",BOOL,OFF_ON],["auto_exposure","Автоэкспозиция",BOOL,OFF_ON],["color_grade","Цветокоррекция",BOOL,OFF_ON],["motion_blur","Размытие",BOOL,OFF_ON],["effects","Частицы и брызги",BOOL,OFF_ON],["road_volume","Звук дороги",[0.,.25,.5,.75,1.],["0","25","50","75","100"]]],
    [["wipers","Дворники",[0,1,2,3],["Авто","Выкл.","Медл.","Быстро"]],["finish","Отделка кузова",[0,1,2],["Low","Med","High"]],["dirt","Загрязнение",[0.,.25,.5,.75,1.],["0","25","50","75","100"]],["coat","Лак кузова",BOOL,OFF_ON]]
]
const TABS=["Экран","Мир","Тени и свет","Forward+","Эффекты","Автомобиль"]
var service: Node
var page := 0
var font: Font
var rects: Dictionary={}
var styles: Dictionary={}
var choices: Dictionary={}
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

func open_menu() -> void:
    if is_instance_valid(service):
        page=0
        show()
        queue_redraw()

func close_menu() -> void:
    hide()

func _value(key:String,value:Variant) -> void:
    if not is_instance_valid(service):return
    if key=="preset":
        profile=int(value)
        var presets: Array=[
            {"scale":.65,"aa":"fxaa","shadow":1024,"distance":35.0,"cascades":1,"density":0,"detail":0,"quality":0,"probe":false,"glow":false,"af":1,"adaptive":false},
            {"scale":.85,"aa":"fxaa","shadow":2048,"distance":45.0,"cascades":2,"density":1,"detail":1,"quality":1,"probe":false,"glow":false,"af":2,"adaptive":false},
            {"scale":1.0,"aa":"fxaa","shadow":2048,"distance":55.0,"cascades":2,"density":1,"detail":2,"quality":2,"probe":false,"glow":false,"af":3,"adaptive":false}]
        service.apply_settings(presets[profile])
    else:
        profile=-1
        service.set_quality(key,value)
    service.save_settings()
    queue_redraw()

func _input(event:InputEvent) -> void:
    if not visible:return
    if event is InputEventScreenTouch:
        if event.pressed and not event.canceled:_press_at(event.position)
        get_viewport().set_input_as_handled()
    elif event is InputEventScreenDrag:get_viewport().set_input_as_handled()
    elif event is InputEventMouseButton:
        if event.button_index==MOUSE_BUTTON_LEFT and event.pressed:_press_at(event.position)
        get_viewport().set_input_as_handled()
    elif event is InputEventKey and event.pressed and not event.echo:
        if event.keycode==KEY_ESCAPE:close_menu()
        get_viewport().set_input_as_handled()

func _press_at(pos:Vector2) -> void:
    for key in rects:
        if not (rects[key] as Rect2).has_point(pos):continue
        if key=="back":close_menu()
        elif key.begins_with("page_"):page=int(key.get_slice("_",1));queue_redraw()
        elif key=="reset":_value("preset",2)
        elif choices.has(key):
            var chosen:Array=choices[key]
            _value(chosen[0],chosen[1])
        return

func _text(s:String,pos:Vector2,px:int,color:Color=TEXT) -> void:
    draw_string(font,pos,s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)
func _center(s:String,r:Rect2,px:int,color:Color=TEXT) -> void:
    _text(s,Vector2(r.get_center().x-font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x*.5,r.get_center().y+px*.35),px,color)

func _draw() -> void:
    if not visible or font==null or not is_instance_valid(service):return
    rects.clear();choices.clear()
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
    var reset:=Rect2(Vector2(x,p.end.y-65*s),Vector2(nav_w,41*s));draw_style_box(styles.chip,reset);_center("High preset",reset,roundi(13*s),MUTED);rects.reset=reset
    var right:=p.position.x+214*s;var rw:=p.end.x-right-24*s
    var rows:Array=[]
    for row in PAGES[page]:
        var key:String=row[0]
        if key=="preset" or service.available(key):
            rows.append(row)
    if rows.is_empty():
        _text("Этот рендерер не поддерживает параметры раздела.",Vector2(right,p.position.y+130*s),roundi(18*s),MUTED)
        return
    var rh:=minf(84*s,(h-145*s)/float(rows.size()))
    for i in rows.size():
        var row:Array=rows[i];var key:String=row[0];var card:=Rect2(right,p.position.y+86*s+i*rh,rw,rh-6*s)
        draw_style_box(styles.card,card)
        var lw:=rw*.37
        _text(row[1],card.position+Vector2(15*s,28*s),roundi(17*s))
        var allowed:Array=service.allowed_values(key) if key!="preset" else []
        var indexes:Array=[]
        for j in row[2].size():
            if not allowed.is_empty() and row[2][j] not in allowed:continue
            if key=="scale" and float(row[2][j])>1.0 and bool(service.get("mobile")):continue
            indexes.append(j)
        var gap:=5*s;var cw:=(rw-lw-18*s-gap*float(indexes.size()-1))/maxi(1,indexes.size())
        for col in indexes.size():
            var j:int=indexes[col]
            var chip:=Rect2(card.position+Vector2(lw+float(col)*(cw+gap),maxf(10*s,(card.size.y-44*s)/2)),Vector2(cw,44*s))
            var value:Variant=profile if key=="preset" else state.get(key)
            var active:bool=value==row[2][j] or (value is float and row[2][j] is float and is_equal_approx(value,row[2][j]))
            draw_style_box(styles.active if active else styles.chip,chip)
            _center(row[3][j],chip,roundi(12*s),ACCENT if active else TEXT)
            var id:=key+":"+str(j)
            rects[id]=chip
            choices[id]=[key,row[2][j]]
    _text("Сохраняется автоматически   •   "+str(service.get("renderer")).to_upper(),Vector2(right,p.end.y-18*s),roundi(13*s),MUTED)
