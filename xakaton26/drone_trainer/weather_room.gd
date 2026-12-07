extends FlightScene
## «Комната погоды»: отдельная песочница, где погода задаётся вручную.
## Обычный эмулятор (flight.tscn) с ней не связан: там погода случайная при каждом запуске.
## F1 / Select — показать или скрыть панель. Пока панель открыта, управление дроном отключено.

# подпись, поле Weather, мин, макс, шаг, множитель (значение слайдера -> поле), единица
const ROWS := [
	["Скорость ветра", "wind_speed", 0.0, 15.0, 0.5, 1.0, "м/с"],
	["Порывы (+)", "gust", 0.0, 10.0, 0.5, 1.0, "м/с"],
	["Ветер дует с", "wind_dir", 0.0, 355.0, 5.0, 1.0, "°"],
	["Температура", "temperature", -20.0, 40.0, 1.0, 1.0, "°C"],
	["Туман", "fog", 0.0, 100.0, 5.0, 0.01, "%"],
	["Осадки", "rain", 0.0, 100.0, 5.0, 0.01, "%"],
	["Облачность", "clouds", 0.0, 100.0, 5.0, 0.01, "%"],
	["Время суток", "hour", 5.0, 19.0, 0.5, 1.0, "ч"],
]

var panel: PanelContainer
var _sliders: Array = []   # [HSlider, поле, множитель, Label значения, единица]


func _init() -> void:
	missions_enabled = false   # песочница без заданий


func _setup_weather() -> void:
	weather = Weather.new()   # стартовые значения: лёгкий ветер, ясно, день


func _ready() -> void:
	super()
	_build_panel()
	_set_panel(true)


func _build_panel() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	panel = PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -440
	panel.offset_right = -12
	panel.offset_top = 12
	layer.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	var title := Label.new()
	title.text = "Комната погоды (песочница)"
	title.add_theme_font_size_override("font_size", 22)
	v.add_child(title)

	for r in ROWS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		v.add_child(row)
		var cap := Label.new()
		cap.text = r[0]
		cap.custom_minimum_size = Vector2(140, 0)
		row.add_child(cap)
		var s := HSlider.new()
		s.min_value = r[2]
		s.max_value = r[3]
		s.step = r[4]
		s.custom_minimum_size = Vector2(170, 28)
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		s.focus_mode = Control.FOCUS_ALL
		row.add_child(s)
		var val := Label.new()
		val.custom_minimum_size = Vector2(80, 0)
		row.add_child(val)
		var prop: String = r[1]
		var scale: float = r[5]
		var unit: String = r[6]
		s.value_changed.connect(func(x: float):
			weather.set(prop, x * scale)
			val.text = _fmt(prop, x, unit)
			_apply_weather())
		_sliders.append([s, prop, scale, val, unit])
	_sync_sliders()

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	v.add_child(row1)
	_button(row1, "Случайная", func():
		weather = Weather.random()
		_sync_sliders()
		_apply_weather())
	_button(row1, "Штиль, ясно", func():
		weather = Weather.new()
		weather.wind_speed = 0.0
		weather.gust = 0.0
		weather.clouds = 0.0
		_sync_sliders()
		_apply_weather())

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	v.add_child(row2)
	_button(row2, "Лететь (F1)", func(): _set_panel(false))
	_button(row2, "← В меню", _to_menu)

	var hint := Label.new()
	hint.text = "F1 / Select — показать или скрыть панель.\nПока панель открыта, дрон не слушается."
	hint.add_theme_font_size_override("font_size", 14)
	v.add_child(hint)


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 42)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _fmt(prop: String, x: float, unit: String) -> String:
	if prop == "hour":
		return "%d:%02d" % [int(x), int((x - int(x)) * 60.0)]
	return "%d %s" % [int(x), unit]


func _sync_sliders() -> void:
	for e in _sliders:
		var s: HSlider = e[0]
		var raw := float(weather.get(e[1])) / float(e[2])
		s.set_value_no_signal(raw)
		(e[3] as Label).text = _fmt(e[1], raw, e[4])


func _set_panel(show_it: bool) -> void:
	panel.visible = show_it
	wx_box.visible = not show_it
	drone.input_enabled = not show_it
	if show_it:
		(_sliders[0][0] as HSlider).grab_focus()
	else:
		get_viewport().gui_release_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F1:
		_set_panel(not panel.visible)
		return
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK:
		_set_panel(not panel.visible)
		return
	if panel.visible:
		# Пока открыта панель, на дрон ничего не действует; назад в меню можно
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			_to_menu()
		elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B:
			_to_menu()
		return
	super(event)
