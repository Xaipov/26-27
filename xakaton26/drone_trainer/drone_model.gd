class_name DroneModel
extends RefCounted
## Процедурная модель дрона из примитивов. Позже заменяется на .glb:
## достаточно сохранить те же идентификаторы узлов (см. PartsData.ORDER).

var parts := {}      # id -> Array[MeshInstance3D]
var bodies := {}     # id -> Array[StaticBody3D] (только если pickable)
var props: Array[Node3D] = []
var fpv: Camera3D
var gimbal: Node3D   # подвес: стабилизируется независимо от корпуса
var shell_mat: StandardMaterial3D

var _root: Node3D
var _pickable := false


func build(root: Node3D, pickable: bool, remote_parent: Node3D = null, with_fpv: bool = true) -> DroneModel:
	_root = root
	_pickable = pickable

	shell_mat = _mat(Color(0.62, 0.639, 0.678, 0.0), 0.1, 0.5)
	var arm_mat := _mat(Color(0.502, 0.522, 0.549, 0.0), 0.1, 0.5)
	var dark_mat := _mat(Color(0.161, 0.161, 0.18, 0.0), 0.1, 0.5)
	var lens_mat := _mat(Color(0.102, 0.2, 0.4, 0.0), 0.8, 0.1)
	var front_blade := _mat(Color(0.902, 0.2, 0.149, 0.0))
	var rear_blade := _mat(Color(0.149, 0.149, 0.169, 0.0))
	var sensor_mat := _mat(Color(0.102, 0.251, 0.502, 0.0), 0.6, 0.2)

	# Корпус
	_add("body", _box(Vector3(0.12, 0.06, 0.24)), Vector3.ZERO, shell_mat)

	# Лучи, моторы, пропеллеры
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var motor_pos := Vector3(sx * 0.17, 0.02, sz * 0.13)
			var arm_len := Vector3(motor_pos.x, 0.0, motor_pos.z).length()
			var arm := _add("arms", _box(Vector3(arm_len, 0.015, 0.025)),
				Vector3(motor_pos.x / 2.0, 0.015, motor_pos.z / 2.0), arm_mat)
			arm.rotation.y = atan2(-motor_pos.z, motor_pos.x)

			var motor := CylinderMesh.new()
			motor.top_radius = 0.018
			motor.bottom_radius = 0.018
			motor.height = 0.03
			_add("motors", motor, motor_pos, dark_mat)

			var pivot := Node3D.new()
			pivot.position = motor_pos + Vector3(0, 0.025, 0)
			_root.add_child(pivot)
			var blade_mat := front_blade if sz < 0.0 else rear_blade
			for i in 2:
				var b := _add("props", _box(Vector3(0.20, 0.004, 0.02)), Vector3.ZERO, blade_mat, pivot)
				b.rotation.y = i * PI / 2.0
			props.append(pivot)

	# Подвес: три оси (рыскание, крен, тангаж) + камера
	gimbal = Node3D.new()
	gimbal.position = Vector3(0, -0.045, -0.13)
	_root.add_child(gimbal)
	_add("camera", _cyl(0.014, 0.02), Vector3(0, 0.035, 0), dark_mat, gimbal)          # мотор оси рыскания
	for sx in [-1.0, 1.0]:
		_add("camera", _box(Vector3(0.006, 0.07, 0.012)), Vector3(sx * 0.04, 0.0, 0.0), dark_mat, gimbal)  # скоба
	_add("camera", _box(Vector3(0.09, 0.006, 0.012)), Vector3(0, 0.035, 0), dark_mat, gimbal)              # перемычка
	for sx in [-1.0, 1.0]:
		var mt := _add("camera", _cyl(0.012, 0.012), Vector3(sx * 0.047, 0.0, 0.0), arm_mat, gimbal)     # моторы крена/тангажа
		mt.rotation.z = PI / 2.0
	var ball := SphereMesh.new()
	ball.radius = 0.032
	ball.height = 0.064
	_add("camera", ball, Vector3.ZERO, dark_mat, gimbal)
	var lens_node := _add("camera", _cyl(0.02, 0.02), Vector3(0, 0, -0.03), lens_mat, gimbal)
	lens_node.rotation.x = PI / 2.0

	# Внутренние узлы (видны при прозрачном корпусе)
	_add("battery", _box(Vector3(0.08, 0.035, 0.10)), Vector3(0, 0.0, 0.06), _mat(Color(0.2, 0.6, 0.302, 0.0)))
	_add("gnss", _box(Vector3(0.035, 0.01, 0.035)), Vector3(0, 0.02, -0.03), _mat(Color(0.851, 0.651, 0.2, 0.0), 0.6, 0.3))
	_add("compass", _box(Vector3(0.025, 0.012, 0.025)), Vector3(-0.035, 0.0, -0.07), _mat(Color(0.6, 0.302, 0.8, 0.0)))
	_add("imu", _box(Vector3(0.025, 0.012, 0.025)), Vector3(0.035, 0.0, -0.07), _mat(Color(0.949, 0.502, 0.149, 0.0)))

	# Датчики препятствий (условно по сторонам корпуса)
	for p in [
		Vector3(0, 0.012, -0.12), Vector3(0, 0.012, 0.12),
		Vector3(-0.06, 0.0, 0.02), Vector3(0.06, 0.0, 0.02),
		Vector3(0, 0.03, -0.09), Vector3(0, -0.03, 0.03),
	]:
		var s := SphereMesh.new()
		s.radius = 0.012
		s.height = 0.024
		_add("sensors", s, p, sensor_mat)

	# Порты (USB-C и microSD) на задней стенке
	_add("ports", _box(Vector3(0.03, 0.012, 0.01)), Vector3(0.035, -0.008, 0.121), dark_mat)
	_add("ports", _box(Vector3(0.022, 0.008, 0.01)), Vector3(-0.035, -0.008, 0.121), dark_mat)

	# FPV-камера закреплена на подвесе, поэтому картинка стабилизирована
	if with_fpv:
		fpv = Camera3D.new()
		fpv.position = Vector3(0, 0, -0.045)
		fpv.fov = 80.0
		fpv.near = 0.05
		gimbal.add_child(fpv)

	if remote_parent != null:
		_build_remote(remote_parent)
	return self


