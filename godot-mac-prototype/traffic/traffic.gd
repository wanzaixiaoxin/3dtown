# ref: GF5 | 全量车流：64 辆 8 车型、方格路网、信号灯、转弯、跟车、夜间车灯
# 引擎: Godot 4.7.2-stable
# 车身按颜色分 4 组 MultiMesh + 车灯 1 组 + 信号灯 3 组；每帧只改 instance transform
extends Node3D

@onready var _body_cold: MultiMeshInstance3D = $BodyCold
@onready var _body_warm: MultiMeshInstance3D = $BodyWarm
@onready var _body_commercial: MultiMeshInstance3D = $BodyCommercial
@onready var _body_special: MultiMeshInstance3D = $BodySpecial
@onready var _headlights: MultiMeshInstance3D = $Headlights
@onready var _windows: MultiMeshInstance3D = $Windows
@onready var _wheels: MultiMeshInstance3D = $Wheels
@onready var _signal_poles: MultiMeshInstance3D = $SignalPoles
@onready var _signal_red: MultiMeshInstance3D = $SignalRed
@onready var _signal_green: MultiMeshInstance3D = $SignalGreen

const LANE_CENTERS = [1.8, 5.0]
const HIDDEN: float = 0.0001
const MAX_DELTA: float = 0.05
const GROUP_COUNT: int = 4

# 冷色 / 暖色 / 商用 / 特殊（出租、警务）
const GROUP_COLORS: Array = [
	Color(0.26, 0.40, 0.56, 1.0),
	Color(0.64, 0.34, 0.22, 1.0),
	Color(0.52, 0.55, 0.57, 1.0),
	Color(0.86, 0.72, 0.24, 1.0),
]

var _roads: Array[float] = []
var _vehicles: Array[Dictionary] = []
var _group_mm: Array[MultiMesh] = []
var _counts: Array[int] = [0, 0, 0, 0]
var _lamp_mm: MultiMesh = null
var _lamp_mat: StandardMaterial3D = null
var _window_mm: MultiMesh = null
var _wheel_mm: MultiMesh = null
var _pole_mm: MultiMesh = null
var _red_mm: MultiMesh = null
var _green_mm: MultiMesh = null
var _signals: Array[Dictionary] = []
var _time: float = 0.0
var _night_target: float = 0.0
var _night_amount: float = 0.0
var _allowed: int = Config.VEHICLE_COUNT


func _ready() -> void:
	_night_target = 1.0 if GameState.current_time == "night" else 0.0
	_night_amount = _night_target
	_allowed = int(round(float(Config.VEHICLE_COUNT) * (1.0 - 0.65 * _night_amount)))

	# 路网取 Config.ROAD_LINES 的内圈线；±240 为城市边界不做通行线。
	# 0.0 线必须排除：x=0 是古镇步行街廊道、z=0 穿过中心广场，
	# 旧实现让车辆沿这两条线行驶，公交车直接开进步行街（街景里的浅蓝大方块）。
	_roads = []
	for line in Config.ROAD_LINES:
		if absf(float(line)) <= 200.0 and absf(float(line)) > 0.01:
			_roads.append(float(line))

	GameState.time_changed.connect(_on_time_changed)
	_build_vehicles()
	_build_signals()
	_apply_lamp_energy()
	_render()
	_update_signals()


func _on_time_changed(_preset: String) -> void:
	_night_target = 1.0 if GameState.current_time == "night" else 0.0


func _group_of(type_index: int) -> int:
	var kind: String = str(Config.VEHICLE_TYPES[type_index]["kind"])
	if kind == "van" or kind == "bus" or kind == "truck":
		return 2
	if kind == "taxi" or kind == "police":
		return 3
	return type_index % 2  # sedan / hatch / suv 交替冷暖色


