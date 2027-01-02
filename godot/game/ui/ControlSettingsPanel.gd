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
var cancel_started := -1
const ASSIGN_HOLD_MS := 600
var restore_focus := ""
var back_button: Button
var finger := -1
var touch_action := ""
var touch_editors := {}
var origin := Vector2.ZERO
var start_scroll := 0
var scrolling := false
const Motion := preload("shell/MenuMotion.gd")
const Pad := preload("PadDiagram.gd")
const Models := preload("PadModels.gd")
@onready var model_grid := GridContainer.new()
@onready var pad_view := Pad.new()
@onready var key_view := preload("KeyDiagram.gd").new()
@onready var visual := VBoxContainer.new()
@onready var family_button := Button.new()
@onready var flip := Button.new()
@onready var probe := Button.new()
@onready var help := Label.new()
var selected := ""
var walking := false
var rear := false
var testing := false
var pressed_codes := {}
var analog := Vector4.ZERO
var triggers := Vector2.ZERO
var live := -1
var family := "Xbox"
var bind_buttons := {}
var last_device := -1
var axis_latched := 0
var probe_back_down := false
var mouse_active := false
@onready var reset_button := Button.new()
@onready var reset_timer := Timer.new()

func _ready() -> void:
    profile = get_node_or_null(PROFILE_PATH)
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_STOP
    _build()
    Input.joy_connection_changed.connect(_connection)
    hide()

func open(device := 0) -> void:
    if not is_instance_valid(profile): profile = get_node_or_null(PROFILE_PATH)
    capture_action = ""
    finger = -1
    last_device = settings.lab.driver.pad if settings.lab.driver else -1
    show()
    axis_latched = 0
    _set_mode([1,3,2,0][device])

func _build() -> void:
    var bg := ColorRect.new(); bg.color=Print.PAPER; bg.draw.connect(Print.grain.bind(bg)); bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT); bg.mouse_filter=MOUSE_FILTER_IGNORE; add_child(bg)
    var margin:=MarginContainer.new(); margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT); margin.add_theme_constant_override("margin_left",48); margin.add_theme_constant_override("margin_right",48); margin.add_theme_constant_override("margin_top",30); margin.add_theme_constant_override("margin_bottom",30); add_child(margin)
    var root:=VBoxContainer.new(); root.add_theme_constant_override("separation",16); margin.add_child(root)
    var head:=HBoxContainer.new(); root.add_child(head)
    head.add_child(Print.brand())
    var title:=Label.new(); title.add_theme_font_override("font",Print.Fonts.font(true)); title.text="НАСТРОЙКИ УПРАВЛЕНИЯ"; title.add_theme_font_size_override("font_size",30); title.size_flags_horizontal=Control.SIZE_EXPAND_FILL; head.add_child(title)
    back_button = Button.new()
    back_button.text="Назад"; back_button.pressed.connect(go_back); head.add_child(back_button)
    back_button.custom_minimum_size = Vector2(158,48)
    tabs=HBoxContainer.new(); tabs.add_theme_constant_override("separation",8); root.add_child(tabs)
    for i in 4:
        var b:=Button.new(); b.size_flags_horizontal=SIZE_EXPAND_FILL; Print.tab_style(b); b.text=["Клавиатура","Мышь","Геймпад","Сенсорный экран"][i]; b.custom_minimum_size.y=46; b.pressed.connect(_set_mode.bind([1,3,2,0][i])); tabs.add_child(b)
    var spread := HBoxContainer.new()
    spread.size_flags_vertical = SIZE_EXPAND_FILL
    spread.add_theme_constant_override("separation",18)
    root.add_child(spread)
    scroll=ScrollContainer.new(); scroll.follow_focus=true; scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_RESERVE; scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL; scroll.size_flags_horizontal=SIZE_EXPAND_FILL; scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED; spread.add_child(scroll)
    body=VBoxContainer.new(); body.add_theme_constant_override("separation",5); body.size_flags_horizontal=Control.SIZE_EXPAND_FILL; scroll.add_child(body)
    spread.add_child(visual)
    visual.size_flags_horizontal = SIZE_EXPAND_FILL
    visual.size_flags_stretch_ratio = 1.33
    var tools := HBoxContainer.new()
    visual.add_child(tools)
    for button in [family_button, flip, probe]:
        tools.add_child(button)
        button.size_flags_horizontal = SIZE_EXPAND_FILL
        button.custom_minimum_size.y = 46
        button.add_theme_font_size_override("font_size",16)
        Motion.new().attach(button)
    Print.action_style(flip)
    Print.action_style(probe)
    family_button.pressed.connect(_choose_model)
    model_grid.columns = 2
    model_grid.size_flags_vertical = SIZE_EXPAND_FILL
    visual.add_child(model_grid)
    for index in Models.ORDER:
        var choice := Button.new()
        Print.action_style(choice)
        choice.text = Models.TITLES[index]
        choice.size_flags_horizontal = SIZE_EXPAND_FILL
        choice.size_flags_vertical = SIZE_EXPAND_FILL
        choice.pressed.connect(_set_model.bind(index))
        model_grid.add_child(choice)
        Motion.new().attach(choice)
    model_grid.hide()
    flip.pressed.connect(_flip)
    probe.pressed.connect(_toggle_test)
    for diagram in [pad_view, key_view]:
        visual.add_child(diagram)
        diagram.size_flags_vertical = SIZE_EXPAND_FILL
        diagram.mouse_filter = MOUSE_FILTER_IGNORE
    var footer := HBoxContainer.new()
    root.add_child(footer)
    footer.add_child(help)
    help.size_flags_horizontal = SIZE_EXPAND_FILL
    help.custom_minimum_size.y = 68
    help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    help.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    help.add_theme_color_override("font_color", Print.PAPER)
    var strip := StyleBoxFlat.new()
    strip.bg_color = Print.INK
    strip.content_margin_left = 64
    strip.content_margin_right = 14
    help.add_theme_stylebox_override("normal",strip)
    help.draw.connect(Print.help_icon.bind(help))
    add_child(reset_timer)
    reset_timer.one_shot = true
    reset_timer.timeout.connect(_cancel_reset)
    var reset := reset_button
    reset.text="Сбросить всё"
    reset.pressed.connect(func():
        if reset_timer.is_stopped():
            reset_timer.start(4)
            reset.text = "Подтвердить"
            help.text = "Это восстановит настройки всех устройств. Нажмите ещё раз для сброса."
            return
        _cancel_reset()
        capture_action=""
        if settings.bindings:
            settings.bindings.keys=settings.bindings.DEFAULTS.duplicate()
        profile.reset_defaults()
        _set_mode(mode))
    footer.add_child(reset)
    reset.custom_minimum_size.x = 174
    Print.outline(reset)
    reset.focus_exited.connect(_cancel_reset)
    reset.focus_entered.connect(func(): help.text = "Сброс всех устройств, включая чувствительность и сенсорные кнопки.")

