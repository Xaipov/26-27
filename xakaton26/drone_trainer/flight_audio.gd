class_name FlightAudio
extends Node
## Процедурный звук эмулятора (без аудиофайлов и без голосовых подсказок):
## шум четырёх моторов, ветер, шум дождя, сигнал низкого заряда и удар при аварии.

const RATE := 22050.0
const DETUNE := [0.99, 1.0, 1.012, 1.025]

var drone: Drone
var scene: FlightScene
var enabled := true

var _player: AudioStreamPlayer
var _pb: AudioStreamGeneratorPlayback
var _ph := [0.0, 0.0, 0.0, 0.0]
var _motor_lp := 0.0
var _wind_a := 0.0
var _wind_b := 0.0
var _rain_lp := 0.0

var _freq := 90.0
var _motor_vol := 0.0
var _wind_vol := 0.0
var _rain_vol := 0.0

var _beep_clock := 0.0
var _beep_left := 0.0
var _beep_ph := 0.0
var _crash_env := 0.0
var _was_crashed := false
var _wobble := 0.0


func setup(s: FlightScene) -> void:
	scene = s
	drone = s.drone
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.12
	_player = AudioStreamPlayer.new()
	_player.stream = gen
	_player.volume_db = -4.0
	add_child(_player)
	_player.play()
	_pb = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func toggle() -> void:
	enabled = not enabled
	_player.volume_db = -4.0 if enabled else -80.0


func _process(delta: float) -> void:
	if _pb == null:
		return

	# Целевые значения громкости и частоты
	var armed := drone.armed and not drone.crashed
	var vy := absf(drone.velocity.y)
	var hs := drone.horizontal_speed()
	var effort := clampf(0.3 + 0.12 * vy + 0.04 * hs + 0.5 * (absf(drone.pitch) + absf(drone.roll)), 0.0, 1.0)
	var target_freq := 90.0 + 330.0 * effort
	var target_motor := (0.25 + 0.35 * effort) if armed else 0.0
	var air := drone.wind.length() + hs * 0.7
	var target_wind := clampf(air / 18.0, 0.0, 1.0) * 0.35
	var target_rain := scene.weather.rain * 0.25

	var k := 1.0 - exp(-6.0 * delta)
	_freq = lerpf(_freq, target_freq, k)
	_motor_vol = lerpf(_motor_vol, target_motor, 1.0 - exp(-4.0 * delta))
	_wind_vol = lerpf(_wind_vol, target_wind, 1.0 - exp(-2.0 * delta))
	_rain_vol = lerpf(_rain_vol, target_rain, 1.0 - exp(-2.0 * delta))

	# Авария: короткий удар
	if drone.crashed and not _was_crashed:
		_crash_env = 1.0
	_was_crashed = drone.crashed

	# Низкий заряд: короткие сигналы, чаще при критическом
	var beeping := drone.armed and not drone.crashed and drone.battery < 20.0
	if beeping:
		_beep_clock += delta
		var period := 1.5 if drone.battery > 10.0 else 0.6
		if _beep_clock >= period:
			_beep_clock = 0.0
			_beep_left = 0.12
	else:
		_beep_clock = 0.0

	var failed := drone.motor_failed
	var n := _pb.get_frames_available()
	for i in n:
		var m := 0.0
		for j in 4:
			var f: float = _freq * DETUNE[j]
			if failed and j == 0:
				_wobble += 1.0 / RATE
				f *= 0.6 + 0.15 * sin(_wobble * 25.0)   # отказавший мотор «захлёбывается»
			_ph[j] = fmod(_ph[j] + f / RATE, 1.0)
			m += _ph[j] * 2.0 - 1.0
		m *= 0.25
		_motor_lp += 0.3 * (m - _motor_lp)
		var noise := randf() * 2.0 - 1.0
		var motor := (_motor_lp + noise * 0.05) * _motor_vol

		_wind_a += 0.05 * (noise - _wind_a)
		_wind_b += 0.05 * (_wind_a - _wind_b)
		var wind := _wind_b * 3.0 * _wind_vol

		_rain_lp += 0.2 * (noise - _rain_lp)
		var rain := (noise - _rain_lp) * _rain_vol * 0.3

		var s := motor + wind + rain

		if _beep_left > 0.0:
			_beep_ph += TAU * 1000.0 / RATE
			s += sin(_beep_ph) * 0.15
			_beep_left -= 1.0 / RATE
		if _crash_env > 0.001:
			s += noise * _crash_env * 0.6
			_crash_env *= 0.9997

		s = clampf(s, -0.9, 0.9)
		_pb.push_frame(Vector2(s, s))
