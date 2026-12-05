# ref: GF7 | 昼夜天气系统：时辰预设 / 晴雨 / 星空 / 雨丝 / 路灯光池
# 引擎: Godot 4.7.2-stable（Environment 与 MultiMesh API 经引擎探针核验）
extends Node3D

@onready var world_environment: WorldEnvironment = $WorldEnvironment
@onready var moon: DirectionalLight3D = $Moon
@onready var pools: MultiMeshInstance3D = $Pools
@onready var stars: MultiMeshInstance3D = $Stars
@onready var rain: MultiMeshInstance3D = $Rain

const LAMP_SPACING: float = 20.0
const STAR_COUNT: int = 220
const RAIN_COUNT: int = 340
const RAIN_SPEED: float = 34.0
const FOG_DEPTH_BEGIN: float = 38.0
const FOG_DEPTH_END: float = 250.0

var _env: Environment
var _pool_mat: StandardMaterial3D
var _rain_transforms: Array[Transform3D] = []
var _rain_count: int = 0
var _current_time: String = "night"
var _current_weather: String = "clear"

func _ready() -> void:
	_setup_environment()
	_setup_moon()
	_setup_pools()
	_setup_stars()
	_setup_rain()
	_current_time = GameState.current_time
	_current_weather = GameState.weather
	_apply_time(_current_time)
	GameState.time_changed.connect(_apply_time)
	GameState.weather_changed.connect(_apply_weather)
	GameState.settings_changed.connect(_on_settings_changed)

func _setup_environment() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_enabled = GameState.fog_enabled
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_environment.environment = _env

func _setup_moon() -> void:
	moon.light_color = Color(0.60, 0.70, 0.92, 1.0)
	moon.light_energy = 0.55
	moon.shadow_enabled = false
	moon.rotation_degrees = Vector3(-48.0, -35.0, 0.0)

func _setup_pools() -> void:
	var transforms: Array[Transform3D] = []
	var steps: int = int(Config.AREA_SIZE / LAMP_SPACING)
	for i in range(steps + 1):
		var p: float = -Config.AREA_SIZE * 0.5 + float(i) * LAMP_SPACING
		for side in [-1.0, 1.0]:
			transforms.append(_pool_transform(side * 4.5, p, 0.0))
			transforms.append(_pool_transform(p, side * 4.5, PI * 0.5))
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(1.0, 1.0)
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = plane
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	pools.multimesh = mm
	_pool_mat = _pool_material()
	pools.material_override = _pool_mat

func _pool_transform(x: float, z: float, yaw: float) -> Transform3D:
	var flat: Basis = Basis(Vector3.RIGHT, -PI * 0.5)
	var spin: Basis = Basis(Vector3.UP, yaw)
	return Transform3D(
		spin * flat * Basis.from_scale(Vector3(9.0, 5.0, 1.0)),
		Vector3(x, 0.10, z),
	)

func _pool_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.0, 0.0, 0.0, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.72, 0.38, 1.0)
	mat.emission_energy_multiplier = 0.9
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat

func _setup_stars() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 99173
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = 0.55
	mesh.height = 0.55
	mesh.radial_segments = 4
	mesh.rings = 2
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = STAR_COUNT
	for i in range(STAR_COUNT):
		var yaw: float = rng.randf_range(0.0, TAU)
		var pitch: float = rng.randf_range(0.10, 1.25)
		var radius: float = rng.randf_range(200.0, 300.0)
		var dir: Vector3 = Vector3(
			cos(pitch) * cos(yaw),
			sin(pitch) * 0.85 + 0.15,
			cos(pitch) * sin(yaw),
		)
		var s: float = rng.randf_range(0.5, 1.5)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), dir * radius))
	stars.multimesh = mm
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.92, 0.95, 1.0, 1.0)
	mat.emission_energy_multiplier = 1.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stars.material_override = mat
	stars.visible = false

func _setup_rain() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261129
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(0.05, 2.4, 0.05)
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = RAIN_COUNT
	_rain_transforms.clear()
	for i in range(RAIN_COUNT):
		var t: Transform3D = Transform3D(Basis(), Vector3(
			rng.randf_range(-110.0, 110.0),
			rng.randf_range(0.5, 48.0),
			rng.randf_range(-110.0, 110.0),
		))
		_rain_transforms.append(t)
		mm.set_instance_transform(i, t)
	_rain_count = _rain_transforms.size()
	rain.multimesh = mm
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.82, 0.92, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(0.55, 0.68, 0.85, 1.0)
	mat.emission_energy_multiplier = 0.8
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rain.material_override = mat
	rain.visible = false

