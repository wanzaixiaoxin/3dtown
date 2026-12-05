# ref: GF2 | 古镇风情步行街：50 家店铺 + 84m 骑楼 + 跨街灯笼串 + 两端牌坊
# 引擎: Godot 4.7.2-stable。全部几何以 MultiMesh 分组，3 组 = 3 DC
extends Node3D

@onready var shop_structures: MultiMeshInstance3D = $ShopStructures
@onready var arcade_structures: MultiMeshInstance3D = $ArcadeStructures
@onready var arcade_roofs: MultiMeshInstance3D = $ArcadeRoofs
@onready var lanterns: MultiMeshInstance3D = $Lanterns
@onready var real_shops: Node3D = $RealShops

# 26 个 z 位（对齐 town.config.json commerce.zPositions）
const SHOP_Z: Array = [
	-175.0, -163.0, -151.0, -139.0, -127.0, -115.0,
	-79.0, -67.0, -55.0, -43.0, -31.0, -19.0, -7.0,
	7.0, 19.0, 31.0, 43.0, 55.0, 67.0, 79.0,
	115.0, 127.0, 139.0, 151.0, 163.0, 175.0,
]
const EAST_TYPE_SHIFT: int = 3
const EXCLUSION_X: float = -16.0
const EXCLUSION_Z: float = 16.0
const EXCLUSION_R: float = 11.0

# 8 业态招牌色（town.config.json commerce.types，顺序对齐 Config.SHOP_TYPES）
const SHOP_COLORS: Array[Color] = [
	Color(0.6196, 0.2471, 0.1961, 1.0), # 酒  #9e3f32
	Color(0.2471, 0.4392, 0.3294, 1.0), # 茶  #3f7054
	Color(0.3216, 0.4196, 0.6157, 1.0), # 布  #526b9d
	Color(0.3216, 0.4549, 0.2627, 1.0), # 药  #527443
	Color(0.5765, 0.3608, 0.2078, 1.0), # 客栈 #935c35
	Color(0.6392, 0.4824, 0.2078, 1.0), # 米  #a37b35
	Color(0.2235, 0.4549, 0.4824, 1.0), # 瓷  #39747b
	Color(0.4118, 0.3176, 0.5137, 1.0), # 书  #695183
]

# 骑楼 / 灯串（对齐 town.config.json pedestrianStreet）
const ARCADE_X: float = 6.9
const COLUMN_SPACING: float = 4.0
const LANTERN_Y: float = 3.6
const LANTERN_SAG: float = 0.85
const LANTERN_SPACING: float = 18.0

const REAL_SHOP_POOL: Array[String] = [
	"shop.glb", "qhouse1_2017.glb", "qhouse2.glb", "qhouse3.glb",
	"qhouse4.glb", "qhouse5.glb", "medieval_house.glb",
]

var _lantern_mat: StandardMaterial3D
var _real_shop_sites: Array[Dictionary] = []

func _ready() -> void:
	_build_shops()
	_build_real_shops()
	_build_arcade()
	_build_lanterns()
	GameState.time_changed.connect(_on_time_changed)
	_on_time_changed(GameState.current_time)

# ---------------------------------------------------------------------------
# 店铺：盒体 + 招牌（8 业态配色）+ 瓦檐 + 木挑梁
# ---------------------------------------------------------------------------
func _build_shops() -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	for side in [-1.0, 1.0]:
		for i in range(SHOP_Z.size()):
			var z: float = float(SHOP_Z[i])
			var x: float = float(side) * Config.SHOP_X_OFFSET
			# 与网页版一致：西南角池塘留空，剔除 2 家 -> 26*2-2 = 50 家
			if Vector2(x - EXCLUSION_X, z - EXCLUSION_Z).length() < EXCLUSION_R:
				continue
			# 占位检查：店铺主体不得压入分区建筑/水域
			var shop_box: AABB = AABB(
				Vector3(x - 3.0, Config.GROUND_Y, z - 4.8), Vector3(6.0, 4.2, 9.6))
			if not Placement.is_free(shop_box):
				continue
			Placement.register("shop_%s_%d" % [str(side), i], shop_box)
			var shift: int = EAST_TYPE_SHIFT if side > 0.0 else 0
			var type_index: int = (i + shift) % SHOP_COLORS.size()
			# 主体建筑改由真实 GLB 店面承担（GF7）；这里仅保留招牌/瓦檐/挑梁
			_real_shop_sites.append({
				"x": x, "z": z, "side": side, "type": type_index,
			})
			# 招牌：薄片朝街心，颜色区分业态
			_add_box(txs, cols, Vector3(0.26, 0.78, 2.8),
				Vector3(float(side) * 7.05, 3.05, z), SHOP_COLORS[type_index])
			# 瓦檐 + 木挑梁
			_add_box(txs, cols, Vector3(1.9, 0.24, 10.2),
				Vector3(float(side) * 6.15, 3.6, z), Config.COL_TILE)
			_add_box(txs, cols, Vector3(0.16, 0.16, 10.2),
				Vector3(float(side) * 6.9, 3.44, z), Config.COL_WOOD)
	_apply_mm(shop_structures, _box_mesh(), _stone_mat(), txs, cols)

