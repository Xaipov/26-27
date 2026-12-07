class_name FlightScene
extends Node3D
## Эмулятор полёта. Только вид FPV с камеры дрона.
## При каждом запуске генерируется случайная погода (см. weather.gd).
## «Комната погоды» (weather_room.gd) наследует эту сцену и задаёт погоду вручную.

const GROUND_SHADER := """
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 c = floor(wp.xz / 5.0);
	float chk = mod(c.x + c.y, 2.0);
	ALBEDO = mix(vec3(0.30, 0.45, 0.25), vec3(0.26, 0.40, 0.22), chk);
	ROUGHNESS = 1.0;
}
"""

var drone: Drone
var missions: MissionManager
var audio: FlightAudio
var missions_enabled := true   # в «Комнате погоды» отключается
var weather: Weather
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var rain_fx: GPUParticles3D
var hud_label: Label
var help_label: Label
var wx_box: VBoxContainer
var wx_label: Label
var warn_label: Label
var _t := 0.0


func _ready() -> void:
	_build_environment()
	_build_world()
	_build_rain()
	drone = Drone.new()
	add_child(drone)
	drone.fpv_camera.current = true
	_build_hud()
	_setup_weather()
	_apply_weather()
	audio = FlightAudio.new()
	add_child(audio)
	audio.setup(self)
	if missions_enabled:
		missions = MissionManager.new()
		add_child(missions)
		missions.setup(self)


## Переопределяется в «Комнате погоды».
func _setup_weather() -> void:
	weather = Weather.random()


# ---------------------------------------------------------------- окружение

func _build_environment() -> void:
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)


func _build_rain() -> void:
	rain_fx = GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(18, 0.1, 18)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 3.0
	pm.initial_velocity_min = 22.0
	pm.initial_velocity_max = 26.0
	pm.gravity = Vector3.ZERO
	rain_fx.process_material = pm
	rain_fx.lifetime = 0.7
	rain_fx.amount = 2000
	rain_fx.visibility_aabb = AABB(Vector3(-25, -25, -25), Vector3(50, 50, 50))
	rain_fx.local_coords = false
	var drop := BoxMesh.new()
	drop.size = Vector3(0.012, 0.5, 0.012)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.75, 0.82, 0.95, 0.5)
	drop.material = mat
	rain_fx.draw_pass_1 = drop
	rain_fx.emitting = false
	add_child(rain_fx)


## Применяет текущие параметры погоды к небу, свету, туману и осадкам.
func _apply_weather() -> void:
	var w := weather
	# Время суток: солнце поднимается к полудню
	var elev := 75.0 * sin(PI * clampf((w.hour - 5.0) / 14.0, 0.0, 1.0))
	elev = maxf(elev, 6.0)
	var low := 1.0 - clampf(elev / 40.0, 0.0, 1.0)   # 1 — солнце у горизонта
	sun.rotation_degrees = Vector3(-elev, -30.0 + (w.hour - 12.0) * 12.0, 0.0)
	sun.light_color = Color(1.0, 0.95 - 0.25 * low, 0.9 - 0.5 * low)
	sun.light_energy = lerpf(1.1, 0.35, w.clouds) * lerpf(0.5, 1.0, clampf(elev / 30.0, 0.0, 1.0))
	env.ambient_light_energy = lerpf(0.5, 1.0, clampf(elev / 30.0, 0.0, 1.0))

	# Небо: облачность серит краски, низкое солнце даёт тёплый горизонт
	var top := Color(0.25, 0.5, 0.9).lerp(Color(0.45, 0.48, 0.52), w.clouds)
	var horizon := Color(0.65, 0.78, 0.92).lerp(Color(0.6, 0.62, 0.65), w.clouds)
	horizon = horizon.lerp(Color(0.95, 0.6, 0.35), low * 0.5 * (1.0 - w.clouds))
	top = top.darkened(low * 0.35)
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = horizon
	sky_mat.ground_horizon_color = horizon
	sky_mat.ground_bottom_color = horizon.darkened(0.3)

	# Туман и осадки уменьшают видимость
	env.fog_enabled = w.fog > 0.01 or w.rain > 0.01
	env.fog_density = 0.0015 + w.fog * 0.03 + w.rain * 0.003
	env.fog_light_color = horizon.lerp(Color(0.7, 0.7, 0.72), 0.6)

	rain_fx.emitting = w.rain > 0.01
	rain_fx.amount_ratio = clampf(w.rain, 0.05, 1.0)


