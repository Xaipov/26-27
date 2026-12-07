extends Node3D
## Модуль «Основные узлы БПЛА»: орбитальная камера, клик по узлу, список узлов,
## прозрачный корпус. Геймпад: правый стик — вращение, L2/R2 — зум,
## L1/R1 — предыдущий/следующий узел, ○ — назад.

const MIN_DIST := 0.25
const MAX_DIST := 2.5

var model: DroneModel
var drone_root: Node3D
var sway := false
var _t := 0.0
var cam: Camera3D
var yaw := 0.6
var pitch := 0.35
var dist := 1.0
var target := Vector3(0.1, 0.0, 0.0)

var selected := ""
var _list: ItemList
var _title: Label
var _desc: RichTextLabel
var _specs: RichTextLabel
var _panel: PanelContainer
var _overlay: StandardMaterial3D
var _dragging := false
var _clicked_at := Vector2.ZERO


func _ready() -> void:
	_build_scene()
	_build_ui()
	_update_camera()


func _build_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.19, 0.25)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.7)
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45, 40, 0)
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -140, 0)
	fill.light_energy = 0.5
	add_child(fill)

	drone_root = Node3D.new()
	add_child(drone_root)
	var rc_root := Node3D.new()
	add_child(rc_root)
	model = DroneModel.new().build(drone_root, true, rc_root, false)

	# Подставка, чтобы дрон не «висел» в пустоте
	var disc := CylinderMesh.new()
	disc.top_radius = 0.7
	disc.bottom_radius = 0.7
	disc.height = 0.01
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.2, 0.23, 0.3)
	var disc_node := MeshInstance3D.new()
	disc_node.mesh = disc
	disc_node.material_override = dm
	disc_node.position = Vector3(0.15, -0.15, 0.0)
	add_child(disc_node)

	cam = Camera3D.new()
	cam.fov = 50.0
	cam.near = 0.02
	add_child(cam)
	cam.make_current()

	_overlay = StandardMaterial3D.new()
	_overlay.albedo_color = Color(1.0, 0.85, 0.1, 0.55)
	_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay.emission_enabled = true
	_overlay.emission = Color(1.0, 0.7, 0.0)
	_overlay.emission_energy_multiplier = 0.8


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# Левая колонка: список узлов + настройки
	var left := PanelContainer.new()
	left.position = Vector2(12, 12)
	left.custom_minimum_size = Vector2(250, 0)
	layer.add_child(left)
	var lv := VBoxContainer.new()
	left.add_child(lv)
	var hdr := Label.new()
	hdr.text = "Узлы дрона"
	hdr.add_theme_font_size_override("font_size", 20)
	lv.add_child(hdr)

	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(230, 330)
	for id in PartsData.ORDER:
		_list.add_item(PartsData.DATA[id]["name"])
	_list.item_selected.connect(func(i: int): _select(PartsData.ORDER[i], false))
	lv.add_child(_list)

	var chk := CheckBox.new()
	chk.text = "Прозрачный корпус"
	chk.toggled.connect(func(on: bool): model.set_shell_transparent(on))
	lv.add_child(chk)

	var sw := CheckBox.new()
	sw.text = "Качать корпус (демо стабилизации)"
	sw.toggled.connect(func(on: bool): sway = on)
	lv.add_child(sw)

	var back := Button.new()
	back.text = "← В меню"
	back.pressed.connect(_to_menu)
	lv.add_child(back)

	# Правая панель: описание выбранного узла
	_panel = PanelContainer.new()
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.offset_left = -380
	_panel.offset_right = -12
	_panel.offset_top = 12
	_panel.custom_minimum_size = Vector2(368, 0)
	_panel.visible = false
	layer.add_child(_panel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	_panel.add_child(rv)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_title)
	_desc = _rich(rv)
	var sh := Label.new()
	sh.text = "Характеристики:"
	rv.add_child(sh)
	_specs = _rich(rv)

	var help := Label.new()
	help.anchor_top = 1.0
	help.anchor_bottom = 1.0
	help.offset_left = 270
	help.offset_top = -34
	help.text = "ЛКМ: клик по узлу / вращение    Колесо: зум    ПКМ: сдвиг    Геймпад: правый стик, L2/R2, L1/R1"
	help.add_theme_color_override("font_outline_color", Color.BLACK)
	help.add_theme_constant_override("outline_size", 4)
	layer.add_child(help)