func _make_body_material(color: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.45
	mat.metallic = 0.26
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _make_lamp_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.92, 0.74, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.82, 0.46, 1.0)
	mat.emission_energy_multiplier = 3.0
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _make_signal_material(color: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.4
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _new_multimesh(mesh: Mesh, count: int) -> MultiMesh:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	return mm


func _build_vehicles() -> void:
	# 按 weight 装袋分配车型，保证 64 辆的车型比例与配置一致
	var bag: Array[int] = []
	for ti in range(Config.VEHICLE_TYPES.size()):
		var spec: Dictionary = Config.VEHICLE_TYPES[ti]
		for _k in range(int(spec["weight"])):
			bag.append(ti)

	var type_indices: Array[int] = []
	_counts = [0, 0, 0, 0]
	for i in range(Config.VEHICLE_COUNT):
		# 等距采样整个权重袋，保证 8 种车型（含低频特种车）都按 weight 出现
		var ti: int = bag[int(float(i) * float(bag.size()) / float(Config.VEHICLE_COUNT))]
		type_indices.append(ti)
		_counts[_group_of(ti)] += 1

	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE

	var nodes: Array[MultiMeshInstance3D] = [
		_body_cold, _body_warm, _body_commercial, _body_special,
	]
	_group_mm = []
	for g in range(GROUP_COUNT):
		var mm: MultiMesh = _new_multimesh(box, _counts[g])
		nodes[g].multimesh = mm
		nodes[g].material_override = _make_body_material(GROUP_COLORS[g])
		_group_mm.append(mm)

	_lamp_mm = _new_multimesh(box, Config.VEHICLE_COUNT * 2)
	_headlights.multimesh = _lamp_mm
	_lamp_mat = _make_lamp_material()
	_headlights.material_override = _lamp_mat

	# 车窗（深色玻璃）与车轮（黑胶）：每车 1 窗 + 4 轮
	_window_mm = _new_multimesh(box, Config.VEHICLE_COUNT)
	_windows.multimesh = _window_mm
	var win_mat: StandardMaterial3D = StandardMaterial3D.new()
	win_mat.albedo_color = Color(0.10, 0.16, 0.22, 1.0)
	win_mat.metallic = 0.35
	win_mat.roughness = 0.18
	win_mat.vertex_color_use_as_albedo = true
	win_mat.vertex_color_is_srgb = true
	_windows.material_override = win_mat
	_wheel_mm = _new_multimesh(box, Config.VEHICLE_COUNT * 4)
	_wheels.multimesh = _wheel_mm
	var wheel_mat: StandardMaterial3D = StandardMaterial3D.new()
	wheel_mat.albedo_color = Color(0.06, 0.06, 0.07, 1.0)
	wheel_mat.roughness = 0.92
	wheel_mat.vertex_color_use_as_albedo = true
	wheel_mat.vertex_color_is_srgb = true
	_wheels.material_override = wheel_mat

	var cursor: Array[int] = [0, 0, 0, 0]
	_vehicles = []
	for i in range(Config.VEHICLE_COUNT):
		var ti: int = type_indices[i]
		var group: int = _group_of(ti)
		var local: int = cursor[group]
		cursor[group] += 1
		var axis: String = "x" if i % 2 == 1 else "z"
		var road: float = _roads[(i >> 1) % _roads.size()]
		var dir: int = 1 if (i % 4) < 2 else -1
		var lane: int = (i >> 2) % 2
		var spec: Dictionary = Config.VEHICLE_TYPES[ti]
		var speed: float = Config.TRAFFIC_SPEED * (0.82 + float(i % 5) * 0.06)
		if ti == 4 or ti == 5:  # bus / truck 慢车
			speed *= 0.78
		_vehicles.append({
			"type": ti,
			"group": group,
			"local": local,
			"lamp": i,
			"axis": axis,
			"road": road,
			"dir": dir,
			"lane": lane,
			"p": -220.0 + float(i % 16) * 28.0,
			"speed": 2.0 + float(i % 4),
			"target": speed,
			"size": spec["size"],
			"turn": null,
			"rx": 0.0,
			"rz": 0.0,
			"ryaw": 0.0,
		})


func _build_signals() -> void:
	for v in _roads:
		for h in _roads:
			_signals.append({"x": v + 8.5, "z": h + 8.5, "axis": "z"})
			_signals.append({"x": v - 8.5, "z": h - 8.5, "axis": "x"})

	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	_pole_mm = _new_multimesh(box, _signals.size() * 2)
	_signal_poles.multimesh = _pole_mm
	var pole_mat: StandardMaterial3D = StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.20, 0.23, 0.23, 1.0)
	pole_mat.roughness = 0.8
	pole_mat.vertex_color_use_as_albedo = true
	pole_mat.vertex_color_is_srgb = true
	_signal_poles.material_override = pole_mat

	for i in range(_signals.size()):
		var s: Dictionary = _signals[i]
		_write(_pole_mm, i * 2, Vector3(float(s["x"]), 1.5, float(s["z"])), Vector3(0.12, 3.0, 0.12), 0.0)
		_write(_pole_mm, i * 2 + 1, Vector3(float(s["x"]), 2.9, float(s["z"])), Vector3(0.65, 0.95, 0.25), 0.0)

	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.2
	sphere.height = 0.4
	sphere.radial_segments = 8
	sphere.rings = 6
	_red_mm = _new_multimesh(sphere, _signals.size())
	_signal_red.multimesh = _red_mm
	_signal_red.material_override = _make_signal_material(Color(1.0, 0.22, 0.16, 1.0))
	_green_mm = _new_multimesh(sphere, _signals.size())
	_signal_green.multimesh = _green_mm
	_signal_green.material_override = _make_signal_material(Color(0.32, 0.94, 0.44, 1.0))


