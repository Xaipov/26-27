class_name MissionManager
extends Node
## Задания эмулятора полёта и система оценки.
## Оценка (100 очков): точность 50 + время 20 + расход батареи 15 + соблюдение ТБ 15.
## Рекорды не сохраняются, запоминается только отметка «выполнено».

const MISSIONS := [
	{"id": "hover", "title": "1. Взлёт и зависание",
		"brief": "Взлетите на 10 м и удерживайте дрон в зелёной сфере 15 секунд.",
		"limit": 180.0, "par_time": 45.0, "par_batt": 4.0},
	{"id": "route", "title": "2. Полёт по маршруту",
		"brief": "Пролетите по порядку через 5 точек маршрута. Текущая точка — жёлтая сфера.",
		"limit": 240.0, "par_time": 80.0, "par_batt": 9.0},
	{"id": "photo", "title": "3. Съёмка объекта",
		"brief": "Займите 3 ракурса (синие сферы), наведите камеру на красный объект (наклон Q/E или крестовина) и сделайте кадр: Space / R1.",
		"limit": 300.0, "par_time": 120.0, "par_batt": 14.0},
	{"id": "rth", "title": "4. Возврат домой при низком заряде",
		"brief": "Вы далеко от дома, заряд низкий. Запустите возврат домой (H / L1) и дождитесь посадки у точки взлёта. Зелёный луч — над точкой дома.",
		"limit": 150.0, "par_time": 80.0, "par_batt": 18.0},
	{"id": "emergency", "title": "5. Аварийная посадка",
		"brief": "Взлетите выше 30 м. Произойдёт отказ мотора: посадите дрон в зелёной зоне мягко. Держите газ вверх, чтобы смягчить падение.",
		"limit": 180.0, "par_time": 60.0, "par_batt": 8.0},
]

const HOLD_RADIUS := 2.5
const HOLD_TIME := 15.0
const WP_RADIUS := 5.0
const ALT_LIMIT := 120.0      # нарушение: выше 120 м
const DIST_LIMIT := 500.0     # нарушение: дальше 500 м от дома (вне прямой видимости)
const ZONE_RADIUS := 8.0

var scene: FlightScene
var drone: Drone
var menu_open := true
var running := false
var drain_scale := 1.0        # множитель расхода батареи для текущего задания

var _idx := -1
var _t := 0.0
var _batt_start := 100.0
var _violations := 0
var _viol_cd := 0.0
var _viol_note := ""
var _status := ""

var _markers: Node3D
var _layer: CanvasLayer
var _select_panel: PanelContainer
var _select_buttons: Array = []
var _info_panel: PanelContainer
var _info_label: Label
var _result_panel: PanelContainer
var _result_box: VBoxContainer
var _flash: ColorRect
var _msg_label: Label
var _msg_t := 0.0

# состояние заданий
var _hold := 0.0
var _err_sum := 0.0
var _target := Vector3.ZERO
var _marker: MeshInstance3D
var _wps: Array = []
var _wp_nodes: Array = []
var _wp_i := 0
var _wp_acc: Array = []
var _inside := false
var _min_d := 0.0
var _inside_t := 0.0
var _mon := Vector3.ZERO
var _views: Array = []
var _view_nodes: Array = []
var _shot_i := 0
var _shot_q: Array = []
var _bad_shots := 0
var _rth_t := -1.0
var _landed_t := 0.0
var _failed := false
var _zone := Vector3.ZERO


func setup(s: FlightScene) -> void:
	scene = s
	drone = s.drone
	_markers = Node3D.new()
	scene.add_child(_markers)
	_layer = CanvasLayer.new()
	add_child(_layer)
	_build_ui()
	show_select()


# ---------------------------------------------------------------- интерфейс

