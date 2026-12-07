extends Control
## Мини-тест «Собери дрон»: перетащите деталь на слот схемы.
## Работает и мышью (перетаскивание или клик «деталь → слот»),
## и геймпадом (стрелки/крестовина — выбор, ✕ — взять/положить, ○ — назад).

const CENTER := Vector2(640, 300)

# col: 0 — левая колонка слотов, 1 — правая; anchor — точка на схеме (от центра)
const SLOT_DEFS := [
	{"id": "body", "col": 0, "anchor": Vector2(-45, 0),
		"clue": "Несущая основа: к ней крепится всё остальное"},
	{"id": "arms", "col": 0, "anchor": Vector2(-78, -62),
		"clue": "Выносят винты от центра и передают тягу на корпус"},
	{"id": "motors", "col": 0, "anchor": Vector2(-115, -85),
		"clue": "Превращают электричество во вращение винтов"},
	{"id": "props", "col": 0, "anchor": Vector2(-150, 100),
		"clue": "Создают тягу; разница оборотов даёт крен и тангаж"},
	{"id": "compass", "col": 0, "anchor": Vector2(-25, 5),
		"clue": "Определяет курс по магнитному полю Земли"},
	{"id": "camera", "col": 1, "anchor": Vector2(0, -92),
		"clue": "Стабилизированный узел с объективами Hasselblad"},
	{"id": "gnss", "col": 1, "anchor": Vector2(0, -35),
		"clue": "Определяет координаты по спутникам, нужен для RTH"},
	{"id": "imu", "col": 1, "anchor": Vector2(25, 5),
		"clue": "Гироскопы и акселерометры: ориентация дрона"},
	{"id": "battery", "col": 1, "anchor": Vector2(0, 45),
		"clue": "Источник питания, BMS следит за ячейками"},
	{"id": "sensors", "col": 1, "anchor": Vector2(0, 80),
		"clue": "Камеры всенаправленного обхода препятствий"},
]

const PENALTY_MISTAKE := 10
const PENALTY_HINT := 5


class Card extends Button:
	var part_id := ""
	var on_pick: Callable

	func _get_drag_data(_pos: Vector2) -> Variant:
		var l := Label.new()
		l.text = text
		l.add_theme_font_size_override("font_size", 16)
		set_drag_preview(l)
		on_pick.call(self)
		return {"part_id": part_id}


class SlotBtn extends Button:
	var slot_id := ""
	var locked := false
	var on_drop: Callable

	func _can_drop_data(_pos: Vector2, data: Variant) -> bool:
		return not locked and data is Dictionary and data.has("part_id")

	func _drop_data(_pos: Vector2, data: Variant) -> void:
		on_drop.call(self, data["part_id"])


var _slots := {}        # id -> SlotBtn
var _cards := {}        # id -> Card
var _placed := {}       # id -> true
var _selected: Card = null
var _mistakes := 0
var _hints := 0
var _time := 0.0
var _done := false
var _stats: Label
var _msg: Label
var _flow: FlowContainer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.11, 0.15)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_build_ui()
	_start()


func _build_ui() -> void:
	var title := Label.new()
	title.text = "Мини-тест: собери дрон"
	title.position = Vector2(24, 14)
	title.add_theme_font_size_override("font_size", 28)
	add_child(title)

	_stats = Label.new()
	_stats.position = Vector2(760, 20)
	_stats.size = Vector2(496, 30)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats.add_theme_font_size_override("font_size", 18)
	add_child(_stats)

	_msg = Label.new()
	_msg.position = Vector2(24, 52)
	_msg.size = Vector2(1232, 26)
	_msg.add_theme_font_size_override("font_size", 16)
	_msg.text = "Выберите деталь (или перетащите) и положите на слот с подходящим описанием."
	add_child(_msg)

	var counters := [0, 0]
	for def in SLOT_DEFS:
		var col: int = def["col"]
		var b := SlotBtn.new()
		b.slot_id = def["id"]
		b.on_drop = _try_place
		b.position = Vector2(24 if col == 0 else 916, 90 + counters[col] * 82)
		b.size = Vector2(340, 70)
		b.custom_minimum_size = b.size
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 15)
		b.text = def["clue"]
		b.pressed.connect(_on_slot_pressed.bind(b))
		add_child(b)
		_slots[def["id"]] = b
		counters[col] += 1

	var pool_title := Label.new()
	pool_title.text = "Детали:"
	pool_title.position = Vector2(24, 510)
	pool_title.add_theme_font_size_override("font_size", 18)
	add_child(pool_title)

	_flow = FlowContainer.new()
	_flow.position = Vector2(24, 540)
	_flow.size = Vector2(1232, 110)
	_flow.add_theme_constant_override("h_separation", 8)
	_flow.add_theme_constant_override("v_separation", 8)
	add_child(_flow)

	var hint := Button.new()
	hint.text = "Подсказка (−%d)" % PENALTY_HINT
	hint.position = Vector2(24, 664)
	hint.size = Vector2(200, 44)
	hint.pressed.connect(_hint)
	add_child(hint)

	var restart := Button.new()
	restart.text = "Заново"
	restart.position = Vector2(236, 664)
	restart.size = Vector2(140, 44)
	restart.pressed.connect(_start)
	add_child(restart)

	var back := Button.new()
	back.text = "← В меню"
	back.position = Vector2(1116, 664)
	back.size = Vector2(140, 44)
	back.pressed.connect(_to_menu)
	add_child(back)