func _cancel_reset() -> void:
    reset_timer.stop()
    reset_button.text = "Сбросить всё"

func _set_mode(value:int) -> void:
    touch_action = ""
    _cancel_reset()
    model_grid.hide()
    probe.show()
    mouse_active = false
    capture_action=""
    restore_focus=""
    _stop_test()
    mode=value
    selected = "accelerate" if mode == 2 or not settings.bindings else "forward"
    walking = mode == 1 and settings.bindings != null
    rear = false
    live = -1
    visual.visible = mode in [1,2]
    family_button.visible = mode == 2
    flip.visible = mode == 2
    key_view.visible = mode == 1
    pad_view.visible = mode == 2
    _clear_signals()
    bind_buttons.clear()
    _family()
    Motion.fade(visual)
    Motion.fade(scroll)
    scroll.scroll_vertical=0
    _refresh()
    for tab in tabs.get_children():
        tab.toggle_mode=true
        tab.set_pressed_no_signal(tab.get_index() == [1,3,2,0].find(mode))
        if tab.button_pressed: tab.grab_focus()

func _clear_body() -> void:
    touch_editors.clear()
    bind_buttons.clear()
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
    var row:=_row(label); var slider:=HSlider.new(); Print.slider_style(slider); slider.min_value=min_value; slider.max_value=max_value; slider.step=.01; slider.value=value; slider.custom_minimum_size.x=150; slider.value_changed.connect(changed); row.add_child(slider)
    var value_label:=Label.new(); value_label.text=" %.2f" % value; value_label.custom_minimum_size.x=58; row.add_child(value_label); slider.value_changed.connect(func(v): value_label.text=" %.2f" % v)

