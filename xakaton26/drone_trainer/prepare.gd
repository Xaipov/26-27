extends Control
## Модуль «Подготовка к полёту»: пошаговый чек-лист с симуляцией действий.
## Шаги: осмотр, аккумулятор, компас, GPS, настройки DJI Fly, карта и домашняя точка.
## Очки: 100 минус 5 за каждую ошибку.

const MISTAKE_PENALTY := 5

const STEPS := [
	{"title": "Осмотр корпуса и пропеллеров",
		"why": "Осмотр до включения — самый дешёвый способ найти дефект. Скол на винте или закрытые датчики в воздухе превращаются в аварию."},
	{"title": "Зарядка и установка аккумулятора",
		"why": "Неполный заряд сокращает полёт и запас на возврат домой. Аккумулятор должен сесть до щелчка."},
	{"title": "Калибровка компаса",
		"why": "Компас задаёт курс. Калибровать нужно вдали от металла и железобетона, иначе ошибка останется."},
	{"title": "Проверка GPS (не менее 8 спутников)",
		"why": "Спутники нужны для зависания на месте, записи точки дома и возврата домой."},
	{"title": "Настройка параметров в DJI Fly",
		"why": "RTH-высота, ограничения высоты и дистанции и режим полёта задают безопасное поведение дрона в нештатной ситуации."},
	{"title": "Проверка карты и домашней точки",
		"why": "При возврате домой дрон летит к записанной точке, поэтому она должна быть актуальной, а зона полёта свободной от ограничений."},
]

const INSPECT := [
	{"name": "Корпус и лучи", "ok": "Корпус цел, лучи разложены и зафиксированы.",
		"bad": "Один луч не доведён до фиксации.", "fix": "Разложить луч до щелчка"},
	{"name": "Пропеллер 1 (передний левый)", "ok": "Винт целый, сидит плотно, метка вращения совпадает.",
		"bad": "На кромке винта скол.", "fix": "Заменить винт"},
	{"name": "Пропеллер 2 (передний правый)", "ok": "Винт целый, сидит плотно, метка вращения совпадает.",
		"bad": "На кромке винта скол.", "fix": "Заменить винт"},
	{"name": "Пропеллер 3 (задний левый)", "ok": "Винт целый, сидит плотно, метка вращения совпадает.",
		"bad": "На кромке винта скол.", "fix": "Заменить винт"},
	{"name": "Пропеллер 4 (задний правый)", "ok": "Винт целый, сидит плотно, метка вращения совпадает.",
		"bad": "На кромке винта скол.", "fix": "Заменить винт"},
	{"name": "Окна датчиков препятствий", "ok": "Окна чистые.",
		"bad": "Окна загрязнены.", "fix": "Протереть мягкой салфеткой"},
	{"name": "Подвес и объектив", "ok": "Подвес свободен, объектив чистый.",
		"bad": "На подвесе остался защитный фиксатор.", "fix": "Снять фиксатор подвеса"},
	{"name": "Слот microSD", "ok": "Карта установлена, место на ней есть.",
		"bad": "Карта не установлена.", "fix": "Установить карту microSD"},
]

const RTH_MIN := 70       # здания до 60 м плюс запас
const ALT_LIMIT := 120    # типичное ограничение высоты
const DIST_LIMIT := 500   # полёт в пределах прямой видимости


# ---------------------------------------------------------------- виды

class CompassView extends Control:
	var angle := 0.0
	var squash := 1.0
	var label := ""

	func _draw() -> void:
		var c := size / 2.0
		var t := Transform2D().translated(c) * Transform2D().scaled(Vector2(1.0, squash)) * Transform2D(angle, Vector2.ZERO)
		draw_set_transform_matrix(t)
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				draw_line(Vector2(sx * 20, sy * 28), Vector2(sx * 65, sy * 50), Color(0.55, 0.58, 0.64), 8.0)
				draw_circle(Vector2(sx * 65, sy * 50), 14, Color(0.25, 0.27, 0.32))
		draw_rect(Rect2(-24, -45, 48, 90), Color(0.62, 0.65, 0.7), true)
		draw_circle(Vector2(0, -50), 8, Color(0.9, 0.3, 0.25))   # нос
		draw_set_transform_matrix(Transform2D.IDENTITY)
		draw_string(ThemeDB.fallback_font, Vector2(0, size.y - 6), label, HORIZONTAL_ALIGNMENT_CENTER, size.x, 16, Color(0.8, 0.85, 0.95))


