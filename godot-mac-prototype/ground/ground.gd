# ref: GF1, GF7 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# ref: PF2, PF3 | 原型工程冻结快照 GODOT_MAC_GDD.md 7.1
# 520m 城域地面：7 纵 + 7 横路网、中央广场、4 面城墙与 4 处城门、步行街石板铺装
# 5 个 MeshInstance（Base/Roads/Plaza/Wall/StreetPaving），draw call 可控
# 引擎: Godot 4.7.2-stable
extends Node3D

@onready var base: MeshInstance3D = $Base
@onready var roads: MeshInstance3D = $Roads
@onready var plaza: MeshInstance3D = $Plaza
@onready var wall: MeshInstance3D = $Wall
@onready var street_paving: MeshInstance3D = $StreetPaving
@onready var floor_body: StaticBody3D = $FloorBody
@onready var floor_shape: CollisionShape3D = $FloorBody/FloorShape

const GATE_HALF: float = 9.0

func _ready() -> void:
	var half: float = Config.CITY_HALF
	var span: float = half * 2.0

	base.mesh = _plane(span, span)
	# 与 web 版 materials.js 对齐：grassDark repeat60 / roadStone(sone_paving) repeat18 /
	# cobble repeat4 / wallStone(brick) repeat14
	base.material_override = _mat(Color.WHITE, 1.0, "grass", 60.0)
	base.position.y = Config.GROUND_Y - 0.02

	roads.mesh = _merge_boxes(_road_boxes(span))
	roads.material_override = _mat(Color(0.62, 0.64, 0.66, 1.0), 0.98, "stone", 18.0)

	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = Config.PLAZA_RADIUS
	disc.bottom_radius = Config.PLAZA_RADIUS
	disc.height = 0.04
	disc.radial_segments = 48
	disc.rings = 1
	plaza.mesh = disc
	plaza.material_override = _mat(Color(0.70, 0.67, 0.63, 1.0), 0.98, "stone", 4.0)
	plaza.position.y = Config.ROAD_SURFACE_Y + 0.01

	wall.mesh = _merge_boxes(_wall_boxes(half))
	wall.material_override = _mat(Color(0.73, 0.75, 0.76, 1.0), 1.0, "brick", 14.0)

	# 步行街廊道 x≈0：只保留铺装，不放任何路障；城门缺口也对齐这条廊道
	street_paving.mesh = _plane(Config.STREET_HALF_WIDTH * 2.0, Config.STREET_LENGTH)
	street_paving.material_override = _mat(Color(0.62, 0.60, 0.58, 1.0), 0.98, "stone", 4.0)
	street_paving.position.y = Config.PAVING_SURFACE_Y

	# 地板碰撞：BoxShape3D 顶面与 GROUND_Y 对齐，玩家落在这里
	var floor_box: BoxShape3D = BoxShape3D.new()
	floor_box.size = Vector3(span, 2.0, span)
	floor_shape.shape = floor_box
	floor_body.position = Vector3(0.0, Config.GROUND_Y - 1.0, 0.0)

	_register_reserved(span)

func _road_boxes(span: float) -> Array[Transform3D]:
	var boxes: Array[Transform3D] = []
	for line in Config.ROAD_LINES:
		var width: float = Config.ROAD_WIDTH_MAIN if absf(line) < 0.01 else Config.ROAD_WIDTH_MINOR
		# 纵向道路
		boxes.append(Transform3D(
			Basis().scaled(Vector3(width, 0.04, span)),
			Vector3(line, Config.ROAD_SURFACE_Y, 0.0),
		))
		# 横向道路
		boxes.append(Transform3D(
			Basis().scaled(Vector3(span, 0.04, width)),
			Vector3(0.0, Config.ROAD_SURFACE_Y, line),
		))
	return boxes

