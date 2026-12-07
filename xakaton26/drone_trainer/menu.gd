extends Control
## Главное меню. Модули 2–3 пока заглушки.

var _buttons: Array[Button] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.11, 0.15)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 12)
	add_child(box)

	var title := Label.new()
	title.text = "Тренажёр БПЛА\nDJI Mavic 4 Pro"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	box.add_child(title)

	_add_button(box, "Основные узлы БПЛА", func(): get_tree().change_scene_to_file("res://inspect.tscn"))
	_add_button(box, "Основные неисправности", func(): get_tree().change_scene_to_file("res://faults.tscn"))
	_add_button(box, "Подготовка к полёту", func(): get_tree().change_scene_to_file("res://prepare.tscn"))
	_add_button(box, "Эмулятор полёта", func(): get_tree().change_scene_to_file("res://flight.tscn"))
	_add_button(box, "Комната погоды (песочница)", func(): get_tree().change_scene_to_file("res://weather_room.tscn"))
	_add_button(box, "Выход", func(): get_tree().quit())

	_buttons[0].grab_focus()  # навигация геймпадом по меню


func _add_button(parent: Control, text: String, cb: Callable, disabled := false) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 52)
	b.add_theme_font_size_override("font_size", 20)
	b.disabled = disabled
	if not disabled:
		b.pressed.connect(cb)
	parent.add_child(b)
	_buttons.append(b)