# ---------------------------------------------------------------- мир

func _mesh(mesh: Mesh, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)


func _solid(shape: Shape3D, pos: Vector3) -> void:
	var sb := StaticBody3D.new()
	sb.position = pos
	var cs := CollisionShape3D.new()
	cs.shape = shape
	sb.add_child(cs)
	add_child(sb)


func _color_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m


func _build_world() -> void:
	var shader := Shader.new()
	shader.code = GROUND_SHADER
	var ground_mat := ShaderMaterial.new()
	ground_mat.shader = shader
	var plane := PlaneMesh.new()
	plane.size = Vector2(2000, 2000)
	_mesh(plane, Vector3.ZERO, ground_mat)

	var pad := CylinderMesh.new()
	pad.top_radius = 1.0
	pad.bottom_radius = 1.0
	pad.height = 0.01
	_mesh(pad, Vector3(0, -0.005, 0), _color_mat(Color(0.95, 0.8, 0.1)))

	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var trunk_mat := _color_mat(Color(0.35, 0.22, 0.1))
	var leaf_mat := _color_mat(Color(0.12, 0.35, 0.12))
	var wall_mat := _color_mat(Color(0.65, 0.65, 0.68))
	for i in 60:
		var pos := _random_spot(rng)
		var h := rng.randf_range(4.0, 9.0)
		var trunk := CylinderMesh.new()
		trunk.top_radius = 0.25
		trunk.bottom_radius = 0.35
		trunk.height = h
		_mesh(trunk, Vector3(pos.x, h / 2.0, pos.z), trunk_mat)
		var trunk_shape := CylinderShape3D.new()
		trunk_shape.radius = 0.35
		trunk_shape.height = h
		_solid(trunk_shape, Vector3(pos.x, h / 2.0, pos.z))
		var crown := SphereMesh.new()
		crown.radius = rng.randf_range(1.8, 3.0)
		crown.height = crown.radius * 2.0
		_mesh(crown, Vector3(pos.x, h + 0.5, pos.z), leaf_mat)
		var crown_shape := SphereShape3D.new()
		crown_shape.radius = crown.radius
		_solid(crown_shape, Vector3(pos.x, h + 0.5, pos.z))
	for i in 12:
		var pos := _random_spot(rng)
		var box := BoxMesh.new()
		box.size = Vector3(rng.randf_range(8, 18), rng.randf_range(8, 30), rng.randf_range(8, 18))
		_mesh(box, Vector3(pos.x, box.size.y / 2.0, pos.z), wall_mat)
		var box_shape := BoxShape3D.new()
		box_shape.size = box.size
		_solid(box_shape, Vector3(pos.x, box.size.y / 2.0, pos.z))


func _random_spot(rng: RandomNumberGenerator) -> Vector3:
	var p := Vector3.ZERO
	while Vector2(p.x, p.z).length() < 60.0:
		p = Vector3(rng.randf_range(-150, 150), 0, rng.randf_range(-150, 150))
	return p


# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud_label = _label(Vector2(16, 12))
	layer.add_child(hud_label)

	wx_box = VBoxContainer.new()
	wx_box.anchor_left = 1.0
	wx_box.anchor_right = 1.0
	wx_box.offset_left = -470
	wx_box.offset_right = -12
	wx_box.offset_top = 12
	layer.add_child(wx_box)
	wx_label = _label(Vector2.ZERO)
	wx_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wx_box.add_child(wx_label)
	warn_label = _label(Vector2.ZERO)
	warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	warn_label.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
	wx_box.add_child(warn_label)

	help_label = _label(Vector2(16, 0))
	help_label.anchor_top = 1.0
	help_label.anchor_bottom = 1.0
	help_label.offset_top = -236
	help_label.text = "DualShock 4 (режим 2): левый стик — газ/рыскание, правый — тангаж/крен\n" \
		+ "✕ / Enter — моторы вкл/выкл (выкл только на земле)\n" \
		+ "△ (Triangle) / M — режим полёта: Cine → Normal → Sport (можно менять в полёте)\n" \
		+ "Крестовина вверх/вниз или Q/E — наклон камеры;  □ / G — стабилизация подвеса вкл/выкл\n" \
		+ "L1 / H — возврат домой (RTH), повторное нажатие отменяет;  R1 / Space — снимок (задание «Съёмка»)\n" \
		+ "J — задержка видео вкл/выкл;  U — звук вкл/выкл\n" \
		+ "Select / N — выбор задания;  Options / R — сброс;  Circle (○) / Esc — в меню\n" \
		+ "Клавиатура: W/S газ, A/D рыскание, стрелки — тангаж/крен"
	layer.add_child(help_label)


