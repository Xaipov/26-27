extends Control
## Модуль «Основные неисправности»: симптомы -> диагностика -> действие.
## Очки: 100 за сценарий, −15 за неверный ответ, −10 за подсказку.

const PENALTY_WRONG := 15
const PENALTY_HINT := 10

var _list_screen: Control
var _list_box: VBoxContainer
var _play_screen: Control

# элементы экрана сценария
var _title: Label
var _banner: Label
var _symptoms: RichTextLabel
var _telemetry: RichTextLabel
var _stage_lbl: Label
var _question: Label
var _options_box: VBoxContainer
var _feedback: RichTextLabel
var _hint_btn: Button
var _next_btn: Button
var _score_lbl: Label

var _idx := 0
var _stage := 0      # 0 — диагностика, 1 — действие
var _score := 100
var _hint_used := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.11, 0.15)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_build_list()
	_build_play()
	_show_list()


# ------------------------------------------------------------ список

func _build_list() -> void:
	_list_screen = Control.new()
	_list_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_list_screen)

	_list_box = VBoxContainer.new()
	_list_box.position = Vector2(390, 70)
	_list_box.custom_minimum_size = Vector2(500, 0)
	_list_box.add_theme_constant_override("separation", 10)
	_list_screen.add_child(_list_box)


func _show_list() -> void:
	_play_screen.visible = false
	_list_screen.visible = true
	for c in _list_box.get_children():
		c.queue_free()

	var t := Label.new()
	t.text = "Основные неисправности"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 30)
	_list_box.add_child(t)

	var first: Button = null
	for i in FaultsData.SCENARIOS.size():
		var sc: Dictionary = FaultsData.SCENARIOS[i]
		var done := bool(SaveData.get_value("faults", "done_" + String(sc["id"]), false))
		var b := Button.new()
		b.text = "%d. %s%s" % [i + 1, sc["title"], "    ✓ пройден" if done else ""]
		b.custom_minimum_size = Vector2(0, 52)
		b.add_theme_font_size_override("font_size", 18)
		b.pressed.connect(_start_scenario.bind(i))
		_list_box.add_child(b)
		if first == null:
			first = b

	var back := Button.new()
	back.text = "← В меню"
	back.custom_minimum_size = Vector2(0, 48)
	back.pressed.connect(_to_menu)
	_list_box.add_child(back)
	first.grab_focus()


# ------------------------------------------------------------ экран сценария

func _build_play() -> void:
	_play_screen = Control.new()
	_play_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_play_screen)

	_title = Label.new()
	_title.position = Vector2(24, 14)
	_title.add_theme_font_size_override("font_size", 28)
	_play_screen.add_child(_title)

	_score_lbl = Label.new()
	_score_lbl.position = Vector2(900, 20)
	_score_lbl.size = Vector2(356, 30)
	_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_lbl.add_theme_font_size_override("font_size", 20)
	_play_screen.add_child(_score_lbl)

	# Левая панель: «экран DJI Fly»
	var left := PanelContainer.new()
	left.position = Vector2(24, 70)
	left.size = Vector2(560, 560)
	_play_screen.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	left.add_child(lv)

	_banner = Label.new()
	_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner.custom_minimum_size = Vector2(530, 0)
	_banner.add_theme_font_size_override("font_size", 20)
	_banner.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	lv.add_child(_banner)

	var sh := Label.new()
	sh.text = "Симптомы"
	sh.add_theme_font_size_override("font_size", 18)
	lv.add_child(sh)
	_symptoms = _rich(lv, 17)

	var th := Label.new()
	th.text = "Экран DJI Fly (телеметрия)"
	th.add_theme_font_size_override("font_size", 18)
	lv.add_child(th)
	_telemetry = _rich(lv, 17)

	# Правая панель: вопрос и варианты
	var right := PanelContainer.new()
	right.position = Vector2(604, 70)
	right.size = Vector2(652, 560)
	_play_screen.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	right.add_child(rv)

	_stage_lbl = Label.new()
	_stage_lbl.add_theme_font_size_override("font_size", 16)
	_stage_lbl.add_theme_color_override("font_color", Color(0.6, 0.75, 1.0))
	rv.add_child(_stage_lbl)

	_question = Label.new()
	_question.add_theme_font_size_override("font_size", 24)
	rv.add_child(_question)

	_options_box = VBoxContainer.new()
	_options_box.add_theme_constant_override("separation", 8)
	rv.add_child(_options_box)

	_feedback = _rich(rv, 17)

	# Нижняя панель
	_hint_btn = Button.new()
	_hint_btn.position = Vector2(24, 650)
	_hint_btn.size = Vector2(240, 48)
	_hint_btn.pressed.connect(_use_hint)
	_play_screen.add_child(_hint_btn)

	_next_btn = Button.new()
	_next_btn.position = Vector2(796, 650)
	_next_btn.size = Vector2(300, 48)
	_next_btn.pressed.connect(_next)
	_play_screen.add_child(_next_btn)

	var back := Button.new()
	back.text = "К списку"
	back.position = Vector2(1116, 650)
	back.size = Vector2(140, 48)
	back.pressed.connect(_show_list)
	_play_screen.add_child(back)