class MapView extends Control:
	var home := Vector2(70, 250)      # устаревшая точка от прошлого вылета
	var pilot := Vector2(300, 120)
	var nfz_center := Vector2(520, 60)
	var nfz_radius := 90.0

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.16, 0.22, 0.17), true)
		for x in range(0, int(size.x), 40):
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(1, 1, 1, 0.05))
		for y in range(0, int(size.y), 40):
			draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.05))
		var font := ThemeDB.fallback_font
		# зона ограничения
		draw_circle(nfz_center, nfz_radius, Color(0.9, 0.2, 0.2, 0.28))
		draw_arc(nfz_center, nfz_radius, 0, TAU, 48, Color(0.95, 0.3, 0.3), 2.0)
		draw_string(font, nfz_center + Vector2(-60, 4), "Запретная зона", HORIZONTAL_ALIGNMENT_CENTER, 120, 14, Color(1, 0.8, 0.8))
		# планируемая зона полёта
		draw_arc(pilot, 70, 0, TAU, 32, Color(0.5, 0.9, 0.5), 2.0)
		draw_string(font, pilot + Vector2(-60, 92), "Зона полёта", HORIZONTAL_ALIGNMENT_CENTER, 120, 14, Color(0.7, 1, 0.7))
		# пилот
		draw_circle(pilot, 7, Color(0.35, 0.65, 1.0))
		draw_string(font, pilot + Vector2(10, -8), "Вы", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.7, 0.85, 1))
		# точка дома
		draw_circle(home, 12, Color(1.0, 0.65, 0.15))
		draw_string(font, home + Vector2(-5, 6), "H", HORIZONTAL_ALIGNMENT_CENTER, 10, 16, Color.BLACK)


# ---------------------------------------------------------------- состояние

var _step := 0
var _mistakes := 0
var _time := 0.0
var _done_step := false
var _finished := false
var _tick := Callable()

var _content: VBoxContainer
var _title: Label
var _progress: Label
var _bar: ProgressBar
var _status: RichTextLabel
var _next_btn: Button

# осмотр
var _ins_defects: Array = []
var _ins_seen := {}
var _ins_fixed := {}
var _ins_labels: Array = []
var _ins_inspect_btns: Array = []
var _ins_fix_btns: Array = []

# аккумулятор
var _charge := 30.0
var _charging := false
var _charge_bar: ProgressBar
var _charge_btn: Button

# компас
var _comp_view: CompassView
var _comp_prompt: Label
var _comp_bar: ProgressBar
var _comp_btn: Button
var _comp_running := false
var _comp_phase := 0
var _comp_t := 0.0

# GPS
var _sats := 0.0
var _sats_target := 14
var _sats_lbl: Label
var _sats_bar: ProgressBar

# настройки
var _rth: HSlider
var _alt: HSlider
var _dist: HSlider
var _mode: OptionButton
var _rth_lbl: Label
var _alt_lbl: Label
var _dist_lbl: Label