# 道路/广场/步行街注册为 reserved：任何实体不得压在路上
func _register_reserved(span: float) -> void:
	var road_y: float = Config.GROUND_Y
	var road_h: float = 1.0
	for line in Config.ROAD_LINES:
		var width: float = Config.ROAD_WIDTH_MAIN if absf(line) < 0.01 else Config.ROAD_WIDTH_MINOR
		Placement.register("road_v_%s" % str(line),
			AABB(Vector3(line - width * 0.5, road_y, -span * 0.5),
				Vector3(width, road_h, span)), true)
		Placement.register("road_h_%s" % str(line),
			AABB(Vector3(-span * 0.5, road_y, line - width * 0.5),
				Vector3(span, road_h, width)), true)
	Placement.register("plaza",
		AABB(Vector3(-Config.PLAZA_RADIUS, road_y, -Config.PLAZA_RADIUS),
			Vector3(Config.PLAZA_RADIUS * 2.0, road_h, Config.PLAZA_RADIUS * 2.0)), true)
	# 步行街廊道也保留，避免建筑/树侵占
	# 廊道只保留纯通行带 ±5.5m，避免与 x=±10.1 的店铺（占地宽约 6m）重叠
	var corridor_half: float = Config.STREET_HALF_WIDTH - 1.5
	Placement.register("street_corridor",
		AABB(Vector3(-corridor_half, road_y, -Config.STREET_LENGTH * 0.5),
			Vector3(corridor_half * 2.0, road_h, Config.STREET_LENGTH)), true)
	# 城墙段注册为占用（有实体高度，但不是道路）
	var seg: float = Config.CITY_HALF - GATE_HALF
	var off: float = (Config.CITY_HALF + GATE_HALF) * 0.5
	for z in [-Config.CITY_HALF, Config.CITY_HALF]:
		for side in [-1.0, 1.0]:
			Placement.register("wall_z_%s_%s" % [str(z), str(side)],
				AABB(Vector3(side * off - seg * 0.5, road_y, z - Config.WALL_THICKNESS),
					Vector3(seg, Config.WALL_HEIGHT, Config.WALL_THICKNESS * 2.0)))
	for x in [-Config.CITY_HALF, Config.CITY_HALF]:
		for side in [-1.0, 1.0]:
			Placement.register("wall_x_%s_%s" % [str(x), str(side)],
				AABB(Vector3(x - Config.WALL_THICKNESS, road_y, side * off - seg * 0.5),
					Vector3(Config.WALL_THICKNESS * 2.0, Config.WALL_HEIGHT, seg)))

func _wall_boxes(half: float) -> Array[Transform3D]:
	var boxes: Array[Transform3D] = []
	var height: float = Config.WALL_HEIGHT
	var thickness: float = Config.WALL_THICKNESS
	var seg: float = half - GATE_HALF
	var offset: float = (half + GATE_HALF) * 0.5

	# 南北两面墙，各留 x=0 的城门缺口
	for z in [-half, half]:
		for side in [-1.0, 1.0]:
			boxes.append(Transform3D(
				Basis().scaled(Vector3(seg, height, thickness)),
				Vector3(side * offset, height * 0.5, z),
			))
	# 东西两面墙，各留 z=0 的城门缺口
	for x in [-half, half]:
		for side in [-1.0, 1.0]:
			boxes.append(Transform3D(
				Basis().scaled(Vector3(thickness, height, seg)),
				Vector3(x, height * 0.5, side * offset),
			))
	# 缺口两侧门柱，强化 4 处城门的辨识度
	for z in [-half, half]:
		for side in [-1.0, 1.0]:
			boxes.append(Transform3D(
				Basis().scaled(Vector3(2.0, height * 1.3, 2.0)),
				Vector3(side * GATE_HALF, height * 0.65, z),
			))
	for x in [-half, half]:
		for side in [-1.0, 1.0]:
			boxes.append(Transform3D(
				Basis().scaled(Vector3(2.0, height * 1.3, 2.0)),
				Vector3(x, height * 0.65, side * GATE_HALF),
			))
	return boxes

func _mat(color: Color, roughness: float, set_name: String = "", tiling: float = 1.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D
	if set_name != "":
		mat = Assets.pbr_material(set_name, color, roughness).duplicate() as StandardMaterial3D
		# 520m 地面必须平铺，否则 512px 贴图被拉伸成糊面
		mat.uv1_scale = Vector3(tiling, tiling, tiling)
	else:
		mat = StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = roughness
	mat.metallic = 0.0
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat

func _plane(width: float, depth: float) -> PlaneMesh:
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(width, depth)
	return mesh

func _merge_boxes(transforms: Array[Transform3D]) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()

	var faces: Array = [
		[Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, -0.5, 0.5), Vector3(-0.5, 0.5, 0.5), Vector3(-0.5, 0.5, -0.5), Vector3(-1, 0, 0)],
		[Vector3(0.5, -0.5, 0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, 0.5, -0.5), Vector3(0.5, 0.5, 0.5), Vector3(1, 0, 0)],
		[Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, 0.5), Vector3(0.5, 0.5, 0.5), Vector3(-0.5, 0.5, 0.5), Vector3(0, 0, 1)],
		[Vector3(0.5, -0.5, -0.5), Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, 0.5, -0.5), Vector3(0.5, 0.5, -0.5), Vector3(0, 0, -1)],
		[Vector3(-0.5, 0.5, -0.5), Vector3(-0.5, 0.5, 0.5), Vector3(0.5, 0.5, 0.5), Vector3(0.5, 0.5, -0.5), Vector3(0, 1, 0)],
		[Vector3(-0.5, -0.5, 0.5), Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(0, -1, 0)],
	]

	for transform in transforms:
		for face in faces:
			var normal: Vector3 = transform.basis * face[4]
			var start: int = vertices.size()
			for corner in range(4):
				vertices.append(transform * face[corner])
				normals.append(normal)
			indices.append_array([start, start + 1, start + 2, start, start + 2, start + 3])

	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