func _refresh() -> void:
    if not is_instance_valid(profile): return
    _clear_body()
    help.text = "Выберите параметр для изменения."
    if mode == 2:
        if "feedback" in settings.lab:
            _slider_row("Сила вибрации",profile.vibration,0.0,1.0,func(v): profile.vibration=v; profile.save_profile())
        if settings.lab.has_method("_profile_action"):
            _heading("Автомобиль")
            for action in ["accelerate","brake","steer_left","steer_right","handbrake","view","camera","horn","lights"]:
                _binding_row(action)
            _driving_rows()
            _heading("Пешком")
            for action in profile.FOOT_ONLY: _binding_row(action)
            _heading("Общие действия")
            for action in profile.COMMON_PAD + ["reset"]: _binding_row(action)
        else:
            _heading("Назначения кнопок")
            for action in profile.ACTIONS: _binding_row(action)
    if mode==0:
        _heading("Сенсорные кнопки")
        var hint:=Label.new(); hint.text="Для каждой кнопки можно отдельно задать размер, прозрачность и положение. Настройки сохраняются в профиле телефона."; hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; body.add_child(hint)
        for action in profile.ACTIONS:
            if not profile.touch.has(action): continue
            var row:=_row(profile.LABELS[action])
            var edit:=Button.new()
            Print.action_style(edit)
            edit.text="Открыть редактор"
            touch_editors[action] = edit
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
            foot_hint.hide()
            body.add_child(foot_hint)
            settings.bindings.build(body,foot_hint)
            for action in settings.bindings.buttons:
                var button: Button = settings.bindings.buttons[action]
                var reset: Button = button.get_parent().get_child(2)
                Print.action_style(reset,true)
                reset.custom_minimum_size.x = 82
                reset.text = "Вернуть"
                reset.pressed.connect(_select.bind(action,true))
                _wire(button,action,true)
                button.pressed.connect(_foot_listen)
        _heading("Общие действия")
    else:
        var device:int = settings.lab.driver.pad if settings.lab.driver else -1
        _heading(Input.get_joy_name(device) if device >= 0 else "Геймпад не подключён")
        if settings.lab.driver:
            var row := _row("Бамперы за рулём")
            var bumpers := Button.new()
            var choices := ["По назначениям","Тормоз / газ"]
            bumpers.text = choices[int(profile.bumper_pedals)]
            bumpers.pressed.connect(func():
                if not profile.bumper_pedals:
                    for code in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
                        var conflict:String = profile.pad_conflict("",code)
                        if conflict != "":
                            help.text = "Для педалей освободите бампер от действия «%s»." % conflict
                            return
                profile.bumper_pedals = not profile.bumper_pedals
                profile.save_profile()
                bumpers.text = choices[int(profile.bumper_pedals)]
                _family()
                _preview())
            row.add_child(bumpers)
        _slider_row("Чувствительность левого стика",profile.left_stick_sensitivity,.2,3.0,func(v): profile.left_stick_sensitivity=v; profile.save_profile())
        _slider_row("Чувствительность правого стика",profile.right_stick_sensitivity,.2,3.0,func(v): profile.right_stick_sensitivity=v; profile.save_profile())
        _slider_row("Мёртвая зона левого стика",profile.left_deadzone,0.0,.4,func(v): profile.left_deadzone=v; profile.save_profile())
        _slider_row("Мёртвая зона правого стика",profile.right_deadzone,0.0,.4,func(v): profile.right_deadzone=v; profile.save_profile())
        _slider_row("Мёртвая зона курков",profile.trigger_deadzone,0.0,.25,func(v): profile.trigger_deadzone=v; profile.save_profile())
    if mode == 1:
        for action in ["interact","map","radial","pause","reset"]:
            _binding_row(action)
        _heading("Автомобиль")
        for action in ["accelerate","brake","steer_left","steer_right","handbrake","view","lights","horn"]:
            _binding_row(action)
        if profile.keys.camera >= 0: _binding_row("camera")
        if not settings.bindings: _binding_row("jump")
        if settings.lab.has_method("_profile_action"): _driving_rows()
    _preview()
    _link_rows()

# A row may contain a binding and a secondary action, or just a slider.
# Keep the column on vertical moves and never search the diagram by distance.
func _link_rows() -> void:
    var rows := []
    for row in body.get_children():
        if not row.visible: continue
        var entries := []
        if row.focus_mode == FOCUS_ALL: entries.append(row)
        for child in row.get_children():
            if child is Control and child.visible and child.focus_mode == FOCUS_ALL:
                entries.append(child)
        if not entries.is_empty(): rows.append(entries)
    if rows.is_empty(): return
    var active := tabs.get_child([1,3,2,0].find(mode))
    for tab in tabs.get_children():
        tab.focus_neighbor_bottom = tab.get_path_to(rows[0][0])
        tab.focus_neighbor_top = tab.get_path_to(back_button)
    back_button.focus_neighbor_bottom = back_button.get_path_to(active)
    for i in rows.size():
        for col in rows[i].size():
            var field:Control = rows[i][col]
            var above:Control = active if i == 0 else rows[i-1][mini(col,rows[i-1].size()-1)]
            var below:Control = reset_button if i+1 == rows.size() else rows[i+1][mini(col,rows[i+1].size()-1)]
            field.focus_neighbor_top = field.get_path_to(above)
            field.focus_neighbor_bottom = field.get_path_to(below)
            if field is Button:
                field.focus_neighbor_left = field.get_path_to(rows[i][maxi(0,col-1)])
                var next:Control = field
                if col+1 < rows[i].size(): next = rows[i][col+1]
                elif visual.visible: next = family_button if mode == 2 else probe
                field.focus_neighbor_right = field.get_path_to(next)
    reset_button.focus_neighbor_top = reset_button.get_path_to(rows[-1][0])
    reset_button.focus_neighbor_bottom = NodePath(".")
    for tool in [family_button,flip,probe]:
        tool.focus_neighbor_top = tool.get_path_to(active)
        tool.focus_neighbor_bottom = tool.get_path_to(rows[0][0])
    for i in model_grid.get_child_count():
        var choice := model_grid.get_child(i)
        choice.focus_neighbor_top = choice.get_path_to(model_grid.get_child(i-2) if i>=2 else family_button)
        choice.focus_neighbor_bottom = choice.get_path_to(model_grid.get_child(i+2) if i+2<model_grid.get_child_count() else choice)