func _start() -> void:
	for n in get_children():
		if n.is_in_group("result"):
			n.queue_free()
	for c in _flow.get_children():
		c.queue_free()
	_cards.clear()
	_placed.clear()
	_selected = null
	_mistakes = 0
	_hints = 0
	_time = 0.0
	_done = false
	for id in _slots:
		var s: SlotBtn = _slots[id]
		s.locked = false
		s.modulate = Color.WHITE
		for def in SLOT_DEFS:
			if def["id"] == id:
				s.text = def["clue"]

	var ids: Array = []
	for def in SLOT_DEFS:
		ids.append(def["id"])
	ids.shuffle()
	for id in ids:
		var c := Card.new()
		c.part_id = id
		c.on_pick = _select
		c.text = PartsData.DATA[id]["name"]
		c.custom_minimum_size = Vector2(228, 44)
		c.add_theme_font_size_override("font_size", 16)
		c.pressed.connect(_select.bind(c))
		_flow.add_child(c)
		_cards[id] = c
	_msg.text = "Выберите деталь (или перетащите) и положите на слот с подходящим описанием."
	_msg.remove_theme_color_override("font_color")
	queue_redraw()
	(_cards[ids[0]] as Button).grab_focus()


func _process(delta: float) -> void:
	if not _done:
		_time += delta
	_stats.text = "Собрано: %d/%d    Ошибки: %d    Подсказки: %d    Время: %02d:%02d" % [
		_placed.size(), SLOT_DEFS.size(), _mistakes, _hints, int(_time) / 60, int(_time) % 60]


func _select(card: Card) -> void:
	if _done or not is_instance_valid(card):
		return
	if _selected != null and is_instance_valid(_selected):
		_selected.modulate = Color.WHITE
	_selected = card
	card.modulate = Color(1.0, 0.88, 0.35)


func _on_slot_pressed(slot: SlotBtn) -> void:
	if _done or slot.locked:
		return
	if _selected == null or not is_instance_valid(_selected):
		_say("Сначала выберите деталь внизу.", Color(1, 0.85, 0.4))
		return
	_try_place(slot, _selected.part_id)


func _try_place(slot: SlotBtn, part_id: String) -> void:
	if _done or slot.locked or not _cards.has(part_id):
		return
	var info: Dictionary = PartsData.DATA[part_id]
	var first_sentence: String = String(info["desc"]).split(". ")[0]
	if part_id == slot.slot_id:
		slot.locked = true
		slot.text = "✓ " + info["name"]
		slot.modulate = Color(0.55, 1.0, 0.6)
		var card: Card = _cards[part_id]
		_cards.erase(part_id)
		card.queue_free()
		_selected = null
		_placed[part_id] = true
		_say("Верно! %s: %s" % [info["name"], first_sentence], Color(0.55, 1.0, 0.6))
		queue_redraw()
		if _placed.size() == SLOT_DEFS.size():
			_finish()
		else:
			_focus_next_card()
	else:
		_mistakes += 1
		_say("Не подходит. «%s»: %s" % [info["name"], first_sentence], Color(1.0, 0.5, 0.45))
		var tw := create_tween()
		slot.modulate = Color(1.0, 0.4, 0.4)
		tw.tween_property(slot, "modulate", Color.WHITE, 0.6)


