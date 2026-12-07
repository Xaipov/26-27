class_name Drone
extends CharacterBody3D
## Упрощённая модель квадрокоптера (этап 1: прототип физики).
## Стики -> целевые углы крена/тангажа и скорость набора высоты.
## Горизонтальное ускорение = g * tan(угол наклона), плюс аэродинамическое сопротивление.

const GRAVITY := 9.81

enum Mode { CINE, NORMAL, SPORT }
# tilt — макс. наклон (°), speed — предел скорости (м/с), climb/descent — вертикальные
# скорости (м/с), yaw — макс. скорость рыскания (°/с), att — резкость отработки угла,
# drain — множитель расхода батареи
const MODES := {
	Mode.CINE: {"name": "Cine", "tilt": 15.0, "speed": 6.0, "climb": 2.0, "descent": 1.5, "yaw": 40.0, "att": 4.0, "drain": 0.9},
	Mode.NORMAL: {"name": "Normal", "tilt": 25.0, "speed": 12.0, "climb": 4.0, "descent": 3.0, "yaw": 70.0, "att": 8.0, "drain": 1.0},
	Mode.SPORT: {"name": "Sport", "tilt": 40.0, "speed": 20.0, "climb": 6.0, "descent": 4.0, "yaw": 100.0, "att": 12.0, "drain": 1.3},
}
const CRASH_SPEED := 2.5        # м/с: удар сильнее — авария
const COLLIDER_RADIUS := 0.3
const YAW_ACCEL := deg_to_rad(180.0)     # плавность разгона/торможения вращения
const YAW_EXPO := 0.5                    # 0 = линейно, 1 = очень мягко у центра
const VERTICAL_ACCEL := 8.0     # м/с^2
const DEADZONE := 0.12
const BATTERY_FULL_SECONDS := 900.0  # полный разряд при висении ~15 мин

var mode: int = Mode.NORMAL
var crashed := false
var wind := Vector3.ZERO        # вектор ветра, м/с (куда дует); задаётся сценой
var env_drain := 1.0            # множитель расхода батареи от погоды
var input_enabled := true       # false — стики и клавиши игнорируются
const WIND_FORCE := 0.4         # ускорение от ветра на 1 м/с ветра
const RTH_ALT := 50.0           # высота возврата домой, м
const RTH_SPEED := 8.0          # скорость возврата, м/с
const HARD_LANDING := 4.5       # вертикальная скорость касания, при которой дрон разбивается

var rth := false                # автоматический возврат домой
var rth_phase := 0              # 0 — набор высоты, 1 — полёт домой, 2 — посадка
var motor_failed := false       # отказ одного мотора (для задания «аварийная посадка»)
var fail_bias := Vector3.ZERO   # дрейф при отказе, м/с²
var fail_spin := 1.0            # направление раскрутки при отказе
var yaw := 0.0
var yaw_rate := 0.0
var pitch := 0.0
var roll := 0.0
var armed := false
var battery := 100.0
var home_position := Vector3.ZERO
var gamepad_connected := false
var fpv_camera: Camera3D
var gimbal: Node3D
var delay_enabled := true       # имитация задержки видеоканала
var video_delay := 0.1          # текущая задержка, с (растёт с расстоянием)
var _hist: Array = []           # история положения камеры: [время, Transform3D]
var _clock := 0.0
var _model: DroneModel
var _body_hidden := false
var stabilized := true          # электронная стабилизация подвеса
var gimbal_tilt := 0.0          # наклон камеры, рад (0 = горизонт, <0 вниз)
const GIMBAL_MIN := deg_to_rad(-90.0)
const GIMBAL_MAX := deg_to_rad(30.0)
const GIMBAL_RATE := 1.0
const CAM_MIN_HEIGHT := 0.12   # минимальная высота объектива над землёй, м

# Нормализованные входы [-1..1]
var in_throttle := 0.0   # левый стик вверх/вниз
var in_yaw := 0.0        # левый стик вправо/влево
var in_pitch := 0.0      # правый стик вперёд/назад
var in_roll := 0.0       # правый стик вправо/влево

var _props: Array[Node3D] = []
var _prop_angle := 0.0


func _ready() -> void:
	home_position = position
	_build_model()
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = COLLIDER_RADIUS
	cs.shape = sp
	add_child(cs)