func _driving_rows() -> void:
    for action in profile.DRIVE_KEYS:
        match action:
            "ignition": _heading("Двигатель и коробка передач")
            "high_beam": _heading("Свет и сигналы")
            "telemetry_panel": _heading("Телеметрия и окружение")
        _binding_row(action)

func _binding_row(action:String) -> void:
    var label:String = profile.DRIVE_LABELS[action] if action in profile.DRIVE_KEYS else profile.LABELS[action]
    if action=="camera": label = "Вид · вторая кнопка"
    var row := _row(label)
    var bind := Button.new()
    bind.custom_minimum_size.x = 164
    bind.text = profile.key_name(action) if mode==1 else _pad_name(action)
    if capture_action==action:
        bind.text = "Нажмите клавишу…" if mode==1 else "Жду ввод…"
    bind.pressed.connect(_capture_key.bind(action) if mode==1 else _capture_gamepad.bind(action))
    row.add_child(bind)
    bind_buttons[action] = bind
    _wire(bind,action,false)
    if action == restore_focus:
        bind.grab_focus()
        _reveal_binding(bind)
        restore_focus = ""
    var clear := Button.new()
    Print.action_style(clear,true)
    clear.custom_minimum_size.x = 82
    var restore_auto:bool = mode == 2 and action in profile.AUTO_BUTTONS and profile.pad.has(action) and profile.pad[action].is_empty()
    clear.text = "Вернуть" if restore_auto else "Снять"
    clear.focus_entered.connect(_select.bind(action,false))
    clear.mouse_entered.connect(_hover.bind(action,false))
    clear.pressed.connect(func():
        capture_action = ""
        if mode==1:
            profile.clear_key(action)
        else:
            if restore_auto: profile.pad.erase(action)
            else: profile.pad[action]={}
            profile.save_profile()
        restore_focus=action
        _refresh())
    row.add_child(clear)

func _reveal_binding(button:Button) -> void:
    # Container children still have zero-sized rects during a rebuild.
    await get_tree().process_frame
    if is_instance_valid(button) and button.is_inside_tree() and button.has_focus():
        scroll.ensure_control_visible(button)

func _edit_touch(action:String) -> void:
    touch_action = action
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
    save.text="Применить"
    help.text = "Примените изменения к кнопке. «Назад» отменяет правки этой кнопки и возвращает к списку."
    save.pressed.connect(func():
        profile.set_touch(action,draft.position,draft.size,draft.alpha)
        _return_to_touch_list())
    body.add_child(save)
    var cancel := Button.new()
    cancel.text="Отмена"
    cancel.pressed.connect(_return_to_touch_list)
    body.add_child(cancel)
    _link_rows()
    body.get_child(1).get_child(1).grab_focus()

func _return_to_touch_list() -> void:
    var action := touch_action
    _set_mode(0)
    if touch_editors.has(action):
        touch_editors[action].grab_focus()
        _reveal_binding(touch_editors[action])

func _capture_key(action:String) -> void:
    restore_focus=action; capture_action=action; capture_pad=false; _refresh()

func _capture_gamepad(action:String) -> void:
    cancel_started = -1
    restore_focus=action; capture_action=action; capture_pad=true; _refresh()