# карта
var _map: MapView
var _home_updated := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.11, 0.15)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	_title = Label.new()
	_title.position = Vector2(40, 14)
	_title.add_theme_font_size_override("font_size", 28)
	add_child(_title)

	_progress = Label.new()
	_progress.position = Vector2(40, 58)
	_progress.add_theme_font_size_override("font_size", 16)
	add_child(_progress)

	_bar = ProgressBar.new()
	_bar.position = Vector2(180, 62)
	_bar.size = Vector2(1060, 14)
	_bar.max_value = STEPS.size()
	_bar.show_percentage = false
	add_child(_bar)

	_content = VBoxContainer.new()
	_content.position = Vector2(40, 100)
	_content.size = Vector2(1200, 480)
	_content.add_theme_constant_override("separation", 10)
	add_child(_content)

	_status = RichTextLabel.new()
	_status.bbcode_enabled = true
	_status.position = Vector2(40, 590)
	_status.size = Vector2(1200, 70)
	_status.add_theme_font_size_override("normal_font_size", 17)
	add_child(_status)

	_next_btn = Button.new()
	_next_btn.position = Vector2(930, 668)
	_next_btn.size = Vector2(310, 44)
	_next_btn.pressed.connect(_next)
	add_child(_next_btn)

	var back := Button.new()
	back.text = "← В меню"
	back.position = Vector2(40, 668)
	back.size = Vector2(150, 44)
	back.pressed.connect(_to_menu)
	add_child(back)

	_begin_step(0)


func _process(delta: float) -> void:
	if not _finished:
		_time += delta
	if _tick.is_valid():
		_tick.call(delta)


# ---------------------------------------------------------------- общее

func _clear() -> void:
	_tick = Callable()
	for c in _content.get_children():
		c.queue_free()


func _label(text: String, size := 18, parent: Control = null) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	(parent if parent != null else _content).add_child(l)
	return l


func _button(text: String, cb: Callable, parent: Control = null, width := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 46)
	b.add_theme_font_size_override("font_size", 17)
	b.pressed.connect(cb)
	(parent if parent != null else _content).add_child(b)
	return b


func _bar_new(parent: Control = null) -> ProgressBar:
	var p := ProgressBar.new()
	p.custom_minimum_size = Vector2(640, 28)
	p.max_value = 100
	(parent if parent != null else _content).add_child(p)
	return p


func _say(text: String, color := "d8dde6") -> void:
	_status.text = "[color=#%s]%s[/color]" % [color, text]


func _mistake(text: String) -> void:
	_mistakes += 1
	_say("%s  (−%d очков)" % [text, MISTAKE_PENALTY], "ff8a80")


func _complete_step() -> void:
	_done_step = true
	_say("✓ Шаг выполнен. Зачем это нужно: %s" % STEPS[_step]["why"], "8cff99")
	_next_btn.visible = true
	_next_btn.text = "Далее →" if _step + 1 < STEPS.size() else "Завершить подготовку"
	_next_btn.grab_focus()


func _next() -> void:
	if not _done_step:
		return
	_step += 1
	if _step >= STEPS.size():
		_summary()
	else:
		_begin_step(_step)


func _begin_step(i: int) -> void:
	_step = i
	_done_step = false
	_clear()
	_next_btn.visible = false
	_status.text = ""
	_title.text = "%d. %s" % [i + 1, STEPS[i]["title"]]
	_progress.text = "Шаг %d из %d" % [i + 1, STEPS.size()]
	_bar.value = i
	match i:
		0: _build_inspect()
		1: _build_battery()
		2: _build_compass()
		3: _build_gps()
		4: _build_settings()
		5: _build_map()


# ---------------------------------------------------------------- 1. осмотр

func _build_inspect() -> void:
	_ins_seen.clear()
	_ins_fixed.clear()
	_ins_labels.clear()
	_ins_inspect_btns.clear()
	_ins_fix_btns.clear()
	var idx: Array = range(INSPECT.size())
	idx.shuffle()
	_ins_defects = idx.slice(0, 3)

	_label("Осмотрите каждый узел. Найденные дефекты нужно устранить до следующего шага.")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 8)
	_content.add_child(grid)
	for i in INSPECT.size():
		var b := _button("Осмотреть: " + INSPECT[i]["name"], _inspect_item.bind(i), grid, 360)
		var l := Label.new()
		l.custom_minimum_size = Vector2(500, 0)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", 16)
		grid.add_child(l)
		var f := _button(INSPECT[i]["fix"], _fix_item.bind(i), grid, 260)
		f.modulate = Color(1.0, 0.9, 0.4)
		f.visible = false
		_ins_inspect_btns.append(b)
		_ins_labels.append(l)
		_ins_fix_btns.append(f)
	(_ins_inspect_btns[0] as Button).grab_focus()