func _build_ui() -> void:
	# выбор задания
	_select_panel = PanelContainer.new()
	_select_panel.set_anchors_preset(Control.PRESET_CENTER)
	_select_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_select_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_layer.add_child(_select_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_select_panel.add_child(v)
	var t := Label.new()
	t.text = "Выбор задания"
	t.add_theme_font_size_override("font_size", 26)
	v.add_child(t)
	var free := Button.new()
	free.text = "Свободный полёт"
	free.custom_minimum_size = Vector2(520, 46)
	free.pressed.connect(_choose.bind(-1))
	v.add_child(free)
	_select_buttons.append(free)
	for i in MISSIONS.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(520, 46)
		b.pressed.connect(_choose.bind(i))
		v.add_child(b)
		_select_buttons.append(b)
	var back := Button.new()
	back.text = "← В меню"
	back.custom_minimum_size = Vector2(520, 42)
	back.pressed.connect(func(): scene._to_menu())
	v.add_child(back)
	var hint := Label.new()
	hint.text = "N / Select — вернуться к выбору заданий в любой момент"
	hint.add_theme_font_size_override("font_size", 14)
	v.add_child(hint)

	# информация о задании
	_info_panel = PanelContainer.new()
	_info_panel.anchor_left = 0.5
	_info_panel.anchor_right = 0.5
	_info_panel.offset_left = -300
	_info_panel.offset_right = 300
	_info_panel.offset_top = 8
	_info_panel.visible = false
	_layer.add_child(_info_panel)
	_info_label = Label.new()
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.custom_minimum_size = Vector2(580, 0)
	_info_label.add_theme_font_size_override("font_size", 17)
	_info_panel.add_child(_info_label)

	# короткие сообщения по центру
	_msg_label = Label.new()
	_msg_label.anchor_right = 1.0
	_msg_label.offset_top = 170
	_msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg_label.add_theme_font_size_override("font_size", 28)
	_msg_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_msg_label.add_theme_constant_override("outline_size", 6)
	_layer.add_child(_msg_label)

	# вспышка кадра
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_flash)

	# результат
	_result_panel = PanelContainer.new()
	_result_panel.set_anchors_preset(Control.PRESET_CENTER)
	_result_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_result_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_result_panel.visible = false
	_layer.add_child(_result_panel)
	_result_box = VBoxContainer.new()
	_result_box.add_theme_constant_override("separation", 8)
	_result_panel.add_child(_result_box)


func _refresh_select_texts() -> void:
	for i in MISSIONS.size():
		var done := bool(SaveData.get_value("flight", "done_" + String(MISSIONS[i]["id"]), false))
		(_select_buttons[i + 1] as Button).text = "%s%s" % [MISSIONS[i]["title"], "    ✓ выполнено" if done else ""]


func show_select() -> void:
	_clear_markers()
	running = false
	menu_open = true
	_idx = -1
	drain_scale = 1.0
	_info_panel.visible = false
	_result_panel.visible = false
	_msg_label.text = ""
	_select_panel.visible = true
	drone.reset()
	drone.input_enabled = false
	_refresh_select_texts()
	(_select_buttons[0] as Button).grab_focus()


func _choose(i: int) -> void:
	if i < 0:
		_select_panel.visible = false
		menu_open = false
		running = false
		drone.input_enabled = true
		scene.get_viewport().gui_release_focus()
	else:
		start(i)


func _say(text: String, seconds := 2.5, color := Color.WHITE) -> void:
	_msg_label.text = text
	_msg_label.add_theme_color_override("font_color", color)
	_msg_t = seconds


# ---------------------------------------------------------------- запуск

func start(i: int) -> void:
	_idx = i
	_t = 0.0
	_violations = 0
	_viol_cd = 0.0
	_viol_note = ""
	_failed = false
	_landed_t = 0.0
	_rth_t = -1.0
	drain_scale = 1.0
	_clear_markers()
	drone.reset()
	_msg_label.text = ""
	menu_open = false
	_select_panel.visible = false
	_result_panel.visible = false
	scene.get_viewport().gui_release_focus()
	drone.input_enabled = true

	match MISSIONS[i]["id"]:
		"hover": _init_hover()
		"route": _init_route()
		"photo": _init_photo()
		"rth": _init_rth()
		"emergency": _init_emergency()

	_batt_start = drone.battery
	running = true
	_info_panel.visible = true


func _init_hover() -> void:
	_target = Vector3(0, 10, 0)
	_hold = 0.0
	_err_sum = 0.0
	_marker = _sphere(_target, HOLD_RADIUS, Color(0.3, 1.0, 0.4, 0.3))