func _input(event:InputEvent) -> void:
    if not is_visible_in_tree(): return
    if capture_action != "" and ((event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed)):
        capture_action = ""
        _refresh()
        get_viewport().set_input_as_handled()
        return
    if event is InputEventMouseMotion and event.relative.length_squared() > 0: mouse_active = true
    elif event is InputEventJoypadButton or event is InputEventKey or event is InputEventJoypadMotion: mouse_active = false
    if model_grid.visible and ((event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE) or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B)):
        _close_models()
        get_viewport().set_input_as_handled()
        return
    if mode == 2 and (event is InputEventJoypadButton or event is InputEventJoypadMotion):
        _read_pad(event)
    if testing and _probe_input(event):
        get_viewport().set_input_as_handled()
        return
    if settings.bindings and settings.bindings.pending!="":
        if event is InputEventKey and event.pressed:
            var code:int = event.physical_keycode if event.physical_keycode else event.keycode
            if code != KEY_ESCAPE:
                for action in ["interact","map","radial","pause","reset"]:
                    if code == profile.keys[action]:
                        help.text = "Клавиша занята общим действием «%s»." % profile.LABELS[action]
                        get_viewport().set_input_as_handled()
                        return
        settings.bindings.capture(event,foot_hint)
        _preview()
        if settings.bindings.pending != "": help.text = foot_hint.text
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
    var escape:bool = event is InputEventKey and event.pressed and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE)
    var back:bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
    if capture_action.is_empty():
        if event is InputEventJoypadButton and event.pressed and mode == 2 and last_device != event.device:
            last_device = event.device
            _family()
            _preview()
        if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_A:
            var owner := get_viewport().gui_get_focus_owner()
            if event.pressed and owner is Button and is_ancestor_of(owner) and not owner.disabled:
                owner.pressed.emit()
            get_viewport().set_input_as_handled()
            return
        if event is InputEventJoypadMotion and event.axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]:
            if absf(event.axis_value) < .35:
                if axis_latched == event.axis + 1: axis_latched = 0
            elif not axis_latched and absf(event.axis_value) > .65:
                axis_latched = event.axis + 1
                var key := InputEventKey.new()
                key.pressed = true
                key.keycode = (KEY_LEFT if event.axis_value < 0 else KEY_RIGHT) if event.axis == JOY_AXIS_LEFT_X else (KEY_UP if event.axis_value < 0 else KEY_DOWN)
                get_viewport().push_input(key,true)
                key.pressed = false
                get_viewport().push_input(key,true)
            get_viewport().set_input_as_handled()
            return
        if event is InputEventJoypadButton and event.pressed and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
            var index := [1,3,2,0].find(mode)
            _set_mode([1,3,2,0][posmod(index + (1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1),4)])
            get_viewport().set_input_as_handled()
            return
        if escape or back:
            get_viewport().set_input_as_handled()
            go_back()
        return
    if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion): return
    get_viewport().set_input_as_handled()
    restore_focus = capture_action
    var assign_cancel := false
    if capture_pad and event is InputEventJoypadButton and event.button_index == JOY_BUTTON_B:
        if event.pressed:
            if cancel_started < 0: cancel_started = Time.get_ticks_msec()
            return
        if cancel_started < 0: return
        assign_cancel = Time.get_ticks_msec() - cancel_started >= ASSIGN_HOLD_MS
        cancel_started = -1
        if not assign_cancel:
            go_back()
            return
    elif capture_pad and cancel_started >= 0 and not escape:
        return
    if event is InputEventJoypadMotion and axis_latched == event.axis + 1:
        if absf(event.axis_value) < .35: axis_latched = 0
        return
    if escape or (back and not capture_pad):
        capture_action = ""
    elif not capture_pad and event is InputEventKey and event.pressed and not event.echo:
        var code:int = event.physical_keycode if event.physical_keycode else event.keycode
        var common := ["interact","map","radial","pause","reset"]
        if settings.bindings and capture_action in common and code in settings.bindings.keys.values():
            help.text = "Эта клавиша занята пешим действием. Сначала переназначьте его или выберите другую клавишу."
            return
        for other in bind_buttons:
            if other != capture_action and profile.keys[other] == code:
                var old:int = profile.keys[capture_action]
                if settings.bindings and other in common and old in settings.bindings.keys.values():
                    help.text = "Конфликт с пешим управлением. Сначала освободите клавишу."
                    return
                profile.keys[other] = old
        profile.set_key(capture_action,code)
    elif capture_pad and event is InputEventKey and event.pressed:
        var key:int = event.physical_keycode if event.physical_keycode else event.keycode
        help.text = "Получена клавиша %s. Назначьте её на вкладке «Клавиатура». Esc отменяет ожидание." % OS.get_keycode_string(key)
        return
    elif capture_pad and event is InputEventJoypadButton and (event.pressed or assign_cancel):
        last_device = event.device
        _family()
        if profile.bumper_pedals and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER] and capture_action not in profile.FOOT_ONLY:
            help.text = "Бамперы заняты педалями. Выберите «По назначениям» в пункте «Бамперы за рулём»."
            return
        var conflict:String = profile.pad_conflict(capture_action,event.button_index)
        if settings.lab.has_method("_profile_action") and conflict != "":
            help.text = "Кнопка занята действием «%s». Сначала снимите назначение. %s — отмена." % [conflict,_cancel_name()]
            return
        rear = _paddle(event.button_index)
        profile.set_pad_button(capture_action,event.button_index)
    elif capture_pad and event is InputEventJoypadMotion and absf(event.axis_value)>.65:
        if capture_action not in profile.PAD_AXIS_ACTIONS:
            help.text = "Для этого действия нажмите кнопку или лепесток. Esc отменяет назначение."
            return
        var direction := 1 if event.axis_value>0 else -1
        var conflict:String = profile.pad_conflict(capture_action,event.axis,direction)
        if conflict != "":
            help.text = "Это направление занято действием «%s». %s — отмена." % [conflict,_cancel_name()]
            return
        profile.set_pad_axis(capture_action,event.axis,direction)
    else:
        return
    capture_action=""
    capture_pad=false
    _refresh()

func _wire(button:Button, action:String, foot:bool) -> void:
    Print.action_style(button)
    button.custom_minimum_size = Vector2(158,46)
    var row := button.get_parent() as HBoxContainer
    row.add_theme_constant_override("separation",8)
    var caption := row.get_child(0) as Label
    caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    caption.custom_minimum_size.x = 122
    var inset := StyleBoxEmpty.new()
    inset.content_margin_left = 12
    caption.add_theme_stylebox_override("normal",inset)
    row.draw.connect(_binding_line.bind(row,action,foot))
    button.focus_entered.connect(_select.bind(action,foot))
    button.mouse_entered.connect(_hover.bind(action,foot))
    Motion.new().attach(button)