func _write(mm: MultiMesh, index: int, pos: Vector3, scale: Vector3, yaw: float) -> void:
	var basis: Basis = Basis(Vector3.UP, yaw).scaled(scale)
	mm.set_instance_transform(index, Transform3D(basis, pos))


func _hide(mm: MultiMesh, index: int) -> void:
	mm.set_instance_transform(index, Transform3D(
		Basis().scaled(Vector3(HIDDEN, HIDDEN, HIDDEN)),
		Vector3(0.0, -1000.0, 0.0),
	))


func _base_pose(v: Dictionary) -> Dictionary:
	var lane: float = float(LANE_CENTERS[int(v["lane"])]) * float(v["dir"])
	var x: float = 0.0
	var z: float = 0.0
	var yaw: float = 0.0
	if str(v["axis"]) == "x":
		x = float(v["p"])
		z = float(v["road"]) + lane
		yaw = PI * 0.5 if int(v["dir"]) > 0 else -PI * 0.5
	else:
		x = float(v["road"]) - lane
		z = float(v["p"])
		yaw = 0.0 if int(v["dir"]) > 0 else PI
	return {"x": x, "z": z, "yaw": yaw}


func _next_intersection(v: Dictionary) -> Dictionary:
	var best: float = 1.0e9
	var cross: float = 0.0
	for line in _roads:
		var d: float = (float(line) - float(v["p"])) * float(v["dir"])
		if d > 0.5 and d < best:
			best = d
			cross = float(line)
	return {"distance": best, "cross": cross}


func _axis_green(axis: String) -> bool:
	var phase: float = fposmod(_time, Config.TRAFFIC_LIGHT_CYCLE)
	if axis == "z":
		return phase < Config.TRAFFIC_LIGHT_CYCLE * 0.4375
	return phase >= Config.TRAFFIC_LIGHT_CYCLE * 0.5 and phase < Config.TRAFFIC_LIGHT_CYCLE * 0.9375


