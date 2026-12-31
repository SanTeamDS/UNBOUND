extends RefCounted

const DEFAULTS := {
	"forward":KEY_W, "back":KEY_S, "left":KEY_A, "right":KEY_D,
	"sprint":KEY_SHIFT, "jump":KEY_SPACE, "attack":KEY_F, "weapon":KEY_Q, "aim":KEY_R,
}
const LABELS := {
	"forward":"Вперёд", "back":"Назад", "left":"Влево", "right":"Вправо",
	"sprint":"Бег", "jump":"Прыжок", "attack":"Удар", "weapon":"Смена оружия", "aim":"Прицеливание",
}
var keys := DEFAULTS.duplicate()
var saved := DEFAULTS.duplicate()
var buttons := {}
var pending := ""

func allowed(code: int) -> bool:
	# C, T, E, arrows and system shortcuts belong to the shared input layer.
	return (code>=KEY_A and code<=KEY_Z and code not in [KEY_C,KEY_T,KEY_E]) or (code>=KEY_0 and code<=KEY_9) or code in [KEY_SPACE,KEY_SHIFT,KEY_CTRL]

func assign(action: String, code: int) -> void:
	var other = keys.find_key(code)
	if other!=null: keys[other] = keys[action]
	keys[action] = code
	refresh()

func restore(cfg: ConfigFile) -> void:
	for action in DEFAULTS:
		var value = cfg.get_value("foot",action,DEFAULTS[action])
		if value is int and (allowed(value) or (action=="jump" and value >= -1 and value <= KEY_CODE_MASK)): assign(action,value)

func refresh() -> void:
	for action in buttons:
		var name := "Не назначено" if keys[action]<0 else OS.get_keycode_string(keys[action])
		buttons[action].text = "Нажмите клавишу…" if pending==action else name

func build(list: VBoxContainer, info: Label) -> void:
	for action in DEFAULTS:
		var row := HBoxContainer.new()
		list.add_child(row)
		var label := Label.new()
		label.text = LABELS[action]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var button := Button.new()
		button.custom_minimum_size = Vector2(200,46)
		buttons[action] = button
		row.add_child(button)
		var reset := Button.new()
		reset.text = "По умолчанию"
		reset.pressed.connect(assign.bind(action,DEFAULTS[action]))
		row.add_child(reset)
		button.focus_entered.connect(_hint.bind(info))
		button.pressed.connect(_listen.bind(action,info))
	refresh()

func _hint(info: Label) -> void:
	info.text = "Выберите действие и нажмите новую клавишу. Занятые клавиши поменяются местами."

func _listen(action: String, info: Label) -> void:
	pending = action
	info.text = "Нажмите букву, цифру, Shift, Ctrl или пробел. Esc отменяет назначение."
	refresh()

func capture(event: InputEvent, info: Label) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if allowed(code): assign(pending,code)
		elif code!=KEY_ESCAPE:
			info.text = "Эта клавиша зарезервирована. Выберите другую или нажмите Esc."
			return
	elif not ((event is InputEventJoypadButton or event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed):
		return
	pending = ""
	refresh()
	_hint(info)