func _inspect_item(i: int) -> void:
	_ins_seen[i] = true
	(_ins_inspect_btns[i] as Button).disabled = true
	var l: Label = _ins_labels[i]
	if i in _ins_defects and not _ins_fixed.has(i):
		l.text = "⚠ " + INSPECT[i]["bad"]
		l.add_theme_color_override("font_color", Color(1.0, 0.5, 0.45))
		(_ins_fix_btns[i] as Button).visible = true
	else:
		l.text = "✓ " + INSPECT[i]["ok"]
		l.add_theme_color_override("font_color", Color(0.55, 1.0, 0.6))
	_check_inspect()


func _fix_item(i: int) -> void:
	_ins_fixed[i] = true
	(_ins_fix_btns[i] as Button).visible = false
	var l: Label = _ins_labels[i]
	l.text = "✓ Исправлено: " + INSPECT[i]["fix"]
	l.add_theme_color_override("font_color", Color(0.55, 1.0, 0.6))
	_check_inspect()


func _check_inspect() -> void:
	if _done_step:
		return
	if _ins_seen.size() < INSPECT.size():
		_say("Осмотрено: %d из %d" % [_ins_seen.size(), INSPECT.size()])
		return
	for d in _ins_defects:
		if not _ins_fixed.has(d):
			_say("Остались неустранённые дефекты.", "ffe066")
			return
	_complete_step()


# ---------------------------------------------------------------- 2. аккумулятор

func _build_battery() -> void:
	_charge = randf_range(20.0, 45.0)
	_charging = false
	_label("Аккумулятор разряжен. Зарядите его (время в симуляции ускорено) и установите в дрон.")
	_label("Хранить и заряжать при комнатной температуре, не заряжать горячим или замёрзшим.", 16)
	_charge_bar = _bar_new()
	_charge_bar.value = _charge
	_charge_btn = _button("Подключить зарядное устройство", _start_charge, null, 340)
	_button("Установить аккумулятор в дрон", _install_battery, null, 340)
	_charge_btn.grab_focus()
	_tick = _tick_battery


func _start_charge() -> void:
	_charging = true
	_charge_btn.disabled = true
	_say("Идёт зарядка…")


func _tick_battery(delta: float) -> void:
	if _charging and _charge < 100.0:
		_charge = minf(100.0, _charge + 22.0 * delta)
		_charge_bar.value = _charge
		if _charge >= 100.0:
			_charging = false
			_say("Аккумулятор заряжен: 100%.", "8cff99")


func _install_battery() -> void:
	if _done_step:
		return
	if _charge < 99.0:
		_mistake("Аккумулятор заряжен лишь на %d%%: вам не хватит энергии на полёт и возврат домой." % int(_charge))
		return
	_complete_step()


# ---------------------------------------------------------------- 3. компас

func _build_compass() -> void:
	_comp_running = false
	_comp_phase = 0
	_label("Выберите место для калибровки компаса.")
	var places := [
		["Открытая площадка вдали от металла и железобетона", true],
		["Парковка рядом с автомобилем", false],
		["Железобетонная крыша возле арматуры", false],
		["Под линией электропередач", false],
	]
	var box := VBoxContainer.new()
	box.name = "Places"
	box.add_theme_constant_override("separation", 8)
	_content.add_child(box)
	for p in places:
		_button(p[0], _pick_place.bind(p[1]), box, 520)
	(box.get_child(0) as Button).grab_focus()


func _pick_place(correct: bool) -> void:
	if not correct:
		_mistake("Здесь компас получит искажённые данные: рядом металл, арматура или токи.")
		return
	_say("Хорошее место. Начинайте калибровку.", "8cff99")
	var box := _content.get_node("Places")
	box.queue_free()
	_comp_view = CompassView.new()
	_comp_view.custom_minimum_size = Vector2(500, 300)
	_content.add_child(_comp_view)
	_comp_prompt = _label("Нажмите «Начать калибровку».")
	_comp_bar = _bar_new()
	_comp_btn = _button("Начать калибровку", _start_compass, null, 300)
	_comp_btn.grab_focus()
	_tick = _tick_compass