func _m(key: String) -> float:
	return float(MODES[mode][key])


func mode_name() -> String:
	return MODES[mode]["name"]


func cycle_mode() -> void:
	mode = (mode + 1) % MODES.size()


## Видео приходит с опозданием: картинка отражает положение камеры video_delay секунд назад.
## Телеметрия на экране при этом остаётся актуальной.
func _process(delta: float) -> void:
	if gimbal == null or fpv_camera == null:
		return
	_clock += delta
	_update_body_visibility()
	video_delay = 0.08 + clampf(distance_from_home() / 500.0, 0.0, 1.0) * 0.12 + 0.01 * sin(_clock * 3.0)
	var ref := gimbal.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -0.045))
	# На земле подвес висит ниже плоскости земли (центр корпуса на y=0) — камера оказывалась под полом
	ref.origin.y = maxf(ref.origin.y, CAM_MIN_HEIGHT)
	if not _hist.is_empty() and ref.origin.distance_to((_hist[_hist.size() - 1][1] as Transform3D).origin) > 20.0:
		_hist.clear()   # телепорт (сброс, начало задания): задержку не показываем
	_hist.append([_clock, ref])
	var want := _clock - (video_delay if delay_enabled else 0.0)
	while _hist.size() > 2 and float(_hist[1][0]) <= want:
		_hist.pop_front()
	var a: Array = _hist[0]
	if _hist.size() == 1:
		fpv_camera.global_transform = a[1]
		return
	var b: Array = _hist[1]
	var span := maxf(float(b[0]) - float(a[0]), 0.0001)
	var t := clampf((want - float(a[0])) / span, 0.0, 1.0)
	fpv_camera.global_transform = (a[1] as Transform3D).interpolate_with(b[1] as Transform3D, t)


## Картинка с задержкой снята из прошлой точки, а корпус нарисован в текущей, поэтому в кадр
## попадал бы сам дрон. В виде от FPV-камеры меши только отбрасывают тень, но не рисуются.
func _update_body_visibility() -> void:
	var in_fpv := fpv_camera.current
	if in_fpv == _body_hidden:
		return
	_body_hidden = in_fpv
	var mode_ := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if in_fpv \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for list in _model.parts.values():
		for mi in list:
			(mi as MeshInstance3D).cast_shadow = mode_


func _crash() -> void:
	crashed = true
	armed = false


func toggle_rth() -> void:
	if crashed or not armed or motor_failed or position.y < 1.0:
		return
	rth = not rth
	rth_phase = 0


func toggle_arm() -> void:
	if crashed:
		return  # после аварии нужен сброс
	if armed:
		if position.y > 0.05:
			return  # выключить моторы в воздухе нельзя
		armed = false
	else:
		if battery > 5.0:
			armed = true


func reset() -> void:
	position = home_position
	velocity = Vector3.ZERO
	yaw = 0.0
	yaw_rate = 0.0
	pitch = 0.0
	roll = 0.0
	armed = false
	crashed = false
	rth = false
	rth_phase = 0
	motor_failed = false
	battery = 100.0
	gimbal_tilt = 0.0


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func distance_from_home() -> float:
	return Vector2(position.x - home_position.x, position.z - home_position.z).length()