func _rich(parent: Control) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.fit_content = true
	r.bbcode_enabled = true
	r.scroll_active = false
	r.custom_minimum_size = Vector2(340, 0)
	parent.add_child(r)
	return r


func _select(id: String, update_list := true) -> void:
	selected = id
	model.set_highlight(id, _overlay)
	var d: Dictionary = PartsData.DATA[id]
	_title.text = d["name"]
	_desc.text = d["desc"]
	var s := ""
	for line in d["specs"]:
		s += "• " + line + "\n"
	_specs.text = s.strip_edges()
	_panel.visible = true
	var idx := PartsData.ORDER.find(id)
	if update_list and idx >= 0:
		_list.select(idx)
		_list.ensure_current_is_visible()
	# Плавно наводим камеру на узел
	var mi: MeshInstance3D = model.parts[id][0]
	var tw := create_tween()
	tw.tween_property(self, "target", mi.global_position, 0.35)


func _step_selection(dir: int) -> void:
	var idx := PartsData.ORDER.find(selected)
	idx = (idx + dir + PartsData.ORDER.size()) % PartsData.ORDER.size() if idx >= 0 else 0
	_select(PartsData.ORDER[idx])


func _deselect() -> void:
	selected = ""
	model.set_highlight("", null)
	_panel.visible = false
	_list.deselect_all()


func _update_camera() -> void:
	var off := Vector3(
		cos(pitch) * sin(yaw),
		sin(pitch),
		cos(pitch) * cos(yaw)) * dist
	cam.position = target + off
	cam.look_at(target, Vector3.UP)


func _process(delta: float) -> void:
	_t += delta
	if sway:
		drone_root.rotation = Vector3(sin(_t * 1.3) * 0.35, 0.0, sin(_t * 0.9) * 0.4)
	else:
		drone_root.rotation = Vector3.ZERO
	# Подвес всегда держит горизонт, как стабилизатор настоящего дрона
	model.gimbal.global_transform = Transform3D(Basis.IDENTITY, model.gimbal.global_position)
	var pads := Input.get_connected_joypads()
	if pads.size() > 0:
		var id: int = pads[0]
		var rx := Input.get_joy_axis(id, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y)
		if absf(rx) > 0.15: yaw -= rx * 2.2 * delta
		if absf(ry) > 0.15: pitch = clampf(pitch + ry * 1.6 * delta, -1.4, 1.4)
		var zoom := Input.get_joy_axis(id, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(id, JOY_AXIS_TRIGGER_LEFT)
		if absf(zoom) > 0.1: dist = clampf(dist + zoom * 1.0 * delta, MIN_DIST, MAX_DIST)
	_update_camera()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_dragging = true
					_clicked_at = mb.position
				else:
					_dragging = false
					# клик без заметного перемещения — выбор узла
					if mb.position.distance_to(_clicked_at) < 5.0:
						_pick(mb.position)
			MOUSE_BUTTON_WHEEL_UP:
				dist = clampf(dist * 0.9, MIN_DIST, MAX_DIST)
			MOUSE_BUTTON_WHEEL_DOWN:
				dist = clampf(dist * 1.1, MIN_DIST, MAX_DIST)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging:
			yaw -= mm.relative.x * 0.008
			pitch = clampf(pitch + mm.relative.y * 0.008, -1.4, 1.4)
		elif Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			var right := cam.global_transform.basis.x
			var up := cam.global_transform.basis.y
			target += (-right * mm.relative.x + up * mm.relative.y) * 0.0008 * dist
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_RIGHT_SHOULDER: _step_selection(1)
			JOY_BUTTON_LEFT_SHOULDER: _step_selection(-1)
			JOY_BUTTON_B: _to_menu()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE: _to_menu()
			KEY_RIGHT: _step_selection(1)
			KEY_LEFT: _step_selection(-1)


func _pick(screen_pos: Vector2) -> void:
	var from := cam.project_ray_origin(screen_pos)
	var to := from + cam.project_ray_normal(screen_pos) * 10.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		_deselect()
		return
	var collider: Object = hit["collider"]
	if collider.has_meta("part_id"):
		_select(collider.get_meta("part_id"))


func _to_menu() -> void:
	get_tree().change_scene_to_file("res://menu.tscn")