func _binding_line(row:HBoxContainer, action:String, foot:bool) -> void:
    var current := not testing and selected == action and walking == foot
    var bounds := Rect2(Vector2.ZERO,row.size)
    if current:
        row.draw_rect(bounds,Color(Print.ORANGE,.13))
        row.draw_rect(Rect2(0,0,5,row.size.y),Print.ORANGE)
    row.draw_line(Vector2(0,row.size.y),row.size,Color(Print.INK,.17),1)

func _foot_listen() -> void:
    help.text = foot_hint.text

func _hover(action:String, foot:bool) -> void:
    if mouse_active and not model_grid.visible: _select(action,foot)

func _select(action:String, foot:bool) -> void:
    if testing: return
    if model_grid.visible: _close_models(false)
    if (capture_action != "" and capture_action != action): return
    selected = action
    walking = foot
    if mode == 2:
        rear = _paddle(_code(profile.pad_binding(action)))
    _preview()

func _connection(id:int, connected:bool) -> void:
    if not visible or mode != 2: return
    if connected:
        if last_device >= 0: return
        last_device = id
    else:
        if last_device != id: return
        last_device = -1
        _stop_test()
        if capture_action != "": go_back()
    _family()
    _preview()
    if not connected: help.text = "Геймпад отключён. Назначения не изменились."

func _family() -> void:
    if mode != 2: return
    var devices := Input.get_connected_joypads()
    if not devices.has(last_device) and not devices.is_empty(): last_device = devices[0]
    var model := Input.get_joy_name(last_device).to_lower() if devices.has(last_device) else ""
    family = Models.detect(model) if profile.diagram_family == 0 else Models.MODELS[profile.diagram_family]
    var caption: String = Models.TITLES[Models.MODELS.find(family)]
    family_button.text = ("Авто · " if profile.diagram_family == 0 else "") + caption + "  ▾"
    family_button.tooltip_text = "Выбрать модель геймпада"
    if not Models.rear_count(family): rear = false
    flip.visible = Models.rear_count(family) > 0 and not model_grid.visible
    for action in bind_buttons:
        if action != capture_action: bind_buttons[action].text = _pad_name(action)

func _choose_model() -> void:
    if model_grid.visible:
        _close_models()
        return
    flip.hide()
    probe.hide()
    pad_view.hide()
    model_grid.show()
    model_grid.get_child(Models.ORDER.find(profile.diagram_family)).grab_focus()
    help.text = "Выберите схему своего устройства. Назначения сохранятся. Если драйвер скрыл модель, выберите её вручную."
    Motion.cascade(model_grid)

func _close_models(focus := true) -> void:
    model_grid.hide()
    probe.show()
    pad_view.show()
    _family()
    _preview()
    if focus: family_button.grab_focus()

func _set_model(index:int) -> void:
    profile.diagram_family = index
    profile.save_profile()
    rear = false
    _close_models()
    Motion.fade(pad_view)

func _flip() -> void:
    if not Models.rear_count(family): return
    rear = not rear
    _preview()
    Motion.fade(pad_view)

func _paddle(code:int) -> bool:
    return Models.rear_button(family,code)

func _code(binding:Dictionary) -> int:
    if binding.has("axis"): return 100 + int(binding.axis)
    var id := int(binding.get("button",-1))
    return id + 1000 if id >= 100 else id

func _pad_name(action:String) -> String:
    var code := _code(profile.pad_binding(action))
    if code in [JOY_BUTTON_A,JOY_BUTTON_B,JOY_BUTTON_X,JOY_BUTTON_Y] and family in ["PlayStation","Edge"]:
        return ["Крест","Круг","Квадрат","Треугольник"][code]
    if code >= 100 and code < 104: return profile.pad_name(action)
    if code >= JOY_BUTTON_PADDLE1 and code <= JOY_BUTTON_PADDLE4:
        var extra := Models.extra_name(family,code)
        if extra == "": return "Доп. кнопка %d" % code
        return ("Сзади · " if _paddle(code) else "") + extra
    var text := Pad.glyph(family,code)
    return text if text != "" else profile.pad_name(action)

func _add(labels:Dictionary, code:int, text:String) -> void:
    if code < 0: return
    if not labels.has(code): labels[code] = text
    elif not text in labels[code].split(" / "): labels[code] += " / " + text