func _physics_process(delta: float) -> void:
	_read_inputs()

	# Батарея разряжена -> принудительное снижение
	if armed and battery <= 0.0:
		in_throttle = -0.5
		in_pitch = 0.0
		in_roll = 0.0
		in_yaw = 0.0

	var rth_on := rth and armed and not crashed
	if rth_on:
		in_throttle = 0.0
		in_yaw = 0.0
		var dv := _rth_desired()
		var hdg := Basis(Vector3.UP, yaw)
		in_pitch = clampf(dv.dot(hdg * Vector3.FORWARD) / RTH_SPEED, -1.0, 1.0) * 0.5
		in_roll = clampf(dv.dot(hdg * Vector3.RIGHT) / RTH_SPEED, -1.0, 1.0) * 0.5

	var thr := in_throttle if armed else 0.0
	var on_ground := position.y <= 0.001
	var flying := armed and not (on_ground and thr < 0.1)

	# Рыскание: кривая expo + плавное нарастание скорости вращения
	var ys := in_yaw if flying else 0.0
	ys = signf(ys) * lerpf(absf(ys), pow(absf(ys), 3.0), YAW_EXPO)
	yaw_rate = move_toward(yaw_rate, ys * deg_to_rad(_m("yaw")), YAW_ACCEL * delta)
	yaw -= yaw_rate * delta
	if motor_failed and flying:
		yaw -= deg_to_rad(55.0) * fail_spin * delta   # раскрутка из-за отказа мотора

	var max_tilt := deg_to_rad(_m("tilt")) * (0.5 if motor_failed else 1.0)
	var target_pitch := in_pitch * max_tilt if flying else 0.0
	var target_roll := in_roll * max_tilt if flying else 0.0
	var k := clampf(_m("att") * delta, 0.0, 1.0)
	pitch = lerpf(pitch, target_pitch, k)
	roll = lerpf(roll, target_roll, k)

	if crashed:
		# Авария: моторы выключены, дрон падает
		velocity.x = move_toward(velocity.x, 0.0, 6.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 6.0 * delta)
		velocity.y -= GRAVITY * delta
	elif rth_on:
		var dv2 := _rth_desired()
		velocity.x = move_toward(velocity.x, dv2.x, 5.0 * delta)
		velocity.z = move_toward(velocity.z, dv2.z, 5.0 * delta)
		velocity.y = move_toward(velocity.y, dv2.y, VERTICAL_ACCEL * delta)
		battery = maxf(0.0, battery - (100.0 / BATTERY_FULL_SECONDS) * (1.0 + horizontal_speed() / 15.0) * env_drain * delta)
		if rth_phase == 2 and position.y <= 0.06:
			armed = false
			rth = false
	elif flying:
		var heading := Basis(Vector3.UP, yaw)
		var fwd := heading * Vector3.FORWARD
		var rgt := heading * Vector3.RIGHT
		var accel := fwd * GRAVITY * tan(pitch) + rgt * GRAVITY * tan(roll)
		var bias := fail_bias if motor_failed else Vector3.ZERO
		velocity.x += (accel.x + wind.x * WIND_FORCE + bias.x) * delta
		velocity.z += (accel.z + wind.z * WIND_FORCE + bias.z) * delta

		# Сопротивление: сильнее тормозит, когда правый стик отпущен
		var sticks := absf(in_pitch) + absf(in_roll)
		var drag := 0.5 if sticks > 0.05 else 1.6
		var damp := maxf(0.0, 1.0 - drag * delta)
		velocity.x *= damp
		velocity.z *= damp
		# Предел скорости режима
		var hv := Vector2(velocity.x, velocity.z)
		var vmax := _m("speed")
		if hv.length() > vmax:
			hv = hv.normalized() * vmax
			velocity.x = hv.x
			velocity.z = hv.y

		var target_vy := in_throttle * (_m("climb") if in_throttle > 0.0 else _m("descent"))
		var vy_accel := VERTICAL_ACCEL
		if motor_failed:
			# Тяги не хватает: без газа дрон падает, газ вверх лишь смягчает снижение
			target_vy = -5.2 + (in_throttle + 1.0) * 1.6
			vy_accel = 4.0
		velocity.y = move_toward(velocity.y, target_vy, vy_accel * delta)

		battery = maxf(0.0, battery - (100.0 / BATTERY_FULL_SECONDS) * (1.0 + horizontal_speed() / 15.0) * _m("drain") * env_drain * delta)
	else:
		velocity = velocity.move_toward(Vector3.ZERO, 20.0 * delta)

	var hit := move_and_collide(velocity * delta)
	if hit != null:
		var n := hit.get_normal()
		if not crashed and absf(velocity.dot(n)) > CRASH_SPEED:
			_crash()
			velocity = velocity.bounce(n) * 0.2
		else:
			velocity = velocity.slide(n)

	if position.y < 0.0:
		position.y = 0.0
		if velocity.y < 0.0:
			if velocity.y < -HARD_LANDING and not crashed:
				_crash()   # жёсткое касание земли
			velocity.y = 0.0

	basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch) * Basis(Vector3(0, 0, 1), -roll)

	_update_gimbal(delta)

	# Вращение пропеллеров
	var spin := 70.0 if armed else 0.0
	_prop_angle += spin * delta
	for i in _props.size():
		if motor_failed and i == 0:
			continue   # отказавший мотор не вращается
		_props[i].rotation.y = _prop_angle if i % 2 == 0 else -_prop_angle


