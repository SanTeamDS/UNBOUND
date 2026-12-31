extends Control
## Full control setup panel. It is intentionally independent from graphics settings.
signal closed
const Print := preload("res://lab/SettingsPrint.gd")
const PROFILE_PATH := "/root/ControlProfile"
var profile:Node
var settings:Control
var foot_hint:Label
var tabs:HBoxContainer
var body:VBoxContainer
var scroll:ScrollContainer
var mode := 0
var capture_action := ""
var capture_pad := false
var restore_focus := ""
var back_button: Button
var finger := -1
var origin := Vector2.ZERO
var start_scroll := 0
var scrolling := false

func _ready() -> void:
    profile = get_node_or_null(PROFILE_PATH)
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_STOP
    _build()
    hide()

func open(device := 0) -> void:
    if not is_instance_valid(profile): profile = get_node_or_null(PROFILE_PATH)
    capture_action = ""
    finger = -1
    show()
    _set_mode([1,3,2,0][device])

func _build() -> void:
    var bg := ColorRect.new(); bg.color=Print.PAPER; bg.draw.connect(Print.grain.bind(bg)); bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT); bg.mouse_filter=MOUSE_FILTER_IGNORE; add_child(bg)
    var margin:=MarginContainer.new(); margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT); margin.add_theme_constant_override("margin_left",48); margin.add_theme_constant_override("margin_right",48); margin.add_theme_constant_override("margin_top",30); margin.add_theme_constant_override("margin_bottom",30); add_child(margin)
    var root:=VBoxContainer.new(); root.add_theme_constant_override("separation",16); margin.add_child(root)
    var head:=HBoxContainer.new(); root.add_child(head)
    head.add_child(Print.brand())
    var title:=Label.new(); title.add_theme_font_override("font",Print.Fonts.font(true)); title.text="НАСТРОЙКИ УПРАВЛЕНИЯ"; title.add_theme_font_size_override("font_size",30); title.size_flags_horizontal=Control.SIZE_EXPAND_FILL; head.add_child(title)
    back_button = Button.new()
    back_button.text="Назад"; back_button.pressed.connect(func(): hide(); closed.emit()); head.add_child(back_button)
    tabs=HBoxContainer.new(); tabs.add_theme_constant_override("separation",8); root.add_child(tabs)
    for i in 4:
        var b:=Button.new(); b.size_flags_horizontal=SIZE_EXPAND_FILL; Print.tab_style(b); b.text=["Клавиатура","Мышь","Геймпад","Сенсорный экран"][i]; b.pressed.connect(_set_mode.bind([1,3,2,0][i])); tabs.add_child(b)
    scroll=ScrollContainer.new(); scroll.follow_focus=true; scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_RESERVE; scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL; root.add_child(scroll)
    body=VBoxContainer.new(); body.add_theme_constant_override("separation",8); body.size_flags_horizontal=Control.SIZE_EXPAND_FILL; scroll.add_child(body)
    var reset:=Button.new()
    reset.text="Сбросить все профили управления"
    reset.pressed.connect(func():
        capture_action=""
        if settings.bindings:
            settings.bindings.keys=settings.bindings.DEFAULTS.duplicate()
        profile.reset_defaults()
        _refresh())
    root.add_child(reset)

func _set_mode(value:int) -> void:
    capture_action=""
    restore_focus=""
    mode=value
    scroll.scroll_vertical=0
    _refresh()
    for tab in tabs.get_children():
        tab.toggle_mode=true
        tab.set_pressed_no_signal(tab.get_index() == [1,3,2,0].find(mode))
        if tab.button_pressed: tab.grab_focus()

func _clear_body() -> void:
    if settings.bindings:
        settings.bindings.pending=""
        settings.bindings.buttons.clear()
    for child in body.get_children():
        body.remove_child(child)
        child.queue_free()

func _heading(text:String) -> void:
    body.add_child(Print.group_title(text))

func _row(label:String) -> HBoxContainer:
    var row:=HBoxContainer.new(); row.custom_minimum_size.y=46; body.add_child(row)
    var l:=Label.new(); l.text=label; l.size_flags_horizontal=Control.SIZE_EXPAND_FILL; l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER; row.add_child(l)
    return row

func _slider_row(label:String, value:float, min_value:float, max_value:float, changed:Callable) -> void:
    var row:=_row(label); var slider:=HSlider.new(); slider.min_value=min_value; slider.max_value=max_value; slider.step=.01; slider.value=value; slider.custom_minimum_size.x=280; slider.value_changed.connect(changed); row.add_child(slider)
    var value_label:=Label.new(); value_label.text=" %.2f" % value; value_label.custom_minimum_size.x=58; row.add_child(value_label); slider.value_changed.connect(func(v): value_label.text=" %.2f" % v)

func _refresh() -> void:
    if not is_instance_valid(profile): return
    _clear_body()
    if mode==0:
        _heading("Сенсорные кнопки")
        var hint:=Label.new(); hint.text="Для каждой кнопки можно отдельно задать размер, прозрачность и положение. Настройки сохраняются в профиле телефона."; hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; body.add_child(hint)
        for action in profile.ACTIONS:
            if not profile.touch.has(action): continue
            var row:=_row(profile.LABELS[action])
            var edit:=Button.new()
            edit.text="Открыть редактор"
            edit.pressed.connect(_edit_touch.bind(action))
            row.add_child(edit)
        _slider_row("Общая чувствительность взгляда",profile.look_sensitivity,.2,3.0,func(v): profile.look_sensitivity=v; profile.save_profile())
    elif mode==3:
        _heading("Мышь")
        _slider_row("Чувствительность мыши",profile.mouse_sensitivity,.1,4.0,func(v): profile.mouse_sensitivity=v; profile.save_profile())
        _slider_row("Чувствительность взгляда",profile.look_sensitivity,.1,4.0,func(v): profile.look_sensitivity=v; profile.save_profile())
    elif mode==1:
        if settings.bindings:
            _heading("Пешком")
            foot_hint=Label.new()
            foot_hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
            foot_hint.text="Изменения пешего управления применяются при сохранении настроек."
            body.add_child(foot_hint)
            settings.bindings.build(body,foot_hint)
        _heading("Автомобиль и общие действия")
    else:
        var device:int = settings.lab.driver.pad if settings.lab.driver else -1
        _heading(Input.get_joy_name(device) if device >= 0 else "Геймпад не подключён")
        if settings.lab.driver:
            var row := _row("LB / RB за рулём")
            var bumpers := Button.new()
            var choices := ["Дворники / дальний","Тормоз / газ"]
            bumpers.text = choices[int(profile.bumper_pedals)]
            bumpers.pressed.connect(func():
                profile.bumper_pedals = not profile.bumper_pedals
                profile.save_profile()
                bumpers.text = choices[int(profile.bumper_pedals)])
            row.add_child(bumpers)
        _slider_row("Чувствительность левого стика",profile.left_stick_sensitivity,.2,3.0,func(v): profile.left_stick_sensitivity=v; profile.save_profile())
        _slider_row("Чувствительность правого стика",profile.right_stick_sensitivity,.2,3.0,func(v): profile.right_stick_sensitivity=v; profile.save_profile())
        _slider_row("Мёртвая зона левого стика",profile.left_deadzone,0.0,.4,func(v): profile.left_deadzone=v; profile.save_profile())
        _slider_row("Мёртвая зона правого стика",profile.right_deadzone,0.0,.4,func(v): profile.right_deadzone=v; profile.save_profile())
        _slider_row("Мёртвая зона курков",profile.trigger_deadzone,0.0,.25,func(v): profile.trigger_deadzone=v; profile.save_profile())
    if mode==2: _heading("Назначения кнопок")
    if mode in [1,2]:
        for action in profile.ACTIONS:
            if mode==1 and action=="jump": continue
            _binding_row(action)

func _binding_row(action:String) -> void:
    var row := _row(profile.LABELS[action])
    var bind := Button.new()
    bind.custom_minimum_size.x = 200
    bind.text = profile.key_name(action) if mode==1 else profile.pad_name(action)
    if capture_action==action:
        bind.text = "Нажмите клавишу…" if mode==1 else "Нажмите кнопку или отклоните стик…"
    bind.pressed.connect(_capture_key.bind(action) if mode==1 else _capture_gamepad.bind(action))
    row.add_child(bind)
    if action == restore_focus:
        bind.grab_focus()
        restore_focus = ""
    var clear := Button.new()
    clear.text = "Без назначения"
    clear.pressed.connect(func():
        capture_action = ""
        if mode==1:
            profile.clear_key(action)
        else:
            profile.pad[action]={}
            profile.save_profile()
        restore_focus=action
        _refresh())
    row.add_child(clear)

func _edit_touch(action:String) -> void:
    var data:Dictionary=profile.touch[action]
    _clear_body()
    scroll.scroll_vertical=0
    _heading(profile.LABELS[action])
    var draft := data.duplicate()
    _slider_row("Положение X",data.position.x,0.,1.,func(v): draft.position.x=v)
    _slider_row("Положение Y",data.position.y,0.,1.,func(v): draft.position.y=v)
    _slider_row("Размер",data.size,.5,2.,func(v): draft.size=v)
    _slider_row("Прозрачность",data.alpha,.1,1.,func(v): draft.alpha=v)
    var save := Button.new()
    save.text="Сохранить"
    save.pressed.connect(func():
        profile.set_touch(action,draft.position,draft.size,draft.alpha)
        _set_mode(0))
    body.add_child(save)
    var cancel := Button.new()
    cancel.text="Отмена"
    cancel.pressed.connect(_set_mode.bind(0))
    body.add_child(cancel)
    body.get_child(1).get_child(1).grab_focus()

func _capture_key(action:String) -> void:
    restore_focus=action; capture_action=action; capture_pad=false; _refresh()

func _capture_gamepad(action:String) -> void:
    restore_focus=action; capture_action=action; capture_pad=true; _refresh()

func _input(event:InputEvent) -> void:
    if not is_visible_in_tree(): return
    if settings.bindings and settings.bindings.pending!="":
        settings.bindings.capture(event,foot_hint)
        get_viewport().set_input_as_handled()
        return
    # The project disables global mouse emulation. Forward one finger to native UI.
    if event is InputEventScreenTouch or event is InputEventScreenDrag:
        if event is InputEventScreenTouch and event.pressed and finger < 0:
            finger = event.index
            origin = event.position
            scrolling = false
            start_scroll = scroll.scroll_vertical
        if finger != event.index: return
        if event is InputEventScreenDrag and scroll.get_global_rect().has_point(origin):
            var delta:Vector2 = event.position-origin
            if absf(delta.y)>12 and absf(delta.y)>absf(delta.x):
                scrolling=true
            if scrolling:
                scroll.scroll_vertical=start_scroll-roundi(delta.y)
        var mouse:InputEventMouse
        if event is InputEventScreenTouch:
            mouse = InputEventMouseButton.new()
            mouse.button_index = MOUSE_BUTTON_LEFT
            mouse.pressed = event.pressed
            if not event.pressed: finger = -1
        else:
            mouse = InputEventMouseMotion.new()
            mouse.relative = event.relative
            mouse.button_mask = MOUSE_BUTTON_MASK_LEFT
        mouse.position = Vector2(-1,-1) if scrolling else event.position
        mouse.global_position = mouse.position
        get_viewport().set_input_as_handled()
        get_viewport().push_input(mouse,true)
        return
    var escape:bool = event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE
    var back:bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
    if capture_action.is_empty():
        if escape or back:
            get_viewport().set_input_as_handled()
            hide()
            closed.emit()
        return
    if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion): return
    get_viewport().set_input_as_handled()
    restore_focus = capture_action
    if escape:
        capture_action = ""
    elif not capture_pad and event is InputEventKey and event.pressed and not event.echo:
        profile.set_key(capture_action,event.physical_keycode if event.physical_keycode else event.keycode)
    elif capture_pad and event is InputEventJoypadButton and event.pressed:
        profile.set_pad_button(capture_action,event.button_index)
    elif capture_pad and event is InputEventJoypadMotion and absf(event.axis_value)>.65:
        profile.set_pad_axis(capture_action,event.axis,1 if event.axis_value>0 else -1)
    else:
        return
    capture_action=""
    capture_pad=false
    _refresh()
