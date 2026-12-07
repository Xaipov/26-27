extends Node3D
## Тестовая сцена прототипа: небо, поле, дрон, камеры, телеметрия.

const GROUND_SHADER := """
shader_type spatial;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 c = floor(wp.xz / 5.0);
	float chk = mod(c.x + c.y, 2.0);
	ALBEDO = mix(vec3(0.30, 0.45, 0.25), vec3(0.26, 0.40, 0.22), chk);
	ROUGHNESS = 1.0;
}
"""

var drone: Drone
var chase_cam: Camera3D
var fpv_mode := false
var hud_label: Label
var help_label: Label


func _ready() -> void:
	_build_environment()
	_build_world()

	drone = Drone.new()
	add_child(drone)

	chase_cam = Camera3D.new()
	chase_cam.fov = 70.0
	add_child(chase_cam)
	chase_cam.position = Vector3(0, 1.5, 3.5)
	chase_cam.look_at(Vector3(0, 0.3, 0), Vector3.UP)
	chase_cam.current = true

	_build_hud()


func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)


func _build_world() -> void:
	# Земля с шахматной раскраской
	var shader := Shader.new()
	shader.code = GROUND_SHADER
	var ground_mat := ShaderMaterial.new()
	ground_mat.shader = shader
	var plane := PlaneMesh.new()
	plane.size = Vector2(2000, 2000)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = ground_mat
	add_child(ground)

	# Посадочная площадка
	var pad_mesh := CylinderMesh.new()
	pad_mesh.top_radius = 1.0
	pad_mesh.bottom_radius = 1.0
	pad_mesh.height = 0.01
	var pad_mat := StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.95, 0.8, 0.1)
	var pad := MeshInstance3D.new()
	pad.mesh = pad_mesh
	pad.material_override = pad_mat
	pad.position = Vector3(0, -0.005, 0)
	add_child(pad)

	# Деревья и здания для ориентиров (пока без коллизий)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.35, 0.22, 0.1)
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.12, 0.35, 0.12)
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.65, 0.65, 0.68)

	for i in 60:
		var pos := _random_spot(rng)
		var h := rng.randf_range(4.0, 9.0)
		var trunk := CylinderMesh.new()
		trunk.top_radius = 0.25
		trunk.bottom_radius = 0.35
		trunk.height = h
		var t := MeshInstance3D.new()
		t.mesh = trunk
		t.material_override = trunk_mat
		t.position = Vector3(pos.x, h / 2.0, pos.z)
		add_child(t)
		var crown := SphereMesh.new()
		crown.radius = rng.randf_range(1.8, 3.0)
		crown.height = crown.radius * 2.0
		var c := MeshInstance3D.new()
		c.mesh = crown
		c.material_override = leaf_mat
		c.position = Vector3(pos.x, h + 0.5, pos.z)
		add_child(c)

	for i in 12:
		var pos := _random_spot(rng)
		var size := Vector3(rng.randf_range(8, 18), rng.randf_range(8, 30), rng.randf_range(8, 18))
		var box := BoxMesh.new()
		box.size = size
		var b := MeshInstance3D.new()
		b.mesh = box
		b.material_override = wall_mat
		b.position = Vector3(pos.x, size.y / 2.0, pos.z)
		add_child(b)


func _random_spot(rng: RandomNumberGenerator) -> Vector3:
	# Не ставим объекты ближе 15 м к точке старта
	var p := Vector3.ZERO
	while Vector2(p.x, p.z).length() < 15.0:
		p = Vector3(rng.randf_range(-150, 150), 0, rng.randf_range(-150, 150))
	return p


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	hud_label = _make_label(Vector2(16, 12))
	layer.add_child(hud_label)

	help_label = _make_label(Vector2(16, 0))
	help_label.anchor_top = 1.0
	help_label.anchor_bottom = 1.0
	help_label.offset_top = -130
	help_label.text = "DualShock 4 (режим 2): левый стик — газ/рыскание, правый — тангаж/крен\n" \
		+ "Cross (✕) / Enter — моторы вкл/выкл (выкл только на земле)\n" \
		+ "Triangle (△) / C — камера: сзади / FPV      Options / R — сброс\n" \
		+ "Клавиатура: W/S газ, A/D рыскание, стрелки — тангаж/крен"
	layer.add_child(help_label)


func _make_label(pos: Vector2) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	return l


func _process(delta: float) -> void:
	# Камера преследования
	var heading := Basis(Vector3.UP, drone.yaw)
	var target := drone.position + heading * Vector3(0, 1.2, 3.2)
	target.y = maxf(target.y, 0.4)
	chase_cam.position = chase_cam.position.lerp(target, clampf(6.0 * delta, 0.0, 1.0))
	chase_cam.look_at(drone.position + Vector3(0, 0.2, 0), Vector3.UP)

	var state := "МОТОРЫ ВЫКЛ"
	if drone.armed:
		state = "В ПОЛЁТЕ" if drone.position.y > 0.05 else "ГОТОВ К ВЗЛЁТУ"
	hud_label.text = "%s\nВысота: %.1f м\nСкорость: %.1f м/с\nДистанция: %.0f м\nЗаряд АКБ: %d%%\nСпутники: 14\nГеймпад: %s" % [
		state,
		drone.position.y,
		drone.horizontal_speed(),
		drone.distance_from_home(),
		int(drone.battery),
		"подключён" if drone.gamepad_connected else "не найден (клавиатура)",
	]


func _toggle_camera() -> void:
	fpv_mode = not fpv_mode
	if fpv_mode:
		drone.fpv_camera.current = true
	else:
		chase_cam.current = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A:
				drone.toggle_arm()
			JOY_BUTTON_Y:
				_toggle_camera()
			JOY_BUTTON_START:
				drone.reset()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ENTER:
				drone.toggle_arm()
			KEY_C:
				_toggle_camera()
			KEY_R:
				drone.reset()