func _label(pos: Vector2) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	return l


func _process(delta: float) -> void:
	_t += delta
	var wind := weather.wind_vector(_t)
	var current := wind.length()
	drone.wind = wind
	drone.env_drain = weather.drain_factor(current) * (missions.drain_scale if missions != null else 1.0)
	rain_fx.global_position = drone.global_position + Vector3(0, 9, 0)

	var state := "МОТОРЫ ВЫКЛ"
	if drone.crashed:
		state = "СТОЛКНОВЕНИЕ! Нажмите R / Options для сброса"
	elif drone.motor_failed:
		state = "ОТКАЗ МОТОРА!"
	elif drone.rth:
		state = "ВОЗВРАТ ДОМОЙ (RTH)"
	elif drone.armed:
		state = "В ПОЛЁТЕ" if drone.position.y > 0.05 else "ГОТОВ К ВЗЛЁТУ"
	hud_label.text = "%s\nВысота: %.1f м\nСкорость: %.1f м/с\nДистанция: %.0f м\nЗаряд АКБ: %d%%\nСпутники: 14\nРежим: %s\nПодвес: %s, наклон %d°\nВидео: %s\nКамера: крен %d°, тангаж %d°\nГеймпад: %s" % [
		state, drone.position.y, drone.horizontal_speed(), drone.distance_from_home(),
		int(drone.battery), drone.mode_name(),
		"стабилизация ВКЛ" if drone.stabilized else "стабилизация ВЫКЛ", int(rad_to_deg(drone.gimbal_tilt)),
		("задержка %d мс" % int(drone.video_delay * 1000.0)) if drone.delay_enabled else "без задержки",
		int(rad_to_deg(asin(clampf(drone.fpv_camera.global_transform.basis.x.y, -1.0, 1.0)))),
		int(rad_to_deg(asin(clampf(-drone.fpv_camera.global_transform.basis.z.y, -1.0, 1.0)))),
		"подключён" if drone.gamepad_connected else "не найден (клавиатура)",
	]

	wx_label.text = weather.describe(current)
	var lines := ""
	for w in weather.warnings(current):
		lines += "⚠ " + String(w) + "\n"
	warn_label.text = lines.strip_edges()


func _unhandled_input(event: InputEvent) -> void:
	if missions != null and missions.menu_open:
		# Пока открыт выбор задания, управлять дроном нельзя
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			_to_menu()
		elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B:
			_to_menu()
		return
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A: drone.toggle_arm()
			JOY_BUTTON_Y: drone.cycle_mode()
			JOY_BUTTON_X: drone.stabilized = not drone.stabilized
			JOY_BUTTON_LEFT_SHOULDER: drone.toggle_rth()
			JOY_BUTTON_RIGHT_SHOULDER:
				if missions != null: missions.on_photo()
			JOY_BUTTON_BACK:
				if missions != null: missions.show_select()
			JOY_BUTTON_START: _reset_drone()
			JOY_BUTTON_B: _to_menu()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ENTER: drone.toggle_arm()
			KEY_M: drone.cycle_mode()
			KEY_G: drone.stabilized = not drone.stabilized
			KEY_H: drone.toggle_rth()
			KEY_J: drone.delay_enabled = not drone.delay_enabled
			KEY_U: audio.toggle()
			KEY_SPACE:
				if missions != null: missions.on_photo()
			KEY_N:
				if missions != null: missions.show_select()
			KEY_R: _reset_drone()
			KEY_ESCAPE: _to_menu()


func _reset_drone() -> void:
	# В задании сброс перезапускает его, иначе просто возвращает дрон на старт
	if missions != null and missions.running:
		missions.start(missions._idx)
	else:
		drone.reset()


func _to_menu() -> void:
	get_tree().change_scene_to_file("res://menu.tscn")
