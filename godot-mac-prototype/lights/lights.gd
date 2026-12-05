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
var _sky_mat: ShaderMaterial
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
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_enabled = GameState.fog_enabled
	# Godot 4.7 默认 fog_sky_affect=1，深度雾会把天空整片染成雾色，
	# 导致 sky shader 的蓝天白云/朝霞/晚霞全部看不见。设为 0 让雾只作用于地表几何。
	_env.fog_sky_affect = 0.0
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# 程序化天空：旧的 HDRI panorama 实际采样出纯色（无云/无霞），
	# 改为 sky shader 直接绘制渐变 + fbm 云层 + 地平线霞光 + 星点。
	var shader: Shader = Shader.new()
	shader.code = _sky_shader_code()
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = shader
	var sky_res: Sky = Sky.new()
	sky_res.sky_material = _sky_mat
	_env.sky = sky_res
	_env.background_mode = Environment.BG_SKY
	world_environment.environment = _env


func _sky_shader_code() -> String:
	var c: String = ""
	c += "shader_type sky;\n"
	c += "uniform vec3 zenith_color : source_color = vec3(0.2, 0.45, 0.8);\n"
	c += "uniform vec3 horizon_color : source_color = vec3(0.6, 0.75, 0.9);\n"
	c += "uniform vec3 ground_color : source_color = vec3(0.5, 0.55, 0.6);\n"
	c += "uniform vec3 cloud_light : source_color = vec3(1.0, 1.0, 1.0);\n"
	c += "uniform vec3 cloud_dark : source_color = vec3(0.7, 0.75, 0.82);\n"
	c += "uniform vec3 glow_color : source_color = vec3(1.0, 0.7, 0.45);\n"
	c += "uniform float cloud_amount = 0.55;\n"
	c += "uniform float glow_amount = 0.2;\n"
	c += "uniform float star_amount = 0.0;\n"
	c += "uniform vec3 sun_dir = vec3(0.4, 0.3, -0.8);\n"
	c += "float hash21(vec2 p) {\n"
	c += "  vec3 q = fract(vec3(p.xyx) * 0.1031);\n"
	c += "  q += dot(q, q.yzx + 33.33);\n"
	c += "  return fract((q.x + q.y) * q.z);\n"
	c += "}\n"
	c += "float noise21(vec2 p) {\n"
	c += "  vec2 i = floor(p); vec2 f = fract(p);\n"
	c += "  f = f * f * (3.0 - 2.0 * f);\n"
	c += "  return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),\n"
	c += "             mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);\n"
	c += "}\n"
	c += "float fbm(vec2 p) {\n"
	c += "  float v = 0.0; float a = 0.5;\n"
	c += "  // 5 层细节：旧版 4 层云的边缘过于柔和，像淡墨水彩。\n"
	c += "  for (int i = 0; i < 5; i++) {\n"
	c += "    v += a * noise21(p);\n"
	c += "    p = p * 2.07 + vec2(1.7, 9.2);\n"
	c += "    a *= 0.5;\n"
	c += "  }\n"
	c += "  return v;\n"
	c += "}\n"
	c += "void sky() {\n"
	c += "  vec3 dir = normalize(EYEDIR);\n"
	c += "  float h = dir.y;\n"
	c += "  vec3 col = mix(horizon_color, zenith_color, smoothstep(0.0, 0.72, h));\n"
	c += "  if (h < 0.0) col = mix(ground_color, horizon_color, smoothstep(-0.28, 0.0, h));\n"
	c += "  // 地平线霞光：朝太阳方向聚拢，正午极弱\n"
	c += "  vec2 sd = normalize(dir.xz + vec2(0.0001));\n"
	c += "  vec2 ss = normalize(sun_dir.xz + vec2(0.0001));\n"
	c += "  float sa = max(dot(sd, ss), 0.0);\n"
	c += "  float band = pow(max(1.0 - abs(h) * 2.2, 0.0), 3.0);\n"
	c += "  col += glow_color * glow_amount * band * (0.35 + 0.65 * sa);\n"
	c += "  // fbm 云层：天顶平面投影，日出日落方向拉伸成透视\n"
	c += "  if (h > 0.0 && cloud_amount > 0.001) {\n"
	c += "    vec2 cuv = dir.xz / max(h + 0.22, 0.10);\n"
	c += "    float n = fbm(cuv * 3.1);\n"
	c += "    // 收窄覆盖过渡带（旧 ±0.10 → ±0.045），云边界从水彩晕染变清晰。\n"
	c += "    float edge = 0.80 - cloud_amount * 0.32;\n"
	c += "    float cover = smoothstep(edge - 0.045, edge + 0.045, n);\n"
	c += "    cover *= smoothstep(0.01, 0.16, h);\n"
	c += "    // 双层细节法线求光：局部梯度决定云的受光/背光，产生体积层次。\n"
	c += "    float nx = fbm(cuv * 3.1 + vec2(0.06, 0.0));\n"
	c += "    float ny = fbm(cuv * 3.1 + vec2(0.0, 0.06));\n"
	c += "    float lit = clamp(0.5 + (n - nx) * 6.0 + (n - ny) * 3.0, 0.0, 1.0);\n"
	c += "    vec3 cc = mix(cloud_dark, cloud_light, lit);\n"
	c += "    col = mix(col, cc, cover * min(cloud_amount * 1.25, 1.0));\n"
	c += "  }\n"
	c += "  // 星点：夜空细星（另有 Stars MultiMesh 亮星）\n"
	c += "  if (star_amount > 0.001 && h > 0.02) {\n"
	c += "    float yaw = atan(dir.z, dir.x);\n"
	c += "    vec2 suv = vec2(yaw * 42.0, asin(clamp(h, -1.0, 1.0)) * 68.0);\n"
	c += "    vec2 gid = floor(suv);\n"
	c += "    vec2 gf = fract(suv) - 0.5;\n"
	# 关键：旧版整格加亮会渲染成大白方块；用格内径向衰减做成细小圆点。
	c += "    float dot_shape = smoothstep(0.20, 0.01, length(gf));\n"
	c += "    float st = step(0.992, hash21(gid)) * (0.35 + 0.45 * hash21(gid + 13.7)) * dot_shape;\n"
	c += "    col += vec3(0.85, 0.90, 1.0) * st * star_amount;\n"
	c += "  }\n"
	c += "  COLOR = col;\n"
	c += "}\n"
	return c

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
	# 亮星只做点缀：半径 0.55+4 分段在 200m 外会渲染成刺眼白方块，
	# 缩小到 0.09 并提高分段，配合 sky shader 的细星点形成层次。
	mesh.radius = 0.09
	mesh.height = 0.09
	mesh.radial_segments = 8
	mesh.rings = 4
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
	mat.emission_energy_multiplier = 0.55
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
	# 天空按时辰选 SKY_PRESETS；雨天覆盖为乌云密布。
	# 仅改 shader 参数，不动下面的光照/雾参数（上一轮已按物理调好）。
	var sky_key: String = preset
	if _current_weather == "rain":
		sky_key = "rain"
	elif not Config.SKY_PRESETS.has(sky_key):
		sky_key = "noon"
	var sp: Dictionary = Config.SKY_PRESETS[sky_key]
	_sky_mat.set_shader_parameter("zenith_color", sp["zenith"])
	_sky_mat.set_shader_parameter("horizon_color", sp["horizon"])
	_sky_mat.set_shader_parameter("ground_color", sp["ground"])
	_sky_mat.set_shader_parameter("cloud_light", sp["cloud_light"])
	_sky_mat.set_shader_parameter("cloud_dark", sp["cloud_dark"])
	_sky_mat.set_shader_parameter("glow_color", sp["glow"])
	_sky_mat.set_shader_parameter("glow_amount", float(sp["glow_amount"]))
	_sky_mat.set_shader_parameter("cloud_amount", float(sp["cloud_amount"]))
	_sky_mat.set_shader_parameter("star_amount", float(sp["star_amount"]))
	var ambient: float = float(p["ambient"])
	var sun: float = float(p["sun"])
	var sun_color: Color = p["sun_color"] as Color
	var fog_color: Color = p["fog"] as Color
	var exposure: float = float(p["exposure"])
	var night: float = float(p["night"])
	var sun_rotation: Vector3 = p["sun_rotation"] as Vector3
	# 霞光方位：让太阳水平投影落在街尽头（+Z）附近，晨偏左、夕偏右，保证朝霞/晚霞可见。
	var sun_yaw: float = deg_to_rad(sun_rotation.y)
	_sky_mat.set_shader_parameter("sun_dir", Vector3(sin(sun_yaw), 0.0, cos(sun_yaw)).normalized())
	var rainy: bool = _current_weather == "rain"
	if rainy:
		sun *= Config.WEATHER_SUN_SCALE
		exposure *= Config.WEATHER_EXPOSURE_SCALE
		ambient *= 0.9
		fog_color = fog_color.lerp(Color(0.46, 0.50, 0.56, 1.0), 0.35)

	_env.background_mode = Environment.BG_SKY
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