func _start_compass() -> void:
	_comp_running = true
	_comp_phase = 0
	_comp_t = 0.0
	_comp_view.squash = 1.0
	_comp_btn.disabled = true


func _tick_compass(delta: float) -> void:
	if not _comp_running:
		return
	_comp_t += delta
	_comp_view.angle += delta * 2.4
	var phase_len := 3.2
	if _comp_phase == 0:
		_comp_prompt.text = "Фаза 1 из 2: держите дрон горизонтально и вращайте по часовой стрелке"
		_comp_view.label = "Горизонтально"
		_comp_bar.value = _comp_t / phase_len * 50.0
		if _comp_t >= phase_len:
			_comp_phase = 1
			_comp_t = 0.0
			_comp_view.squash = 0.4
	else:
		_comp_prompt.text = "Фаза 2 из 2: поставьте дрон носом вниз и снова вращайте"
		_comp_view.label = "Носом вниз"
		_comp_bar.value = 50.0 + _comp_t / phase_len * 50.0
		if _comp_t >= phase_len:
			_comp_running = false
			_comp_bar.value = 100.0
			_comp_view.squash = 1.0
			_comp_view.label = "Готово"
			_comp_prompt.text = "Калибровка компаса выполнена успешно."
			_complete_step()
	_comp_view.queue_redraw()


# ---------------------------------------------------------------- 4. GPS

func _build_gps() -> void:
	_sats = 0.0
	_sats_target = randi_range(12, 17)
	_label("Дрон ищет спутники. Для взлёта нужно не менее 8. Дождитесь и подтвердите готовность.")
	_sats_lbl = _label("Спутники: 0", 28)
	_sats_bar = _bar_new()
	_sats_bar.max_value = 16
	var b := _button("Подтвердить готовность к взлёту", _confirm_gps, null, 380)
	b.grab_focus()
	_tick = _tick_gps


func _tick_gps(delta: float) -> void:
	_sats = minf(float(_sats_target), _sats + delta * 1.1)
	var n := int(_sats)
	_sats_bar.value = n
	var ok := n >= 8
	_sats_lbl.text = "Спутники: %d  %s" % [n, "✓ достаточно" if ok else "(мало, ждём)"]
	_sats_lbl.add_theme_color_override("font_color", Color(0.55, 1.0, 0.6) if ok else Color(1.0, 0.6, 0.4))


func _confirm_gps() -> void:
	if _done_step:
		return
	if int(_sats) < 8:
		_mistake("Спутников пока %d: с таким приёмом точка дома запишется неточно. Нужно не менее 8." % int(_sats))
		return
	_complete_step()


# ---------------------------------------------------------------- 5. настройки

func _slider_row(caption: String, min_v: float, max_v: float, step: float, value: float, unit: String) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_content.add_child(row)
	var cap := Label.new()
	cap.text = caption
	cap.custom_minimum_size = Vector2(300, 0)
	cap.add_theme_font_size_override("font_size", 18)
	row.add_child(cap)
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(520, 30)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var v := Label.new()
	v.custom_minimum_size = Vector2(120, 0)
	v.add_theme_font_size_override("font_size", 18)
	v.text = "%d %s" % [int(value), unit]
	row.add_child(v)
	s.value_changed.connect(func(x: float): v.text = "%d %s" % [int(x), unit])
	return [s, v]