func _preview() -> void:
    for row in body.get_children():
        if row is HBoxContainer: row.queue_redraw()
    if mode not in [1,2]: return
    var labels := {}
    var code := -1
    var names := {"aim":"Прицел","weapon":"Оружие","accelerate":"Газ","brake":"Тормоз","steer_left":"Руль ←","steer_right":"Руль →","interact":"Вход и выход","reset":"Возврат","radial":"Меню","view":"Вид"}
    for action in profile.ACTIONS:
        if mode == 1 and (action in profile.FOOT_PAD_ACTIONS or (action == "jump" and settings.bindings)): continue
        var id:int = profile.keys[action] if mode == 1 else _code(profile.pad_binding(action))
        _add(labels,id,names.get(action,profile.LABELS[action]))
        if not walking and action == selected: code = id
    if mode == 1:
        if settings.lab.has_method("_profile_action"):
            for action in profile.DRIVE_KEYS:
                _add(labels,profile.keys[action],profile.DRIVE_LABELS[action])
                if action == selected: code = profile.keys[action]
        if settings.bindings:
            for action in settings.bindings.keys:
                var id:int = settings.bindings.keys[action]
                _add(labels,id,settings.bindings.LABELS[action])
                if walking and action == selected: code = id
        key_view.update_view(labels,-1 if testing else code,live)
        key_view.show_inputs(pressed_codes if testing else {})
    else:
        if settings.lab.has_method("_profile_action"):
            var compact := {"shift_down":"Передача −","shift_up":"Передача +","signal_left":"Сигнал ←","signal_right":"Сигнал →","drive_mode":"Режим"}
            var manual:bool = selected in profile.SHIFT_ACTIONS or (testing and settings.lab.car.manual)
            for action in profile.DRIVE_KEYS:
                var id:int = _code(profile.pad_binding(action))
                if action == selected: code = id
                if id < 0: continue
                if not profile.pad.has(action) and profile.driving_button(id,manual) != action: continue
                _add(labels,id,compact.get(action,profile.DRIVE_LABELS[action]))
        if profile.bumper_pedals:
            _add(labels,JOY_BUTTON_LEFT_SHOULDER,"Тормоз")
            _add(labels,JOY_BUTTON_RIGHT_SHOULDER,"Газ")
        flip.text = "Вид спереди" if rear else ("Лепестки" if family == "Elite" else "Задние кнопки")
        pad_view.update_view(family,labels,-1 if testing else code,live,rear)
        pad_view.set_signals(pressed_codes,analog,triggers,testing)
    if testing: return
    if capture_action != "":
        help.text = "Нажмите клавишу. Esc отменяет назначение."
        if mode == 2:
            var prompt := "Нажмите кнопку, курок или отклоните стик." if capture_action in profile.PAD_AXIS_ACTIONS else "Нажмите кнопку или лепесток."
            help.text = "%s %s — отмена. Чтобы назначить %s, удерживайте 0,6 с и отпустите." % [prompt,_cancel_name(),_cancel_name()]
    elif selected in profile.SHIFT_ACTIONS:
        help.text = "Для переключения передач запустите двигатель и включите ручную коробку. Назначить можно и отдельный лепесток." if mode == 2 else "Запустите двигатель и включите ручную коробку. Передачи переключаются по одной."
    elif selected == "gearbox":
        help.text = "Переключает автоматическую и ручную коробку передач."
    elif rear:
        match family:
            "Elite": help.text = "Сравните профили в «Проверке ввода». Если лепесток дублирует кнопку, назначьте ему клавишу в Xbox Accessories."
            "Edge": help.text = "Задние кнопки LB и RB настраиваются в PlayStation Accessories. Проверьте, получает ли игра отдельные сигналы."
            "Switch2": help.text = "Проверьте GL и GR. Если приходит сигнал другой кнопки, игра использует её назначение."
            _: help.text = "Расположение условное. Нажмите задние кнопки в режиме проверки, чтобы узнать их коды."
    elif mode == 2:
        help.text = "Выберите действие и нажмите новую кнопку. В режиме проверки назначения не меняются."
    else:
        help.text = "Пешком занятые клавиши меняются местами. Сохраните изменения при выходе из настроек." if walking else "Нажмите новую клавишу. Занятые клавиши поменяются местами. «Снять» удаляет назначение."

func _cancel_name() -> String:
    return "Круг" if family in ["PlayStation","Edge"] else Pad.glyph(family,JOY_BUTTON_B)

func _toggle_test() -> void:
    if testing:
        _stop_test()
        return
    testing = true
    _clear_signals()
    probe_back_down = false
    probe.text = "Выход · Esc / " + _cancel_name()
    probe.grab_focus()
    help.text = "Нажмите кнопку, лепесток или клавишу. Для выхода нажмите Esc, Start или кнопку «Выход»."
    if mode == 2 and family == "Elite":
        help.text = "Нажмите лепесток, затем лицевую кнопку и сравните коды. Если сигнала нет, проверьте другой слот. Для клавиш на ПК используйте USB или Xbox Wireless Adapter."
    _preview()


func _stop_test() -> void:
    probe.text = "Проверка ввода"
    _clear_signals()
    probe_back_down = false
    axis_latched = 0
    live = -1
    if testing:
        testing = false
        if is_visible_in_tree() and probe.is_visible_in_tree(): probe.grab_focus()
        _preview()

func _clear_signals() -> void:
    pressed_codes.clear()
    live = -1
    analog = Vector4.ZERO
    triggers = Vector2.ZERO
    pad_view.set_signals(pressed_codes,analog,triggers,false)
    key_view.show_inputs({})