func _rich(parent: Control, size: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.custom_minimum_size = Vector2(500, 0)
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	parent.add_child(r)
	return r


func _start_scenario(i: int) -> void:
	_idx = i
	_stage = 0
	_score = 100
	var sc: Dictionary = FaultsData.SCENARIOS[i]
	_list_screen.visible = false
	_play_screen.visible = true
	_title.text = "%d. %s" % [i + 1, sc["title"]]
	_banner.text = "⚠ " + String(sc["banner"])

	var s := ""
	for line in sc["symptoms"]:
		s += "• " + line + "\n"
	_symptoms.text = s.strip_edges()

	var t := ""
	for row in sc["telemetry"]:
		var color := "ff6b5e" if row[2] else "d8dde6"
		t += "%s: [color=#%s][b]%s[/b][/color]\n" % [row[0], color, row[1]]
	_telemetry.text = t.strip_edges()
	_show_stage()


func _show_stage() -> void:
	var sc: Dictionary = FaultsData.SCENARIOS[_idx]
	var st: Dictionary = sc["diag"] if _stage == 0 else sc["act"]
	_hint_used = false
	_stage_lbl.text = "Шаг %d из 2: %s" % [_stage + 1, "диагностика" if _stage == 0 else "действие"]
	_question.text = st["question"]
	_feedback.text = ""
	_next_btn.visible = false
	_hint_btn.disabled = false
	_hint_btn.text = "Подсказка (−%d)" % PENALTY_HINT
	_update_score()

	for c in _options_box.get_children():
		c.queue_free()
	var opts: Array = (st["options"] as Array).duplicate()
	opts.shuffle()
	var first: Button = null
	for o in opts:
		var b := Button.new()
		b.text = o["text"]
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(620, 62)
		b.add_theme_font_size_override("font_size", 17)
		b.pressed.connect(_answer.bind(o, b))
		_options_box.add_child(b)
		if first == null:
			first = b
	first.grab_focus()


func _answer(opt: Dictionary, btn: Button) -> void:
	if opt["correct"]:
		btn.modulate = Color(0.55, 1.0, 0.6)
		for c in _options_box.get_children():
			(c as Button).disabled = true
		_feedback.text = "[color=#8cff99]%s[/color]" % opt["why"]
		_hint_btn.disabled = true
		_next_btn.visible = true
		_next_btn.text = "Далее: выбор действия →" if _stage == 0 else "Завершить сценарий"
		_next_btn.grab_focus()
	else:
		_score = maxi(0, _score - PENALTY_WRONG)
		btn.disabled = true
		btn.modulate = Color(1.0, 0.45, 0.4)
		_feedback.text = "[color=#ff8a80]%s[/color]" % opt["why"]
		_update_score()


func _use_hint() -> void:
	if _hint_used:
		return
	_hint_used = true
	_score = maxi(0, _score - PENALTY_HINT)
	var sc: Dictionary = FaultsData.SCENARIOS[_idx]
	var st: Dictionary = sc["diag"] if _stage == 0 else sc["act"]
	_feedback.text = "[color=#ffe066]Подсказка: %s[/color]" % st["hint"]
	_hint_btn.disabled = true
	_update_score()


func _update_score() -> void:
	_score_lbl.text = "Очки: %d" % _score


func _next() -> void:
	if _stage == 0:
		_stage = 1
		_show_stage()
	else:
		_finish()


func _finish() -> void:
	var sc: Dictionary = FaultsData.SCENARIOS[_idx]
	SaveData.set_value("faults", "done_" + String(sc["id"]), true)

	for c in _options_box.get_children():
		c.queue_free()
	_hint_btn.disabled = true
	_next_btn.visible = false
	_stage_lbl.text = "Сценарий завершён"
	_question.text = "Результат: %d / 100" % _score
	var stars := "★★★" if _score >= 85 else ("★★☆" if _score >= 60 else "★☆☆")
	_feedback.text = stars

	var has_next := _idx + 1 < FaultsData.SCENARIOS.size()
	var nb := Button.new()
	nb.text = "Следующий сценарий →" if has_next else "К списку"
	nb.custom_minimum_size = Vector2(300, 52)
	nb.pressed.connect(_start_scenario.bind(_idx + 1) if has_next else _show_list)
	_options_box.add_child(nb)
	var rb := Button.new()
	rb.text = "Пройти заново"
	rb.custom_minimum_size = Vector2(300, 52)
	rb.pressed.connect(_start_scenario.bind(_idx))
	_options_box.add_child(rb)
	nb.grab_focus()

	# отметка о прохождении всего модуля
	var all_done := true
	for s in FaultsData.SCENARIOS:
		if not bool(SaveData.get_value("faults", "done_" + String(s["id"]), false)):
			all_done = false
	if all_done:
		SaveData.set_value("faults", "completed", true)


func _unhandled_input(event: InputEvent) -> void:
	var back := false
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		back = true
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B:
		back = true
	if back:
		if _play_screen.visible:
			_show_list()
		else:
			_to_menu()


func _to_menu() -> void:
	get_tree().change_scene_to_file("res://menu.tscn")