func _process(delta: float) -> void:
	if rain == null or not rain.visible:
		return
	var mm: MultiMesh = rain.multimesh
	if mm == null:
		return
	for i in range(_rain_count):
		var t: Transform3D = _rain_transforms[i]
		var origin: Vector3 = t.origin
		origin.y -= RAIN_SPEED * delta
		origin.x += 6.0 * delta
		if origin.y < 0.3:
			origin.y = 46.0 + fmod(float(i) * 1.37, 4.0)
		if origin.x > 110.0:
			origin.x = -110.0
		t.origin = origin
		_rain_transforms[i] = t
		mm.set_instance_transform(i, t)

# 按 Config.TIME_PRESETS 应用时辰；雨天叠加 WEATHER_* 系数
func _apply_time(preset: String) -> void:
	if not Config.TIME_PRESETS.has(preset):
		return
	_current_time = preset
	var p: Dictionary = Config.TIME_PRESETS[preset]
	var sky: Color = p["sky"] as Color
	# HDRI 天空：4 时辰切换全景贴图，失败则退回纯色
	# Godot 4 的 Sky 只接受 sky_material（ShaderMaterial），用内置 panorama shader
	var hdri: Texture2D = Assets.hdri(preset)
	if hdri != null:
		var sky_res: Sky = Sky.new()
		var shader: Shader = Shader.new()
		var sky_code: String = ""
		sky_code += "shader_type sky;\n"
		sky_code += "uniform sampler2D panorama : source_color, filter_linear_mipmap;\n"
		sky_code += "void sky() {\n"
		sky_code += "  vec3 dir = normalize(EYEDIR);\n"
		sky_code += "  vec2 uv = vec2(atan(dir.z, dir.x) / 6.2831853 + 0.5, asin(dir.y) / 3.1415927 + 0.5);\n"
		sky_code += "  COLOR = texture(panorama, uv).rgb;\n"
		sky_code += "}\n"
		shader.code = sky_code
		var sm: ShaderMaterial = ShaderMaterial.new()
		sm.shader = shader
		sm.set_shader_parameter("panorama", hdri)
		sky_res.sky_material = sm
		_env.sky = sky_res
		_env.background_mode = Environment.BG_SKY
	else:
		_env.background_mode = Environment.BG_COLOR
		_env.background_color = sky
	var ambient: float = float(p["ambient"])
	var sun: float = float(p["sun"])
	var sun_color: Color = p["sun_color"] as Color
	var fog_color: Color = p["fog"] as Color
	var exposure: float = float(p["exposure"])
	var night: float = float(p["night"])
	var sun_rotation: Vector3 = p["sun_rotation"] as Vector3
	var rainy: bool = _current_weather == "rain"
	if rainy:
		sun *= Config.WEATHER_SUN_SCALE
		exposure *= Config.WEATHER_EXPOSURE_SCALE
		ambient *= 0.9
		fog_color = fog_color.lerp(Color(0.46, 0.50, 0.56, 1.0), 0.35)

	_env.background_color = sky
	# 环境光不能直接用天空色：夜间天空接近纯黑，会把路面压成全黑。
	# 关键：旧版固定 lerp 到冷蓝灰(0.62,0.68,0.82) 0.55，把正午粉墙/石板洗成冷灰。
	# 改为按夜色浓度混合：白天环境光中性偏暖（保住材质本色），夜间才转冷蓝。
	var day_ambient: Color = Color(0.78, 0.76, 0.72, 1.0)
	var night_ambient: Color = Color(0.42, 0.50, 0.68, 1.0)
	_env.ambient_light_color = day_ambient.lerp(night_ambient, night)
	_env.ambient_light_energy = ambient
	_env.fog_light_color = fog_color
	_env.fog_enabled = GameState.fog_enabled
	var fog_begin: float = FOG_DEPTH_BEGIN
	var fog_end: float = FOG_DEPTH_END
	if rainy:
		fog_begin *= Config.WEATHER_FOG_NEAR_SCALE
		fog_end *= Config.WEATHER_FOG_FAR_SCALE
	_env.fog_depth_begin = fog_begin
	_env.fog_depth_end = fog_end
	# 雾密度随时辰：正午最淡（能见度高、不洗白街景），晨昏略浓，夜间淡。
	var fog_density: float = float(p.get("fog_density", 0.008))
	_env.fog_density = fog_density * (2.2 if rainy else 1.0)
	_env.tonemap_exposure = exposure

	moon.light_color = sun_color
	moon.light_energy = sun
	moon.rotation_degrees = sun_rotation

	_pool_mat.emission_energy_multiplier = 0.12 + night * 0.7
	# 路灯是局部光池：夜间亮但不铺满整街（旧版 0.35+1.9=2.25 把地面照成白昼反光）。
	for lamp in [$StreetLamp, $StreetLamp2] as Array[OmniLight3D]:
		lamp.light_energy = 0.20 + night * 1.15

	stars.visible = night > 0.25
	rain.visible = rainy

func _apply_weather(mode: String) -> void:
	_current_weather = mode
	_apply_time(_current_time)

func _on_settings_changed() -> void:
	if _env != null:
		_env.fog_enabled = GameState.fog_enabled