func _begin_turn(v: Dictionary, cross: float) -> void:
	var from: Dictionary = _base_pose(v)
	var new_axis: String = "x" if str(v["axis"]) == "z" else "z"
	var new_dir: int = 1 if randf() < 0.5 else -1
	var old_axis: String = str(v["axis"])
	var old_road: float = float(v["road"])
	var old_p: float = float(v["p"])
	var old_dir: int = int(v["dir"])

	v["axis"] = new_axis
	v["road"] = cross
	v["p"] = old_road + float(new_dir) * 10.0
	v["dir"] = new_dir
	var to: Dictionary = _base_pose(v)
	v["axis"] = old_axis
	v["road"] = old_road
	v["p"] = old_p
	v["dir"] = old_dir

	var delta: float = fposmod(float(to["yaw"]) - float(from["yaw"]) + PI, TAU) - PI
	v["turn"] = {
		"t": 0.0,
		"from": from,
		"to": to,
		"start_yaw": float(from["yaw"]),
		"delta": delta,
		"axis": new_axis,
		"road": cross,
		"p": old_road + float(new_dir) * 10.0,
		"dir": new_dir,
	}
	v["rx"] = float(from["x"])
	v["rz"] = float(from["z"])
	v["ryaw"] = float(from["yaw"])


func _advance_turn(v: Dictionary, dt: float) -> void:
	var turn: Dictionary = v["turn"]
	turn["t"] = float(turn["t"]) + dt / 0.9
	var k: float = clampf(float(turn["t"]), 0.0, 1.0)
	var s: float = k * k * (3.0 - 2.0 * k)
	if k >= 1.0:
		v["axis"] = turn["axis"]
		v["road"] = turn["road"]
		v["p"] = turn["p"]
		v["dir"] = turn["dir"]
		v["turn"] = null
		v["speed"] = maxf(2.5, float(v["speed"]) * 0.7)
		return
	var from: Dictionary = turn["from"]
	var to: Dictionary = turn["to"]
	v["rx"] = lerpf(float(from["x"]), float(to["x"]), s)
	v["rz"] = lerpf(float(from["z"]), float(to["z"]), s)
	v["ryaw"] = float(turn["start_yaw"]) + float(turn["delta"]) * s


func _update_vehicles(dt: float) -> void:
	for i in range(_vehicles.size()):
		if i >= _allowed:  # 夜间休眠车辆保留状态，不更新也不渲染
			continue
		var v: Dictionary = _vehicles[i]
		if v["turn"] != null:
			_advance_turn(v, dt)
			continue

		var target: float = float(v["target"])
		var nxt: Dictionary = _next_intersection(v)
		var stop_dist: float = 10.5 + float(v["size"].z) * 0.5

		# 红灯：路口前减速停车
		if float(nxt["distance"]) < stop_dist + 4.0 and not _axis_green(str(v["axis"])):
			if float(nxt["distance"]) <= stop_dist:
				target = 0.0
			else:
				target = minf(target, maxf(0.0, (float(nxt["distance"]) - stop_dist) * 1.4))

		# 跟车：同车道前后车间距至少 8m
		for j in range(_vehicles.size()):
			if j == i or j >= _allowed:
				continue
			var other: Dictionary = _vehicles[j]
			if other["turn"] != null or other["axis"] != v["axis"] or other["road"] != v["road"] \
				or other["dir"] != v["dir"] or other["lane"] != v["lane"]:
				continue
			var gap: float = (float(other["p"]) - float(v["p"])) * float(v["dir"])
			if gap > 0.0 and gap < 8.0:
				target = minf(target, maxf(0.0, (gap - 6.2) * 1.6))

		v["speed"] = float(v["speed"]) + (target - float(v["speed"])) * minf(1.0, dt * 3.0)
		v["p"] = float(v["p"]) + float(v["speed"]) * float(v["dir"]) * dt

		# 绿灯直行到路口按概率转弯，中心十字路口不转
		if float(nxt["distance"]) < 0.5 and float(nxt["cross"]) != 0.0 \
			and _axis_green(str(v["axis"])) and randf() < Config.TRAFFIC_TURN_PROB:
			_begin_turn(v, float(nxt["cross"]))

		# 出城折返，保持路上车辆总数恒定
		if absf(float(v["p"])) > 236.0:
			v["p"] = signf(float(v["p"])) * 234.0
			v["dir"] = -int(v["dir"])
			v["speed"] = 1.5