func _focus_next_card() -> void:
	for id in _cards:
		(_cards[id] as Button).grab_focus()
		return


func _say(text: String, color: Color) -> void:
	_msg.text = text
	_msg.add_theme_color_override("font_color", color)


func _hint() -> void:
	if _done or _cards.is_empty():
		return
	var id: String
	if _selected != null and is_instance_valid(_selected):
		id = _selected.part_id
	else:
		id = _cards.keys()[0]
		_select(_cards[id])
	_hints += 1
	var slot: SlotBtn = _slots[id]
	var tw := create_tween()
	for i in 3:
		tw.tween_property(slot, "modulate", Color(1.0, 0.9, 0.2), 0.2)
		tw.tween_property(slot, "modulate", Color.WHITE, 0.2)
	_say("Подсказка: для «%s» подсвечен подходящий слот." % PartsData.DATA[id]["name"], Color(1, 0.9, 0.4))


func _score() -> int:
	return maxi(0, 100 - _mistakes * PENALTY_MISTAKE - _hints * PENALTY_HINT)


func _finish() -> void:
	_done = true
	var score := _score()
	var best: int = int(SaveData.get_value("assemble", "best_score", 0))
	var best_time: float = float(SaveData.get_value("assemble", "best_time", 0.0))
	var new_record := score > best or (score == best and (best_time <= 0.0 or _time < best_time))
	if new_record:
		SaveData.set_value("assemble", "best_score", score)
		SaveData.set_value("assemble", "best_time", snappedf(_time, 0.1))
	SaveData.set_value("assemble", "completed", true)

	var panel := PanelContainer.new()
	panel.add_to_group("result")
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 24)
	l.text = "Дрон собран!\nОчки: %d / 100\nОшибки: %d, подсказки: %d, время: %02d:%02d\n%s" % [
		score, _mistakes, _hints, int(_time) / 60, int(_time) % 60,
		"Новый рекорд!" if new_record else "Рекорд: %d" % best]
	v.add_child(l)
	var again := Button.new()
	again.text = "Ещё раз"
	again.custom_minimum_size = Vector2(300, 48)
	again.pressed.connect(_start)
	v.add_child(again)
	var menu := Button.new()
	menu.text = "В меню"
	menu.custom_minimum_size = Vector2(300, 48)
	menu.pressed.connect(_to_menu)
	v.add_child(menu)
	again.grab_focus()


func _draw() -> void:
	var line_col := Color(0.45, 0.5, 0.6, 0.8)
	var body_col := Color(0.55, 0.58, 0.64)
	var font := ThemeDB.fallback_font

	# Схема дрона, вид сверху (перёд — вверху)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var m := CENTER + Vector2(sx * 115, sy * 85)
			draw_line(CENTER + Vector2(sx * 38, sy * 50), m, body_col, 8.0)
			draw_arc(m, 55, 0, TAU, 40, Color(0.5, 0.55, 0.65, 0.35), 2.0)
			draw_circle(m, 14, Color(0.25, 0.27, 0.32))
	draw_rect(Rect2(CENTER - Vector2(45, 80), Vector2(90, 160)), body_col, true)
	draw_rect(Rect2(CENTER - Vector2(45, 80), Vector2(90, 160)), Color(0.8, 0.82, 0.88), false, 2.0)
	draw_circle(CENTER + Vector2(0, -92), 14, Color(0.2, 0.22, 0.28))
	draw_string(font, CENTER + Vector2(-30, -125), "ПЕРЁД", HORIZONTAL_ALIGNMENT_CENTER, 60, 14, Color(0.7, 0.75, 0.85))

	# Выноски к слотам
	for def in SLOT_DEFS:
		var b: SlotBtn = _slots.get(def["id"])
		if b == null:
			continue
		var from := Vector2(b.position.x + (b.size.x if def["col"] == 0 else 0.0), b.position.y + b.size.y / 2.0)
		var to: Vector2 = CENTER + def["anchor"]
		var done: bool = _placed.has(def["id"])
		draw_line(from, to, Color(0.4, 0.9, 0.5, 0.9) if done else line_col, 2.0)
		draw_circle(to, 6, Color(0.4, 0.9, 0.5) if done else Color(0.95, 0.8, 0.3))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		_to_menu()
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B:
		_to_menu()


func _to_menu() -> void:
	get_tree().change_scene_to_file("res://menu.tscn")