func _init_route() -> void:
	_wps.clear()
	_wp_nodes.clear()
	_wp_acc.clear()
	_wp_i = 0
	_inside = false
	var base := randf() * TAU
	for k in 5:
		var a := base + k * TAU / 5.0 + randf_range(-0.25, 0.25)
		var r := randf_range(22.0, 34.0)
		_wps.append(Vector3(sin(a) * r, randf_range(10.0, 22.0), -cos(a) * r))
		_wp_nodes.append(_sphere(_wps[k], WP_RADIUS, Color(0.6, 0.6, 0.7, 0.18)))
	_refresh_wps()


func _init_photo() -> void:
	var a := randf() * TAU
	var r := randf_range(15.0, 28.0)
	_mon = Vector3(sin(a) * r, 0.0, -cos(a) * r)
	_build_monument(_mon)
	_views.clear()
	_view_nodes.clear()
	_shot_q.clear()
	_shot_i = 0
	_bad_shots = 0
	var base := randf() * TAU
	for k in 3:
		var b := base + k * TAU / 3.0
		var v := _mon + Vector3(sin(b) * 15.0, 9.0, cos(b) * 15.0)
		_views.append(v)
		_view_nodes.append(_sphere(v, 3.5, Color(0.4, 0.6, 1.0, 0.2)))
	_refresh_views()


func _init_rth() -> void:
	var a := randf() * TAU
	var dist := randf_range(150.0, 190.0)
	drone.position = Vector3(sin(a) * dist, 40.0, -cos(a) * dist)
	drone.yaw = randf() * TAU
	drone.armed = true
	drone.battery = 22.0
	# Эффективный расход фиксируется, чтобы погода не ломала задание
	drain_scale = 1.8 / maxf(scene.weather.drain_factor(scene.weather.wind_speed), 1.0)
	var beam := CylinderMesh.new()
	beam.top_radius = 0.8
	beam.bottom_radius = 0.8
	beam.height = 90.0
	_add_marker(beam, Vector3(0, 45, 0), Color(0.3, 1.0, 0.4, 0.35))


func _init_emergency() -> void:
	_zone = Vector3.ZERO


# ---------------------------------------------------------------- маркеры