# ---------------------------------------------------------------------------
# 真实 GLB 店面：50 家轮换 7 种古镇建筑，门面朝街心，PBR 木纹增强
# ---------------------------------------------------------------------------
func _build_real_shops() -> void:
	if real_shops == null:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 777
	var placed: int = 0
	for site in _real_shop_sites:
		var side: float = float(site["side"])
		var z: float = float(site["z"])
		var x: float = float(site["x"])
		var file: String = REAL_SHOP_POOL[rng.randi_range(0, REAL_SHOP_POOL.size() - 1)]
		# 模型正面多为 +Z；让门面朝街心（右侧店铺朝 -X，左侧朝 +X）
		var yaw: float = -side * PI * 0.5
		var mb: AABB = Assets.measure(file)
		# 按实测包围盒同时约束高度与占地：店铺位 6.0(进深) × 9.6(面宽)，
		# 旧实现只按高度缩放并把模型中心偏到 x+1.4，模型会顶穿相邻店铺与骑楼。
		var s: float = minf(4.4 / maxf(mb.size.y, 0.001),
			minf(9.0 / maxf(mb.size.x, 0.001), 5.6 / maxf(mb.size.z, 0.001)))
		var h: float = mb.size.y * s
		var mc: Vector3 = mb.position + mb.size * 0.5
		var pos: Vector3 = Vector3(x, Config.GROUND_Y, z) - (Basis(Vector3.UP, yaw) * Vector3(mc.x, 0.0, mc.z)) * s
		var node: Node3D = Assets.instance_model(file, real_shops, pos, yaw, h, "wood")
		if node == null:
			continue
		node.name = "RealShop_%d" % placed
		placed += 1
	print("PEDESTRIAN real_shops=", placed)

# ---------------------------------------------------------------------------
# 骑楼样板段（ARCADE_Z_START..END，84m）：柱列 + 横梁 + 瓦顶 + 二层栏杆
# 另含灯笼绳（细盒段近似垂链）、两端牌坊、街边花箱，全部并入同一 Box MultiMesh
# ---------------------------------------------------------------------------
func _build_arcade() -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	var roof_txs: Array[Transform3D] = []
	var roof_cols: Array[Color] = []
	var z0: float = Config.ARCADE_Z_START
	var z1: float = Config.ARCADE_Z_END
	var span: float = z1 - z0
	var zmid: float = (z0 + z1) * 0.5
	var col_count: int = int(span / COLUMN_SPACING) + 1

	for side in [-1.0, 1.0]:
		var px: float = float(side) * ARCADE_X
		# 柱列
		for i in range(col_count):
			var z: float = z0 + span * float(i) / float(col_count - 1)
			_add_box(txs, cols, Vector3(0.28, 3.15, 0.28), Vector3(px, 1.575, z), Config.COL_WOOD)
		# 连续横梁
		_add_box(txs, cols, Vector3(0.34, 0.22, span + 0.6), Vector3(px, 3.22, zmid), Config.COL_WOOD)
		# 瓦顶：向店铺一侧挑出 3.4m。单独一组 MultiMesh，用瓦片 PBR 而不是石板贴图
		_add_box(roof_txs, roof_cols, Vector3(3.4, 0.18, span + 0.8),
			Vector3(float(side) * (ARCADE_X + 1.7), 3.58, zmid), Config.COL_TILE)
		# 檐口压条
		_add_box(roof_txs, roof_cols, Vector3(0.22, 0.18, span + 0.8),
			Vector3(px, 3.62, zmid), Color(0.28, 0.33, 0.37, 1.0))
		# 二层栏杆：上扶手 + 立杆
		_add_box(txs, cols, Vector3(0.12, 0.1, span + 0.8), Vector3(px, 4.45, zmid), Config.COL_WOOD)
		var rail_count: int = int(span / 2.0) + 1
		for i in range(rail_count):
			var z: float = z0 + span * float(i) / float(rail_count - 1)
			_add_box(txs, cols, Vector3(0.08, 0.9, 0.08), Vector3(px, 4.0, z), Config.COL_WOOD)

	# 跨街灯笼绳：每 18m 一组，12 段折线模拟垂链
	var z: float = z0 + 10.0
	while z < z1 - 2.0:
		for s in range(1, 13):
			var prev: Vector3 = _lantern_point(z, float(s - 1) / 12.0)
			var p: Vector3 = _lantern_point(z, float(s) / 12.0)
			var d: Vector3 = p - prev
			var basis: Basis = Basis(Vector3(0, 0, 1), atan2(d.y, d.x)) * Basis.from_scale(
				Vector3(d.length(), 0.028, 0.028))
			txs.append(Transform3D(basis, (prev + p) * 0.5))
			cols.append(Config.COL_WOOD)
		z += LANTERN_SPACING

	# 两端牌坊：朱红柱 + 横匾 + 金字内框
	for zp in [z0 + 0.6, z1 - 0.6]:
		var pz: float = float(zp)
		for side in [-1.0, 1.0]:
			_add_box(txs, cols, Vector3(0.38, 4.6, 0.38),
				Vector3(float(side) * (ARCADE_X + 0.4), 2.3, pz), Config.COL_RED)
		_add_box(txs, cols, Vector3((ARCADE_X + 0.4) * 2.0 + 0.5, 0.3, 0.5),
			Vector3(0, 4.6, pz), Config.COL_WOOD)
		_add_box(txs, cols, Vector3(2.8, 0.62, 0.14), Vector3(0, 4.12, pz), Config.COL_RED)
		_add_box(txs, cols, Vector3(2.4, 0.42, 0.16),
			Vector3(0, 4.12, pz + 0.02), Color(0.85, 0.72, 0.45, 1.0))

	# 街边花箱（木箱 + 绿植，绿植用扁盒代替球体以共用网格）
	for zp in [z0 + 22.0, zmid, z1 - 22.0]:
		for side in [-1.0, 1.0]:
			_add_box(txs, cols, Vector3(1.0, 0.45, 1.5),
				Vector3(float(side) * 5.75, 0.3, float(zp)), Config.COL_WOOD)
			_add_box(txs, cols, Vector3(0.86, 0.62, 1.18),
				Vector3(float(side) * 5.75, 0.78, float(zp)), Config.COL_GREEN)

	_apply_mm(arcade_structures, _box_mesh(), _stone_mat(), txs, cols)
	_apply_mm(arcade_roofs, _box_mesh(), _roof_mat(), roof_txs, roof_cols)