func _build_settings() -> void:
	_label("Условия: учебный полёт в городской застройке, самое высокое здание — 60 м, пилот начинающий, полёт в пределах прямой видимости.")
	var r := _slider_row("RTH-высота", 20, 300, 5, 30, "м")
	_rth = r[0]
	r = _slider_row("Ограничение высоты", 30, 500, 5, 500, "м")
	_alt = r[0]
	r = _slider_row("Ограничение дистанции", 100, 8000, 50, 8000, "м")
	_dist = r[0]

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_content.add_child(row)
	var cap := Label.new()
	cap.text = "Режим полёта"
	cap.custom_minimum_size = Vector2(300, 0)
	cap.add_theme_font_size_override("font_size", 18)
	row.add_child(cap)
	_mode = OptionButton.new()
	_mode.add_item("Sport")
	_mode.add_item("Cine")
	_mode.add_item("Normal")
	_mode.custom_minimum_size = Vector2(240, 40)
	row.add_child(_mode)

	var b := _button("Применить настройки", _apply_settings, null, 300)
	b.grab_focus()


func _apply_settings() -> void:
	if _done_step:
		return
	var errs: Array = []
	if _rth.value < RTH_MIN:
		errs.append("RTH-высота ниже зданий с запасом: при возврате дрон может врезаться (нужно не менее %d м)." % RTH_MIN)
	if _alt.value > ALT_LIMIT:
		errs.append("Ограничение высоты больше %d м: превышает типичный предел (проверьте местные правила)." % ALT_LIMIT)
	if _rth.value > _alt.value:
		errs.append("RTH-высота выше ограничения высоты.")
	if _dist.value > DIST_LIMIT:
		errs.append("Для полёта в пределах прямой видимости ограничьте дистанцию до %d м." % DIST_LIMIT)
	match _mode.get_item_text(_mode.selected):
		"Sport":
			errs.append("Sport — максимальная скорость, для новичка в застройке неподходящий режим. Выберите Normal.")
		"Cine":
			errs.append("Cine — медленный режим для плавной съёмки. Для учебного полёта выберите Normal.")
	if errs.is_empty():
		_complete_step()
	else:
		_mistake(" ".join(PackedStringArray(errs)))


# ---------------------------------------------------------------- 6. карта

func _build_map() -> void:
	_home_updated = false
	_label("Точка дома сохранена с прошлого вылета. Проверьте карту: обновите точку и подтвердите зону полёта.")
	_map = MapView.new()
	_map.custom_minimum_size = Vector2(640, 300)
	_content.add_child(_map)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_content.add_child(row)
	var b := _button("Обновить домашнюю точку здесь", _update_home, row, 330)
	_button("Зона полёта свободна: подтвердить", _confirm_zone.bind(true), row, 330)
	_button("Зона ограничена: сменить место", _confirm_zone.bind(false), row, 330)
	b.grab_focus()


func _update_home() -> void:
	_home_updated = true
	_map.home = _map.pilot
	_map.queue_redraw()
	_say("Домашняя точка обновлена: дрон вернётся сюда.", "8cff99")


func _confirm_zone(free: bool) -> void:
	if _done_step:
		return
	if not _home_updated:
		_mistake("Сначала обновите домашнюю точку: сейчас RTH вернул бы дрон на место прошлого вылета.")
		return
	if not free:
		_mistake("Запретная зона находится далеко от вашей зоны полёта, ограничений здесь нет.")
		return
	_complete_step()


# ---------------------------------------------------------------- итог

func _summary() -> void:
	_finished = true
	_clear()
	_bar.value = STEPS.size()
	_next_btn.visible = false
	_status.text = ""
	_title.text = "Подготовка завершена"
	_progress.text = "Все шаги выполнены"

	var score := maxi(0, 100 - _mistakes * MISTAKE_PENALTY)
	SaveData.set_value("prepare", "completed", true)

	var stars := "★★★" if score >= 90 else ("★★☆" if score >= 70 else "★☆☆")
	var l := _label("%s\nОчки: %d / 100\nОшибки: %d\nВремя: %02d:%02d" % [
		stars, score, _mistakes, int(_time) / 60, int(_time) % 60], 26)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var again := _button("Пройти заново", func(): get_tree().reload_current_scene(), null, 300)
	_button("В меню", _to_menu, null, 300)
	again.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		_to_menu()
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B:
		_to_menu()


func _to_menu() -> void:
	get_tree().change_scene_to_file("res://menu.tscn")