func _clear_markers() -> void:
	for c in _markers.get_children():
		c.queue_free()


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _add_marker(mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _mat(color)
	_markers.add_child(mi)
	return mi


func _sphere(pos: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	return _add_marker(m, pos, color)


func _recolor(mi: MeshInstance3D, color: Color) -> void:
	(mi.material_override as StandardMaterial3D).albedo_color = color


func _build_monument(pos: Vector3) -> void:
	var body := CylinderMesh.new()
	body.top_radius = 1.2
	body.bottom_radius = 1.4
	body.height = 6.0
	var bm := MeshInstance3D.new()
	bm.mesh = body
	bm.position = pos + Vector3(0, 3.0, 0)
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.85, 0.15, 0.12)
	bm.material_override = red
	_markers.add_child(bm)
	var top := SphereMesh.new()
	top.radius = 1.5
	top.height = 3.0
	var tm := MeshInstance3D.new()
	tm.mesh = top
	tm.position = pos + Vector3(0, 7.0, 0)
	var yel := StandardMaterial3D.new()
	yel.albedo_color = Color(0.95, 0.8, 0.15)
	tm.material_override = yel
	_markers.add_child(tm)
	var sb := StaticBody3D.new()
	sb.position = pos + Vector3(0, 3.0, 0)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 1.4
	shape.height = 6.0
	cs.shape = shape
	sb.add_child(cs)
	_markers.add_child(sb)


func _build_zone(pos: Vector3) -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = ZONE_RADIUS
	disc.bottom_radius = ZONE_RADIUS
	disc.height = 0.1
	_add_marker(disc, Vector3(pos.x, 0.06, pos.z), Color(0.3, 1.0, 0.4, 0.45))
	var beam := CylinderMesh.new()
	beam.top_radius = 0.4
	beam.bottom_radius = 0.4
	beam.height = 60.0
	_add_marker(beam, Vector3(pos.x, 30.0, pos.z), Color(0.3, 1.0, 0.4, 0.3))


func _refresh_wps() -> void:
	for k in _wp_nodes.size():
		var node: MeshInstance3D = _wp_nodes[k]
		if k < _wp_i:
			node.visible = false
		elif k == _wp_i:
			_recolor(node, Color(1.0, 0.8, 0.2, 0.35))
		else:
			_recolor(node, Color(0.6, 0.6, 0.7, 0.18))


func _refresh_views() -> void:
	for k in _view_nodes.size():
		var node: MeshInstance3D = _view_nodes[k]
		if k < _shot_i:
			node.visible = false
		elif k == _shot_i:
			_recolor(node, Color(0.3, 0.6, 1.0, 0.4))
		else:
			_recolor(node, Color(0.4, 0.6, 1.0, 0.15))


# ---------------------------------------------------------------- цикл

func _process(delta: float) -> void:
	if _msg_t > 0.0:
		_msg_t -= delta
		if _msg_t <= 0.0:
			_msg_label.text = ""
	if _flash.color.a > 0.0:
		_flash.color.a = maxf(0.0, _flash.color.a - delta * 2.5)
	if not running:
		return

	_t += delta
	_viol_cd = maxf(0.0, _viol_cd - delta)
	_check_safety()

	if drone.crashed:
		_finish(false, 0.0, "Столкновение или жёсткая посадка: дрон разбит.")
		return

	var id: String = MISSIONS[_idx]["id"]
	match id:
		"hover": _update_hover(delta)
		"route": _update_route(delta)
		"photo": _update_photo()
		"rth": _update_rth(delta)
		"emergency": _update_emergency(delta)

	if running and _t >= float(MISSIONS[_idx]["limit"]):
		_finish(false, 0.0, "Время вышло.")
		return

	var m: Dictionary = MISSIONS[_idx]
	_info_label.text = "%s\n%s\n%s\nВремя: %02d:%02d / %02d:%02d    Нарушения ТБ: %d%s" % [
		m["title"], m["brief"], _status, int(_t) / 60, int(_t) % 60,
		int(m["limit"]) / 60, int(m["limit"]) % 60, _violations,
		("  (" + _viol_note + ")") if _viol_note != "" and _viol_cd > 0.0 else ""]


func _check_safety() -> void:
	if not drone.armed or _viol_cd > 0.0:
		return
	if drone.position.y > ALT_LIMIT:
		_violation("превышена высота 120 м")
	elif drone.distance_from_home() > DIST_LIMIT:
		_violation("дальше 500 м от точки взлёта")


func _violation(note: String) -> void:
	_violations += 1
	_viol_note = note
	_viol_cd = 5.0
	_say("Нарушение ТБ: " + note, 2.5, Color(1.0, 0.6, 0.3))


func _dir_text(target: Vector3) -> String:
	var to := target - drone.position
	var flat := Vector2(to.x, to.z)
	var hdg := Basis(Vector3.UP, drone.yaw)
	var f3 := hdg * Vector3.FORWARD
	var fwd := Vector2(f3.x, f3.z)
	var ang := rad_to_deg(absf(fwd.angle_to(flat)))
	var side := "справа" if to.dot(hdg * Vector3.RIGHT) > 0.0 else "слева"
	return "%.0f м, цель %d° %s, по высоте %+.0f м" % [Vector2(to.x, to.z).length(), int(ang), side, to.y]


# ---------------------------------------------------------------- 1. зависание

func _update_hover(delta: float) -> void:
	var d := drone.position.distance_to(_target)
	if drone.armed and d <= HOLD_RADIUS:
		_hold += delta
		_err_sum += d * delta
		_recolor(_marker, Color(0.3, 1.0, 0.4, 0.45))
	else:
		_recolor(_marker, Color(0.3, 1.0, 0.4, 0.2))
	_status = "Удержание: %.1f / %.0f с.  До цели: %s" % [_hold, HOLD_TIME, _dir_text(_target)]
	if _hold >= HOLD_TIME:
		var avg := _err_sum / _hold
		_finish(true, clampf(1.0 - avg / 3.0, 0.0, 1.0), "Среднее отклонение от центра: %.1f м." % avg)


# ---------------------------------------------------------------- 2. маршрут

func _update_route(delta: float) -> void:
	var wp: Vector3 = _wps[_wp_i]
	var d := drone.position.distance_to(wp)
	_status = "Точка %d из %d: %s" % [_wp_i + 1, _wps.size(), _dir_text(wp)]
	if not drone.armed:
		return
	if d <= WP_RADIUS:
		if not _inside:
			_inside = true
			_min_d = d
			_inside_t = 0.0
		else:
			_min_d = minf(_min_d, d)
			_inside_t += delta
		if d > _min_d + 0.6 or _inside_t > 1.2:
			_wp_acc.append(clampf(1.25 - _min_d / 4.0, 0.0, 1.0))
			_say("Точка %d пройдена" % (_wp_i + 1), 1.5, Color(1.0, 0.9, 0.4))
			_wp_i += 1
			_inside = false
			_refresh_wps()
			if _wp_i >= _wps.size():
				var s := 0.0
				for q in _wp_acc:
					s += float(q)
				_finish(true, s / _wp_acc.size(), "Маршрут пройден.")
	else:
		_inside = false


# ---------------------------------------------------------------- 3. съёмка

func _update_photo() -> void:
	var v: Vector3 = _views[_shot_i]
	_status = "Кадр %d из 3. До ракурса: %s. Space / R1 — снимок" % [_shot_i + 1, _dir_text(v)]


func on_photo() -> void:
	if menu_open or not running or _idx < 0 or MISSIONS[_idx]["id"] != "photo":
		return
	_flash.color.a = 0.8
	var v: Vector3 = _views[_shot_i]
	var d := drone.position.distance_to(v)
	var cam_fwd := -drone.gimbal.global_transform.basis.z
	var to_t := (_mon + Vector3(0, 3.0, 0) - drone.position).normalized()
	var aim := rad_to_deg(cam_fwd.angle_to(to_t))
	if d <= 5.0 and aim <= 14.0:
		var q := 0.5 * clampf(1.15 - d / 6.0, 0.0, 1.0) + 0.5 * clampf(1.15 - aim / 16.0, 0.0, 1.0)
		_shot_q.append(q)
		_say("Кадр %d засчитан: качество %d%%" % [_shot_i + 1, int(q * 100.0)], 2.0, Color(0.5, 1.0, 0.6))
		_shot_i += 1
		_refresh_views()
		if _shot_i >= 3:
			var s := 0.0
			for x in _shot_q:
				s += float(x)
			var acc := (s / 3.0) * maxf(0.6, 1.0 - 0.1 * _bad_shots)
			_finish(true, acc, "Неудачных кадров: %d." % _bad_shots)
	else:
		_bad_shots += 1
		var reasons := PackedStringArray()
		if d > 5.0:
			reasons.append("далеко от ракурса (%.0f м)" % d)
		if aim > 14.0:
			reasons.append("камера не наведена на объект (%d°)" % int(aim))
		_say("Кадр не засчитан: " + ", ".join(reasons), 2.5, Color(1.0, 0.55, 0.45))


# ---------------------------------------------------------------- 4. возврат домой

func _update_rth(delta: float) -> void:
	if drone.rth and _rth_t < 0.0:
		_rth_t = _t
	var dist := drone.distance_from_home()
	_status = "Заряд %d%%, до дома %.0f м. %s" % [int(drone.battery), dist,
		"Возврат домой: ВКЛ" if drone.rth else "Нажмите H / L1 для возврата домой"]
	if drone.position.y < 0.1 and drone.horizontal_speed() < 0.7 and _t > 3.0:
		_landed_t += delta
	else:
		_landed_t = 0.0
	if _landed_t >= 1.0 or (not drone.armed and drone.position.y < 0.1 and _t > 3.0):
		var note := "RTH запущен на %d с." % int(_rth_t) if _rth_t >= 0.0 else "Возврат домой не использовался."
		if dist <= 15.0:
			_finish(true, clampf(1.2 - dist / 12.0, 0.0, 1.0), "Посадка в %.0f м от дома. %s" % [dist, note])
		else:
			_finish(false, 0.0, "Посадка далеко от дома (%.0f м). %s" % [dist, note])


# ---------------------------------------------------------------- 5. аварийная посадка

func _update_emergency(_delta: float) -> void:
	if not _failed:
		_status = "Наберите высоту 30 м (сейчас %.0f м)" % drone.position.y
		if drone.armed and drone.position.y >= 30.0:
			_failed = true
			drone.motor_failed = true
			drone.rth = false
			var a := randf() * TAU
			drone.fail_bias = Vector3(sin(a), 0.0, cos(a)) * 1.2
			drone.fail_spin = 1.0 if randf() < 0.5 else -1.0
			var b := randf() * TAU
			_zone = Vector3(drone.position.x + sin(b) * 28.0, 0.0, drone.position.z - cos(b) * 28.0)
			_build_zone(_zone)
			_say("ОТКАЗ МОТОРА! Садитесь в зелёной зоне", 4.0, Color(1.0, 0.4, 0.35))
		return
	var flat := Vector2(drone.position.x - _zone.x, drone.position.z - _zone.z)
	_status = "ОТКАЗ МОТОРА! До зоны: %s. Высота %.0f м" % [_dir_text(_zone), drone.position.y]
	if drone.position.y < 0.08 and not drone.crashed:
		var d := flat.length()
		if d <= ZONE_RADIUS:
			_finish(true, clampf(1.15 - d / ZONE_RADIUS, 0.0, 1.0), "Мягкая посадка в %.1f м от центра зоны." % d)
		else:
			_finish(false, 0.0, "Посадка вне зоны (%.0f м от центра)." % d)


# ---------------------------------------------------------------- итоги

func _finish(success: bool, acc: float, note: String) -> void:
	running = false
	drone.input_enabled = false
	drone.rth = false
	_info_panel.visible = false
	var m: Dictionary = MISSIONS[_idx]

	for c in _result_box.get_children():
		c.queue_free()
	var title := Label.new()
	title.add_theme_font_size_override("font_size", 26)
	_result_box.add_child(title)
	var body := Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(520, 0)
	body.add_theme_font_size_override("font_size", 18)
	_result_box.add_child(body)

	if success:
		var used := maxf(0.0, _batt_start - drone.battery)
		var par_t: float = m["par_time"]
		var lim: float = m["limit"]
		var par_b: float = m["par_batt"]
		var p_acc := 50.0 * acc
		var p_time := 20.0 * clampf(1.0 - maxf(0.0, _t - par_t) / (lim - par_t), 0.0, 1.0)
		var p_batt := 15.0 * clampf(1.0 - maxf(0.0, used - par_b) / par_b, 0.0, 1.0)
		var p_safe := 15.0 * maxf(0.0, 1.0 - 0.34 * _violations)
		var total := int(round(p_acc + p_time + p_batt + p_safe))
		var stars := "★★★" if total >= 85 else ("★★☆" if total >= 60 else "★☆☆")
		title.text = "Задание выполнено! %s" % stars
		body.text = "%s\n\nТочность: %d%%  (%d из 50)\nВремя: %d с, эталон %d с  (%d из 20)\nРасход батареи: %.0f%%, эталон %.0f%%  (%d из 15)\nНарушения ТБ: %d  (%d из 15)\n\nИТОГО: %d / 100" % [
			note, int(acc * 100.0), int(round(p_acc)), int(_t), int(par_t), int(round(p_time)),
			used, par_b, int(round(p_batt)), _violations, int(round(p_safe)), total]
		SaveData.set_value("flight", "done_" + String(m["id"]), true)
	else:
		title.text = "Задание провалено"
		body.text = "%s\n\nПопробуйте ещё раз." % note

	var retry := _result_button("Повторить", start.bind(_idx))
	if success and _idx + 1 < MISSIONS.size():
		_result_button("Следующее задание", start.bind(_idx + 1))
	_result_button("Выбор задания", show_select)
	_result_button("В меню", func(): scene._to_menu())
	_result_panel.visible = true
	retry.grab_focus()


func _result_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 44)
	b.pressed.connect(cb)
	_result_box.add_child(b)
	return b