# ---------------------------------------------------------------------------
# 灯笼：自发光暖色，夜间由 time_changed 增强
# ---------------------------------------------------------------------------
func _build_lanterns() -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	var z0: float = Config.ARCADE_Z_START
	var z1: float = Config.ARCADE_Z_END
	var z: float = z0 + 10.0
	while z < z1 - 2.0:
		for t in [0.18, 0.38, 0.62, 0.82]:
			var p: Vector3 = _lantern_point(z, float(t))
			p.y -= 0.18
			txs.append(Transform3D(
				Basis().scaled(Vector3(0.16, 0.22, 0.16)), p))
			cols.append(Config.COL_LANTERN)
		z += LANTERN_SPACING

	_lantern_mat = StandardMaterial3D.new()
	_lantern_mat.albedo_color = Color.WHITE
	_lantern_mat.roughness = 0.45
	_lantern_mat.emission_enabled = true
	_lantern_mat.emission = Config.COL_LANTERN
	_lantern_mat.emission_energy_multiplier = 0.2
	_lantern_mat.vertex_color_use_as_albedo = true
	_lantern_mat.vertex_color_is_srgb = true
	_apply_mm(lanterns, _sphere_mesh(), _lantern_mat, txs, cols)

func _lantern_point(z: float, t: float) -> Vector3:
	return Vector3(
		lerpf(-ARCADE_X, ARCADE_X, t),
		LANTERN_Y - sin(t * PI) * LANTERN_SAG,
		z,
	)

func _on_time_changed(preset: String) -> void:
	var night: float = 0.0
	if Config.TIME_PRESETS.has(preset):
		var data: Dictionary = Config.TIME_PRESETS[preset]
		night = float(data["night"])
	_lantern_mat.emission_energy_multiplier = 0.2 + night * 1.6

# ---------------------------------------------------------------------------
# 通用工具
# ---------------------------------------------------------------------------
func _add_box(txs: Array[Transform3D], cols: Array[Color], size: Vector3, pos: Vector3, color: Color) -> void:
	txs.append(Transform3D(Basis().scaled(size), pos))
	cols.append(color)

func _apply_mm(node: MultiMeshInstance3D, mesh: Mesh, material: Material,
		txs: Array[Transform3D], cols: Array[Color]) -> void:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = txs.size()
	for i in range(txs.size()):
		mm.set_instance_transform(i, txs[i])
		mm.set_instance_color(i, cols[i])
	node.multimesh = mm
	node.material_override = material

func _box_mesh() -> BoxMesh:
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	return box

func _sphere_mesh() -> SphereMesh:
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 10
	sphere.rings = 6
	return sphere

func _stone_mat() -> StandardMaterial3D:
	# 石板 / 木构共享材质：PBR 三通道 + 适度平铺，instance color 决定业态配色
	var mat: StandardMaterial3D = Assets.pbr_material("stone", Color.WHITE, 0.8).duplicate() as StandardMaterial3D
	# BoxMesh 的 UV 是每面 0..1，构件尺寸从 0.16m 到 85m 不等，uv1_scale 会把
	# 贴图按长宽比拉伸；改用世界坐标三平面投影，所有构件密度一致。
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.6, 0.6, 0.6)
	mat.metallic = 0.06
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat

func _roof_mat() -> StandardMaterial3D:
	# 骑楼瓦顶：灰瓦 PBR。旧实现复用石板材质，屋面看起来像一整块石板。
	var mat: StandardMaterial3D = Assets.pbr_material("grey_roof", Color.WHITE, 0.85).duplicate() as StandardMaterial3D
	# 同上：3.4m × 85m 的瓦顶面用归一化 UV 会被拉成条纹。
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.45, 0.45, 0.45)
	mat.metallic = 0.0
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat
