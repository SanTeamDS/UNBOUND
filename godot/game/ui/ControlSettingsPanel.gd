extends Control
## Full control setup panel. It is intentionally independent from graphics settings.
signal closed
const PROFILE_PATH := "/root/ControlProfile"
var profile:Node
var tabs:HBoxContainer
var body:VBoxContainer
var scroll:ScrollContainer
var mode := 0
var catalog_mode := true
var catalog_buttons:Array[Button] = []
var capture_action := ""
var capture_pad := false
var touch_values:Dictionary = {}

func _ready() -> void:
    profile = get_node_or_null(PROFILE_PATH)
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_STOP
    _build()
    hide()

func open() -> void:
    if not is_instance_valid(profile): profile = get_node_or_null(PROFILE_PATH)
    catalog_mode = true
    show()
    _refresh()
    grab_focus()

func _build() -> void:
    var bg := ColorRect.new(); bg.color=Color(0.02,0.03,0.04,.97); bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT); bg.mouse_filter=MOUSE_FILTER_IGNORE; add_child(bg)
    var margin:=MarginContainer.new(); margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT); margin.add_theme_constant_override("margin_left",48); margin.add_theme_constant_override("margin_right",48); margin.add_theme_constant_override("margin_top",30); margin.add_theme_constant_override("margin_bottom",30); add_child(margin)
    var root:=VBoxContainer.new(); root.add_theme_constant_override("separation",16); margin.add_child(root)
    var head:=HBoxContainer.new(); root.add_child(head)
    var title:=Label.new(); title.text="НАСТРОЙКИ УПРАВЛЕНИЯ"; title.add_theme_font_size_override("font_size",30); title.size_flags_horizontal=Control.SIZE_EXPAND_FILL; head.add_child(title)
    var back:=Button.new(); back.text="Назад"; back.pressed.connect(func(): hide(); closed.emit()); head.add_child(back)
    tabs=HBoxContainer.new(); tabs.add_theme_constant_override("separation",8); root.add_child(tabs)
    for i in 4:
        var b:=Button.new(); b.text=["Клавиатура","Мышь","Геймпад","Сенсорный экран"][i]; b.pressed.connect(_set_mode.bind([1,3,2,0][i])); tabs.add_child(b)
    scroll=ScrollContainer.new(); scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL; root.add_child(scroll)
    body=VBoxContainer.new(); body.add_theme_constant_override("separation",8); body.size_flags_horizontal=Control.SIZE_EXPAND_FILL; scroll.add_child(body)
    var reset:=Button.new(); reset.text="Сбросить все профили управления"; reset.pressed.connect(func(): profile.reset_defaults()); root.add_child(reset)

func _set_mode(value:int) -> void:
    mode=value; catalog_mode=false; _refresh()

func _clear_body() -> void:
    for child in body.get_children(): child.queue_free()

func _heading(text:String) -> void:
    var l:=Label.new(); l.text=text; l.add_theme_font_size_override("font_size",22); body.add_child(l)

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
    catalog_buttons.clear()
    if catalog_mode:
        tabs.hide()
        var title:=Label.new(); title.text="НАЗНАЧЕНИЯ УСТРОЙСТВ"; title.add_theme_font_size_override("font_size",24); body.add_child(title)
        var hint:=Label.new(); hint.text="Выберите отдельный раздел. Настройки сохраняются независимо для каждого типа устройства."; hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; body.add_child(hint)
        for i in 4:
            var card:=Button.new(); card.text=["Клавиатура","Мышь","Геймпад","Сенсорное управление"][i]; card.custom_minimum_size.y=64; card.focus_mode=Control.FOCUS_ALL; card.pressed.connect(_set_mode.bind([1,3,2,0][i])); body.add_child(card); catalog_buttons.append(card)
        if not catalog_buttons.is_empty(): catalog_buttons[0].grab_focus()
        return
    tabs.show()
    if mode==0:
        _heading("Сенсорные кнопки")
        var hint:=Label.new(); hint.text="Для каждой кнопки можно отдельно задать размер, прозрачность и положение. Настройки сохраняются в профиле телефона."; hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; body.add_child(hint)
        for action in profile.ACTIONS:
            if not profile.touch.has(action): continue
            var data:Dictionary=profile.touch[action]; var row:=_row(profile.LABELS[action]); var edit:=Button.new(); edit.text="Открыть редактор"; edit.pressed.connect(_edit_touch.bind(action)); row.add_child(edit)
        _slider_row("Общая чувствительность взгляда",profile.look_sensitivity,.2,3.0,func(v): profile.look_sensitivity=v; profile.save_profile())
    elif mode==3:
        _heading("Мышь")
        _slider_row("Чувствительность мыши",profile.mouse_sensitivity,.1,4.0,func(v): profile.mouse_sensitivity=v; profile.save_profile())
        _slider_row("Чувствительность взгляда",profile.look_sensitivity,.1,4.0,func(v): profile.look_sensitivity=v; profile.save_profile())
    elif mode==1:
        _heading("Клавиатура")
        _slider_row("Чувствительность мыши",profile.mouse_sensitivity,.1,4.0,func(v): profile.mouse_sensitivity=v; profile.save_profile())
        _slider_row("Чувствительность взгляда",profile.look_sensitivity,.1,4.0,func(v): profile.look_sensitivity=v; profile.save_profile())
        for action in profile.ACTIONS:
            var row:=_row(profile.LABELS[action]); var bind:=Button.new(); bind.text=profile.key_name(action); bind.pressed.connect(_capture_key.bind(action)); row.add_child(bind); var clear:=Button.new(); clear.text="Без назначения"; clear.pressed.connect(func(): profile.clear_key(action); _refresh()); row.add_child(clear)
        if not capture_action.is_empty():
            var info:=Label.new(); info.text="Нажмите любую клавишу для «%s». Esc отменяет." % profile.LABELS[capture_action]; body.add_child(info)
    else:
        _heading("Геймпад")
        var hint:=Label.new(); hint.text="Назначение принимает любую кнопку, включая дополнительные кнопки Elite. Для оси нажмите/отклоните нужный стик или курок."; hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; body.add_child(hint)
        _slider_row("Чувствительность левого стика",profile.left_stick_sensitivity,.2,3.0,func(v): profile.left_stick_sensitivity=v; profile.save_profile())
        _slider_row("Чувствительность правого стика",profile.right_stick_sensitivity,.2,3.0,func(v): profile.right_stick_sensitivity=v; profile.save_profile())
        _slider_row("Мёртвая зона левого стика",profile.left_deadzone,0.0,.4,func(v): profile.left_deadzone=v; profile.save_profile())
        _slider_row("Мёртвая зона правого стика",profile.right_deadzone,0.0,.4,func(v): profile.right_deadzone=v; profile.save_profile())
        _slider_row("Мёртвая зона курков",profile.trigger_deadzone,0.0,.25,func(v): profile.trigger_deadzone=v; profile.save_profile())
        for action in profile.ACTIONS:
            var row:=_row(profile.LABELS[action]); var bind:=Button.new(); bind.text=profile.pad_name(action); bind.pressed.connect(_capture_gamepad.bind(action)); row.add_child(bind); var clear:=Button.new(); clear.text="Без назначения"; clear.pressed.connect(func(): profile.pad[action]={}; profile.save_profile(); _refresh()); row.add_child(clear)
        if not capture_action.is_empty() and capture_pad:
            var info:=Label.new(); info.text="Нажмите кнопку или отклоните ось для «%s». Esc отменяет." % profile.LABELS[capture_action]; body.add_child(info)

func _edit_touch(action:String) -> void:
    var data:Dictionary=profile.touch[action]
    var dialog:=AcceptDialog.new(); dialog.title="Сенсор: "+profile.LABELS[action]; dialog.ok_button_text="Сохранить"
    var box:=VBoxContainer.new(); dialog.add_child(box)
    var x:=SpinBox.new(); x.min_value=0.; x.max_value=1.; x.step=.01; x.value=float(data.position.x); box.add_child(Label.new()); box.get_child(box.get_child_count()-1).text="Положение X"; box.add_child(x)
    var y:=SpinBox.new(); y.min_value=0.; y.max_value=1.; y.step=.01; y.value=float(data.position.y); box.add_child(Label.new()); box.get_child(box.get_child_count()-1).text="Положение Y"; box.add_child(y)
    var size:=SpinBox.new(); size.min_value=.5; size.max_value=2.; size.step=.05; size.value=float(data.size); box.add_child(Label.new()); box.get_child(box.get_child_count()-1).text="Размер"; box.add_child(size)
    var alpha:=SpinBox.new(); alpha.min_value=.1; alpha.max_value=1.; alpha.step=.05; alpha.value=float(data.alpha); box.add_child(Label.new()); box.get_child(box.get_child_count()-1).text="Прозрачность"; box.add_child(alpha)
    dialog.confirmed.connect(func(): profile.set_touch(action,Vector2(x.value,y.value),size.value,alpha.value); _refresh())
    add_child(dialog); dialog.popup_centered(Vector2i(430,330))

func _capture_key(action:String) -> void:
    capture_action=action; capture_pad=false; _refresh()

func _capture_gamepad(action:String) -> void:
    capture_action=action; capture_pad=true; _refresh()

func _unhandled_input(event:InputEvent) -> void:
    if not visible: return
    if catalog_mode:
        if event is InputEventJoypadButton and event.pressed:
            if event.button_index==JOY_BUTTON_B: hide(); closed.emit()
            elif event.button_index==JOY_BUTTON_A and get_viewport().gui_get_focus_owner() is BaseButton: (get_viewport().gui_get_focus_owner() as BaseButton).pressed.emit()
            get_viewport().set_input_as_handled()
        elif event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
            hide(); closed.emit(); get_viewport().set_input_as_handled()
        return
    if capture_action.is_empty():
        if event is InputEventJoypadButton and event.pressed and event.button_index==JOY_BUTTON_B:
            catalog_mode=true; _refresh(); get_viewport().set_input_as_handled()
        return
    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode==KEY_ESCAPE: capture_action=""; _refresh(); return
        profile.set_key(capture_action,event.physical_keycode if event.physical_keycode else event.keycode); capture_action=""; _refresh(); get_viewport().set_input_as_handled()
    elif capture_pad and event is InputEventJoypadButton and event.pressed:
        profile.set_pad_button(capture_action,event.button_index); capture_action=""; capture_pad=false; _refresh(); get_viewport().set_input_as_handled()
    elif capture_pad and event is InputEventJoypadMotion and absf(event.axis_value)>.65:
        profile.set_pad_axis(capture_action,event.axis,1 if event.axis_value>0 else -1); capture_action=""; capture_pad=false; _refresh(); get_viewport().set_input_as_handled()