func _notification(what:int) -> void:
    if is_node_ready() and what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_PAUSED]:
        finger = -1
        scrolling = false
        _stop_test()
        if visible and (capture_action != "" or (settings.bindings and settings.bindings.pending != "")): go_back()

func go_back() -> void:
    if testing: _stop_test()
    elif model_grid.visible: _close_models()
    elif touch_action != "": _return_to_touch_list()
    elif settings.bindings and settings.bindings.pending != "":
        settings.bindings.pending = ""
        settings.bindings.refresh()
        _preview()
    elif capture_action != "":
        restore_focus = capture_action
        cancel_started = -1
        capture_pad = false
        capture_action = ""
        _refresh()
    else:
        hide()
        closed.emit()

func _read_pad(event:InputEvent) -> void:
    if event.device != last_device:
        if event is InputEventJoypadButton and not event.pressed: return
        if event is InputEventJoypadMotion and absf(event.axis_value) < .15: return
        _clear_signals()
        last_device = event.device
        _family()
    if event is InputEventJoypadMotion:
        var axis:int = event.axis
        if axis in [JOY_AXIS_TRIGGER_LEFT,JOY_AXIS_TRIGGER_RIGHT]:
            triggers[axis-JOY_AXIS_TRIGGER_LEFT] = clampf(event.axis_value,0,1)
        elif axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y,JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y]:
            analog[axis] = clampf(event.axis_value,-1,1)
        elif testing:
            help.text = "Ось %d   ·   %d %%" % [axis,roundi(event.axis_value*100)]
    else:
        var id:int = _code({"button":event.button_index})
        if event.pressed: pressed_codes[id] = true
        else: pressed_codes.erase(id)
        live = pressed_codes.keys().back() if not pressed_codes.is_empty() else -1
        if testing and live >= 0: rear = _paddle(live)
    pad_view.set_signals(pressed_codes,analog,triggers,testing)

func _probe_input(event:InputEvent) -> bool:
    if event is InputEventJoypadMotion: return true
    if event is InputEventJoypadButton and not event.pressed and event.button_index != JOY_BUTTON_B:
        if mode == 2:
            help.text = "Кнопки отпущены. Двигайте стики и нажимайте курки для проверки." if pressed_codes.is_empty() else "Удерживается кнопок — %d" % pressed_codes.size()
        _preview()
        return true
    if event is InputEventKey and not event.pressed:
        if mode == 1:
            pressed_codes.erase(event.physical_keycode if event.physical_keycode else event.keycode)
            live = pressed_codes.keys().back() if not pressed_codes.is_empty() else -1
            help.text = "Клавиши отпущены." if live < 0 else "Удерживается клавиш — %d" % pressed_codes.size()
            _preview()
        return true
    if event is InputEventJoypadButton:
        if event.button_index == JOY_BUTTON_START and event.pressed:
            _stop_test()
            return true
        if event.button_index == JOY_BUTTON_B:
            if event.pressed:
                probe_back_down = true
            elif probe_back_down:
                _stop_test()
                return true
    if event is InputEventMouse or event is InputEventScreenTouch:
        if event is InputEventScreenTouch or (event is InputEventMouseButton and event.pressed):
            _stop_test()
            return true
        return false
    if event is InputEventKey and event.pressed and not event.echo:
        var key:int = event.physical_keycode if event.physical_keycode else event.keycode
        if key in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER] or event.keycode == KEY_ESCAPE:
            _stop_test()
            return true
        if mode == 1:
            live = key
            pressed_codes[key] = true
        help.text = "Клавиатура  ·  " + OS.get_keycode_string(key) + "     Назначается на вкладке «Клавиатура»."
    elif event is InputEventJoypadButton and event.pressed:
        last_device = event.device
        _family()
        var id:int = event.button_index
        var label := Pad.glyph(family,_code({"button":id}))
        if label == "": label = "Доп. кнопка" if id >= JOY_BUTTON_PADDLE1 and id <= JOY_BUTTON_PADDLE4 else profile.PAD_BUTTON_NAMES.get(id,"Доп. кнопка")
        help.text = "%s  ·  Код %d    " % [label,id]
        if rear: help.text += "Отдельная задняя кнопка. Можно назначить своё действие."
        elif family == "Edge" and id in [JOY_BUTTON_PADDLE3,JOY_BUTTON_PADDLE4]:
            help.text += "Отдельный сигнал Fn на лицевой стороне."
        elif id >= JOY_BUTTON_PADDLE1 and id <= JOY_BUTTON_PADDLE4:
            help.text += "Получен дополнительный сигнал. Проверьте выбранную модель геймпада."
        elif id in [JOY_BUTTON_A,JOY_BUTTON_B,JOY_BUTTON_X,JOY_BUTTON_Y]:
            help.text += "Если это лепесток, проверьте лицевую кнопку. Совпадение кодов означает дубль."
    else:
        return true
    _preview()

    return true