func _build_remote(parent: Node3D) -> void:
	var rc_mat := _mat(Color(0.22, 0.22, 0.259, 0.0), 0.1, 0.5)
	var c := Vector3(0.40, -0.03, 0.0)
	_add("rc", _box(Vector3(0.26, 0.03, 0.11)), c, rc_mat, parent)
	for sx in [-1.0, 1.0]:
		var stick := CylinderMesh.new()
		stick.top_radius = 0.009
		stick.bottom_radius = 0.009
		stick.height = 0.02
		_add("rc", stick, c + Vector3(sx * 0.105, 0.025, 0.0), _mat(Color(0.502, 0.502, 0.549, 0.0)), parent)
	var scr := _mat(Color(0.102, 0.349, 0.6, 0.0), 0.1, 0.1)
	scr.emission_enabled = true
	scr.emission = Color(0.051, 0.2, 0.4, 0.0)
	_add("screen", _box(Vector3(0.14, 0.003, 0.09)), c + Vector3(0, 0.0165, 0), scr, parent)


func set_shell_transparent(on: bool) -> void:
	shell_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if on else BaseMaterial3D.TRANSPARENCY_DISABLED
	var col := shell_mat.albedo_color
	col.a = 0.22 if on else 1.0
	shell_mat.albedo_color = col
	# Прозрачный корпус не должен перехватывать клики по внутренним узлам
	for sb in bodies.get("body", []):
		sb.collision_layer = 0 if on else 1


func set_highlight(id: String, overlay: Material) -> void:
	for pid in parts:
		var m: Material = overlay if pid == id else null
		for mi in parts[pid]:
			mi.material_overlay = m


# ------------------------------------------------------------ помощники

func _mat(color: Color, metallic: float = 0.0, rough: float = 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = rough
	return m


func _cyl(radius: float, height: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	return c


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _add(id: String, mesh: Mesh, pos: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	if parent == null:
		parent = _root
	parent.add_child(mi)

	if not parts.has(id):
		parts[id] = []
	parts[id].append(mi)

	if _pickable:
		var sb := StaticBody3D.new()
		sb.set_meta("part_id", id)
		var cs := CollisionShape3D.new()
		cs.shape = mesh.create_convex_shape(true, true)
		sb.add_child(cs)
		mi.add_child(sb)
		if not bodies.has(id):
			bodies[id] = []
		bodies[id].append(sb)
	return mi