func _rth_desired() -> Vector3:
	var to := Vector3(home_position.x - position.x, 0.0, home_position.z - position.z)
	var dist := to.length()
	var dir := to.normalized() if dist > 0.01 else Vector3.ZERO
	match rth_phase:
		0:
			if position.y >= RTH_ALT - 0.5:
				rth_phase = 1
			return Vector3(0.0, 4.0, 0.0)
		1:
			if dist < 2.0:
				rth_phase = 2
			var sp := minf(RTH_SPEED, dist * 0.7 + 1.0)
			var vy := clampf(RTH_ALT - position.y, -2.0, 2.0)
			return dir * sp + Vector3(0.0, vy, 0.0)
		_:
			var vy2 := -2.0 if position.y > 3.0 else -0.9
			return dir * minf(3.0, dist * 0.8) + Vector3(0.0, vy2, 0.0)


func _update_gimbal(delta: float) -> void:
	var dir := 0.0
	if input_enabled:
		if Input.is_physical_key_pressed(KEY_E): dir += 1.0
		if Input.is_physical_key_pressed(KEY_Q): dir -= 1.0
		var pads := Input.get_connected_joypads()
		if pads.size() > 0:
			if Input.is_joy_button_pressed(pads[0], JOY_BUTTON_DPAD_UP): dir += 1.0
			if Input.is_joy_button_pressed(pads[0], JOY_BUTTON_DPAD_DOWN): dir -= 1.0
	gimbal_tilt = clampf(gimbal_tilt + dir * GIMBAL_RATE * delta, GIMBAL_MIN, GIMBAL_MAX)
	if stabilized:
		# Подвес гасит крен и тангаж корпуса: держим только курс дрона и заданный наклон
		var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, gimbal_tilt)
		gimbal.global_transform = Transform3D(b, gimbal.global_position)
	else:
		gimbal.transform = Transform3D(Basis(Vector3.RIGHT, gimbal_tilt), gimbal.position)


# ---------------------------------------------------------------- ввод

func _stick(x: float, y: float) -> Vector2:
	var v := Vector2(x, y)
	var mag := v.length()
	if mag < DEADZONE:
		return Vector2.ZERO
	return v.normalized() * minf((mag - DEADZONE) / (1.0 - DEADZONE), 1.0)


func _key(code: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(code) else 0.0


func _read_inputs() -> void:
	var left := Vector2.ZERO
	var right := Vector2.ZERO

	var pads := Input.get_connected_joypads()
	gamepad_connected = pads.size() > 0
	if gamepad_connected:
		var id: int = pads[0]
		left = _stick(Input.get_joy_axis(id, JOY_AXIS_LEFT_X), Input.get_joy_axis(id, JOY_AXIS_LEFT_Y))
		right = _stick(Input.get_joy_axis(id, JOY_AXIS_RIGHT_X), Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y))

	# Клавиатура как запасной вариант
	var kb_left := Vector2(_key(KEY_D) - _key(KEY_A), _key(KEY_S) - _key(KEY_W))
	var kb_right := Vector2(_key(KEY_RIGHT) - _key(KEY_LEFT), _key(KEY_DOWN) - _key(KEY_UP))
	left = (left + kb_left).limit_length(1.0)
	right = (right + kb_right).limit_length(1.0)

	# Режим 2: левый стик — газ/рыскание, правый — тангаж/крен
	in_yaw = left.x
	in_throttle = -left.y
	in_roll = right.x
	in_pitch = -right.y
	if not input_enabled:
		in_yaw = 0.0
		in_throttle = 0.0
		in_roll = 0.0
		in_pitch = 0.0


# ---------------------------------------------------------------- модель

func _build_model() -> void:
	var model := DroneModel.new().build(self, false)
	_model = model
	_props = model.props
	fpv_camera = model.fpv
	gimbal = model.gimbal
	fpv_camera.top_level = true   # положение задаётся с задержкой в _process