func _apply_lamp_energy() -> void:
	if _lamp_mat != null:
		_lamp_mat.emission_energy_multiplier = 2.0 + _night_amount * 6.0


func _render() -> void:
	for i in range(_vehicles.size()):
		var v: Dictionary = _vehicles[i]
		var mm: MultiMesh = _group_mm[int(v["group"])]
		var local: int = int(v["local"])
		var lamp: int = int(v["lamp"])
		if i >= _allowed:
			_hide(mm, local)
			_hide(_lamp_mm, lamp * 2)
			_hide(_lamp_mm, lamp * 2 + 1)
			_hide(_window_mm, i)
			for wk in range(4):
				_hide(_wheel_mm, i * 4 + wk)
			continue

		var pose: Dictionary
		if v["turn"] != null:
			pose = {"x": v["rx"], "z": v["rz"], "yaw": v["ryaw"]}
		else:
			pose = _base_pose(v)
		var size: Vector3 = v["size"]
		var yaw: float = float(pose["yaw"])
		var x: float = float(pose["x"])
		var z: float = float(pose["z"])

		_write(mm, local, Vector3(x, size.y * 0.5 + 0.16, z), size, yaw)

		# 车窗：车顶稍低、略窄的深色块；车轮：四角黑色小块
		var car_y: float = size.y * 0.5 + 0.16
		_write(_window_mm, i,
			Vector3(x, car_y + size.y * 0.18, z),
			Vector3(size.x * 0.86, size.y * 0.42, size.z * 0.54), yaw)
		var forward: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
		var right: Vector3 = Vector3(cos(yaw), 0.0, -sin(yaw))
		for wk in range(4):
			var fs: float = 1.0 if wk < 2 else -1.0
			var ss: float = 1.0 if wk % 2 == 0 else -1.0
			var wp: Vector3 = Vector3(x, car_y - size.y * 0.42, z) \
				+ forward * (size.z * 0.32 * fs) + right * (size.x * 0.46 * ss)
			_write(_wheel_mm, i * 4 + wk, wp,
				Vector3(size.x * 0.16, size.y * 0.30, size.z * 0.16), yaw)

		var lamp_y: float = 0.58 + size.y * 0.2
		for k in range(2):
			var side: float = -1.0 if k == 0 else 1.0
			var hp: Vector3 = Vector3(x, lamp_y, z) + forward * (size.z * 0.5 + 0.05) + right * (side * size.x * 0.32)
			_write(_lamp_mm, lamp * 2 + k, hp, Vector3(0.22, 0.14, 0.10), yaw)


func _update_signals() -> void:
	for i in range(_signals.size()):
		var s: Dictionary = _signals[i]
		var green: bool = _axis_green(str(s["axis"]))
		var red_scale: float = HIDDEN if green else 1.0
		var green_scale: float = 1.0 if green else HIDDEN
		_write(_red_mm, i, Vector3(float(s["x"]), 3.08, float(s["z"])), Vector3(red_scale, red_scale, red_scale), 0.0)
		_write(_green_mm, i, Vector3(float(s["x"]), 2.62, float(s["z"])), Vector3(green_scale, green_scale, green_scale), 0.0)


func _process(delta: float) -> void:
	var dt: float = minf(delta, MAX_DELTA)
	_time += dt
	_night_amount += (_night_target - _night_amount) * minf(1.0, dt * 2.5)
	var ratio: float = 1.0 - _night_amount * (1.0 - Config.TRAFFIC_NIGHT_RATIO)
	_allowed = clampi(int(round(float(Config.VEHICLE_COUNT) * ratio)), 0, Config.VEHICLE_COUNT)
	_apply_lamp_energy()
	_update_vehicles(dt)
	_render()
	_update_signals()
