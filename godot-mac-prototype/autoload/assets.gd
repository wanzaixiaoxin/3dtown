# ref: GF1, GF2, GF7, GF8 | 资产库：PBR 贴图 / HDRI 天空 / GLB 模型统一入口
# 网页版 52 张贴图（22 主 PBR + 30 free_resources）与 8 张 HDRI 的部分迁移
# 引擎: Godot 4.7.2-stable
extends Node

const TEX_DIR: String = "res://assets/textures/"
const HDRI_DIR: String = "res://assets/hdri/"
const MODEL_DIR: String = "res://assets/models/"

# 6 套 PBR 三通道（网页版 materials.js 口径）
const PBR_SETS: Dictionary = {
	"plaster": {"color": "plaster_color.jpg", "normal": "plaster_normal.jpg", "rough": "plaster_roughness.jpg"},
	"brick": {"color": "brick_color.jpg", "normal": "brick_normal.jpg", "rough": "brick_roughness.jpg"},
	"roof": {"color": "roof_tile_color.jpg", "normal": "roof_tile_normal.jpg", "rough": "roof_tile_roughness.jpg"},
	"wood": {"color": "wood_plank_color.jpg", "normal": "wood_plank_normal.jpg", "rough": "wood_plank_roughness.jpg"},
	"granite": {"color": "granite_color.jpg", "normal": "granite_normal.jpg", "rough": "granite_roughness.jpg"},
	"stone": {"color": "stone_paving_color.jpg", "normal": "stone_paving_normal.jpg", "rough": "stone_paving_roughness.jpg"},
	# 10 套 Poly Haven CC0 贴图（web 版 free_resources，本轮补齐）
	"cobblestone":   {"color": "cobblestone_02_color.jpg", "normal": "cobblestone_02_normal.jpg", "rough": "cobblestone_02_roughness.jpg"},
	"brick_pavement":{"color": "brick_pavement_03_color.jpg", "normal": "brick_pavement_03_normal.jpg", "rough": "brick_pavement_03_roughness.jpg"},
	"pebbles":       {"color": "clean_pebbles_color.jpg", "normal": "clean_pebbles_normal.jpg", "rough": "clean_pebbles_roughness.jpg"},
	"grey_roof":     {"color": "grey_roof_tiles_color.jpg", "normal": "grey_roof_tiles_normal.jpg", "rough": "grey_roof_tiles_roughness.jpg"},
	"clay_roof":     {"color": "clay_roof_tiles_02_color.jpg", "normal": "clay_roof_tiles_02_normal.jpg", "rough": "clay_roof_tiles_02_roughness.jpg"},
	"beige_wall":    {"color": "beige_wall_001_color.jpg", "normal": "beige_wall_001_normal.jpg", "rough": "beige_wall_001_roughness.jpg"},
	"cedar_planks":  {"color": "japanese_cedar_planks_color.jpg", "normal": "japanese_cedar_planks_normal.jpg", "rough": "japanese_cedar_planks_roughness.jpg"},
	"cedar_bark":    {"color": "chinese_cedar_bark_color.jpg", "normal": "chinese_cedar_bark_normal.jpg", "rough": "chinese_cedar_bark_roughness.jpg"},
	"mossy_brick":   {"color": "brick_moss_001_color.jpg", "normal": "brick_moss_001_normal.jpg", "rough": "brick_moss_001_roughness.jpg"},
	"granite_tile":  {"color": "granite_tile_02_color.jpg", "normal": "granite_tile_02_normal.jpg", "rough": "granite_tile_02_roughness.jpg"},
	# web 版 materials.js 的 grassTexture(60) / woodTexture(66,40,26)
	# 由 tools/generate_web_textures.py 按同一 Canvas 算法导出
	"grass": {"color": "ground_grass.png"},
	"web_trunk": {"color": "trunk_wood.png"},
}

# 4 时辰 HDRI（网页版 textures.js 口径）
const HDRI_SETS: Dictionary = {
	"morning": "spruit_sunrise.hdr",
	"noon": "kloppenheim_06_puresky.hdr",
	"afternoon": "sunset_jhbcentral.hdr",
	"night": "dikhololo_night.hdr",
	"dawn": "aarfontein_dawn_2_1k.hdr",
	"courtyard_night": "courtyard_night_1k.hdr",
	"dusk": "qwantani_dusk_2_puresky_1k.hdr",
	"twilight": "twilight_sunset_1k.hdr",
}

# GLB 原生规格：探针实测 [高度 m, 网格包围盒中心 y（原点在底部时 cy≈h/2）]
# 来源: tools/probe_models.gd，37/37 模型均有 MeshInstance3D
const MODEL_SPEC: Dictionary = {
	"Barn.glb":                  [6.01, 3.01],
	"Building2_Small.glb":       [4.97, 2.46],
	"Building4.glb":             [5.49, 2.73],
	"ChickenCoop.glb":           [1.85, 0.92],
	"Cow.glb":                   [5.15, 2.51],
	"Horse.glb":                 [6.91, 3.47],
	"House1.glb":                [3.18, 1.58],
	"House2.glb":                [2.93, 1.45],
	"Pig.glb":                   [4.59, 2.29],
	"Pug.glb":                   [1.05, 0.52],
	"Sheep.glb":                 [4.36, 2.17],
	"Well.glb":                  [2.15, 1.07],
	"Windmill.glb":              [11.20, 5.60],
	"animal_bird.glb":           [2.61, 0.15],
	"animal_fox.glb":            [2.31, -0.62],
	"bank.glb":                  [2.92, 1.47],
	"building1_large.glb":       [4.67, 2.32],
	"building2_large.glb":       [5.92, 2.95],
	"building3_big.glb":         [5.68, 2.83],
	"char_female_casual.glb":    [4.66, 2.31],
	"char_male_casual.glb":      [4.84, 2.42],
	"char_male_longsleeve.glb":  [4.84, 2.42],
	"flat.glb":                  [3.17, 1.58],
	"flat2.glb":                 [3.17, 1.58],
	"hospital.glb":              [4.75, 2.37],
	"house.glb":                 [1.42, 0.71],
	"house3.glb":                [1.99, 1.00],
	"house4.glb":                [1.34, 0.67],
	"house5.glb":                [1.34, 0.67],
	"japanesetemple.glb":        [3.00, 1.49],
	"medieval_house.glb":        [1.92, 0.97],
	"qhouse1_2017.glb":          [1.42, 0.71],
	"qhouse2.glb":               [1.34, 0.68],
	"qhouse3.glb":               [1.99, 1.00],
	"qhouse4.glb":               [1.34, 0.67],
	"qhouse5.glb":               [1.34, 0.67],
	"shop.glb":                  [1.39, 0.70],
}

const ANCIENT_HOUSES: Array[String] = [
	"qhouse1_2017.glb", "qhouse2.glb", "qhouse3.glb", "qhouse4.glb", "qhouse5.glb",
	"House1.glb", "House2.glb", "house3.glb", "house4.glb", "house5.glb",
	"medieval_house.glb", "shop.glb",
]
const MODERN_HOUSES: Array[String] = [
	"house.glb", "flat.glb", "flat2.glb", "Building2_Small.glb", "Building4.glb",
	"building1_large.glb", "building2_large.glb", "building3_big.glb",
	"bank.glb", "hospital.glb",
]
const HUMAN_MODELS: Array[String] = [
	"char_male_casual.glb", "char_female_casual.glb", "char_male_longsleeve.glb",
]
const ANIMAL_MODELS: Array[String] = [
	"Cow.glb", "Sheep.glb", "Pig.glb", "Horse.glb", "Pug.glb",
	"animal_fox.glb", "animal_bird.glb",
]

var _tex_cache: Dictionary = {}
var _mat_cache: Dictionary = {}
var _hdri_cache: Dictionary = {}
var _model_cache: Dictionary = {}
var _enhanced_cache: Dictionary = {}
var _measure_cache: Dictionary = {}
var _instance_count: int = 0

func _ready() -> void:
	pass

func texture(name: String) -> Texture2D:
	if _tex_cache.has(name):
		return _tex_cache[name] as Texture2D
	var path: String = TEX_DIR + name
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path) as Texture2D
	_tex_cache[name] = tex
	return tex

# 生成带 PBR 三通道的材质；tiling 用 uv 缩放近似（Godot 无独立 uv transform 时用 texture repeat）
func pbr_material(set_name: String, tint: Color = Color.WHITE, roughness: float = 0.85) -> StandardMaterial3D:
	var key: String = "%s_%s_%d" % [set_name, str(tint), int(roughness * 100.0)]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	if PBR_SETS.has(set_name):
		var s: Dictionary = PBR_SETS[set_name]
		var albedo: Texture2D = texture(str(s.get("color", "")))
		var normal: Texture2D = texture(str(s.get("normal", "")))
		var rough: Texture2D = texture(str(s.get("rough", "")))
		if albedo != null:
			mat.albedo_texture = albedo
		if normal != null:
			mat.normal_enabled = true
			mat.normal_texture = normal
		if rough != null:
			mat.roughness_texture = rough
	mat.albedo_color = tint
	mat.roughness = roughness
	_mat_cache[key] = mat
	return mat

func hdri(preset: String) -> Texture2D:
	if not HDRI_SETS.has(preset):
		return null
	var name: String = str(HDRI_SETS[preset])
	if _hdri_cache.has(name):
		return _hdri_cache[name] as Texture2D
	var path: String = HDRI_DIR + name
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path) as Texture2D
	_hdri_cache[name] = tex
	return tex

func model(file: String) -> PackedScene:
	if _model_cache.has(file):
		return _model_cache[file] as PackedScene
	var path: String = MODEL_DIR + file
	if not ResourceLoader.exists(path):
		return null
	var scene: PackedScene = load(path) as PackedScene
	_model_cache[file] = scene
	return scene

func has_model(file: String) -> bool:
	return ResourceLoader.exists(MODEL_DIR + file)

func native_height(file: String) -> float:
	# 运行时实测优先：MODEL_SPEC 是探针按「未乘节点缩放」的粗值，
	# 人物/动物 FBX 根节点带缩放，静态表会让 NPC 尺寸整体偏差。
	var box: AABB = measure(file)
	if box.size.y > 0.0001:
		return box.size.y
	if not MODEL_SPEC.has(file):
		return 1.0
	return float((MODEL_SPEC[file] as Array)[0])

func native_center_y(file: String) -> float:
	var box: AABB = measure(file)
	if box.size.y > 0.0001:
		return box.position.y + box.size.y * 0.5
	if not MODEL_SPEC.has(file):
		return 0.5
	return float((MODEL_SPEC[file] as Array)[1])

# 模型本地包围盒（已累乘子节点 transform）。骨架模型取绑定姿势 AABB。
func measure(file: String) -> AABB:
	if _measure_cache.has(file):
		return _measure_cache[file] as AABB
	var scene: PackedScene = model(file)
	if scene == null:
		_measure_cache[file] = AABB()
		return AABB()
	var node: Node3D = scene.instantiate() as Node3D
	var box: AABB = AABB()
	var found: bool = false
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var t: Transform3D = item[1]
		if n is Node3D:
			t = t * (n as Node3D).transform
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh != null:
				var b: AABB = t * mi.mesh.get_aabb()
				box = b if not found else box.merge(b)
				found = true
		for c in n.get_children():
			stack.append([c, t])
	node.free()
	if not found:
		box = AABB()
	_measure_cache[file] = box
	return box

# 模型本地最低点（乘缩放前）。用于把底面精确贴到地面。
func native_min_y(file: String) -> float:
	var box: AABB = measure(file)
	if box.size.y > 0.0001:
		return box.position.y
	return native_center_y(file) - native_height(file) * 0.5

# 实例化 GLB，按目标高度自动缩放，并把网格底部对齐到 pos.y。
# target_h <= 0 时按原生尺寸（scale=1）。返回 null 表示模型缺失。
func instance_model(file: String, parent: Node, pos: Vector3, yaw: float = 0.0,
		target_h: float = -1.0, pbr_set: String = "") -> Node3D:
	var scene: PackedScene = model(file)
	if scene == null:
		return null
	var node: Node3D = scene.instantiate() as Node3D
	if node == null:
		return null
	var s: float = 1.0
	if target_h > 0.0:
		s = target_h / maxf(native_height(file), 0.001)
	# 底面贴地：减去本地最低点×缩放（fox 等原点在中心的模型尤其关键）
	var min_y: float = native_min_y(file)
	node.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)),
		pos - Vector3(0.0, min_y * s, 0.0))
	if pbr_set != "":
		enhance_model(node, pbr_set)
	# FBX→GLB 转换后人物/动物材质的 transparency=ALPHA_SCISSOR 且 albedo alpha=0，
	# 整张网格被 alpha 裁掉 → 角色完全不可见。统一修正为不透明。
	sanitize_materials(node)
	parent.add_child(node)
	_instance_count += 1
	return node

# 修正无贴图材质的透明状态：alpha=0 + ALPHA_SCISSOR 会让模型整体消失
func sanitize_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh != null:
			for i in range(mesh.get_surface_count()):
				var src: Material = mesh.surface_get_material(i)
				if not (src is StandardMaterial3D):
					continue
				var sm: StandardMaterial3D = src as StandardMaterial3D
				if sm.albedo_texture != null:
					continue
				if sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and sm.albedo_color.a > 0.99:
					continue
				var key: String = "fix_%d" % sm.get_instance_id()
				var fixed: Material = _enhanced_cache.get(key) as Material
				if fixed == null:
					var d: StandardMaterial3D = sm.duplicate() as StandardMaterial3D
					d.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
					d.albedo_color = Color(d.albedo_color.r, d.albedo_color.g, d.albedo_color.b, 1.0)
					_enhanced_cache[key] = d
					fixed = d
				mi.set_surface_override_material(i, fixed)
	for child in node.get_children():
		sanitize_materials(child)

# 给 GLB 原有材质补 normal/roughness 贴图，保留原 albedo 配色与多材质分区。
# 按 (材质 id, set_name) 缓存，避免 40 个人物各自复制材质。
# 白模严格对齐 web 版 paintUntexturedBuildings：古镇定位是「粉墙黛瓦木门面」，
# 白模墙用暖米灰泥（plaster）+ 按模型哈希选明快墙色，绝不刷灰砖（灰墙+灰瓦=灰蒙蒙）。
const ENHANCE_SETS: Dictionary = {
	"plaster": "plaster",
	"wood": "wood",
	"stone": "granite_tile",
}

# web 版同款 8 色板（明快墙色），按模型名哈希取色，避免整街同色。
# 古镇偏暖：以米黄/沙棕/暖灰为主，压掉蓝灰/青绿的冷感。
const WHITE_MODEL_WALL_COLORS: Array[Color] = [
	Color(0.80, 0.63, 0.45),  # 陶土暖棕
	Color(0.84, 0.72, 0.50),  # 暖黄
	Color(0.78, 0.74, 0.66),  # 沙棕
	Color(0.70, 0.68, 0.62),  # 暖灰
	Color(0.82, 0.70, 0.56),  # 红棕
	Color(0.86, 0.80, 0.68),  # 米白
]

func _hash_color(p_key: String) -> Color:
	var h: int = 0
	for i in range(p_key.length()):
		h = (h * 31 + p_key.unicode_at(i)) & 0x7FFFFFFF
	return WHITE_MODEL_WALL_COLORS[h % WHITE_MODEL_WALL_COLORS.size()]

func enhance_model(node: Node, set_name: String) -> void:
	if not PBR_SETS.has(set_name) and not ENHANCE_SETS.has(set_name):
		return
	var tex_set: String = str(ENHANCE_SETS.get(set_name, set_name))
	var s: Dictionary = PBR_SETS.get(tex_set, {})
	var normal_tex: Texture2D = texture(str(s.get("normal", "")))
	var rough_tex: Texture2D = texture(str(s.get("rough", "")))
	var wall_col: Color = _hash_color(node.name)
	_enhance_walk(node, normal_tex, rough_tex, set_name, tex_set, wall_col)

func _enhance_walk(node: Node, normal_tex: Texture2D, rough_tex: Texture2D,
		set_name: String, tex_set: String, wall_col: Color) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh != null:
			for i in range(mesh.get_surface_count()):
				var src: Material = mesh.surface_get_material(i)
				if not (src is StandardMaterial3D):
					continue
				# 自带贴图的材质一律不动：人物/动物/带贴图建筑必须保留原配色。
				if (src as StandardMaterial3D).albedo_texture != null:
					continue
				var ck: String = "%d_%s_%s" % [src.get_instance_id(), tex_set, str(wall_col)]
				var enhanced: Material = null
				if _enhanced_cache.has(ck):
					enhanced = _enhanced_cache[ck] as Material
				else:
					var sm: StandardMaterial3D = (src as StandardMaterial3D).duplicate() as StandardMaterial3D
					sm.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
					var s2: Dictionary = PBR_SETS.get(tex_set, {})
					var color_tex: Texture2D = texture(str(s2.get("color", "")))
					if color_tex != null:
						sm.albedo_texture = color_tex
						# 白模墙：暖米灰泥贴图 × 明快墙色（web 版口径），不再叠灰砖。
						# 木构件：木纹贴图 × 浅木色，保留木香不刷墙色。
						if tex_set == "plaster":
							sm.albedo_color = wall_col
						elif tex_set == "wood":
							sm.albedo_color = Color(0.86, 0.80, 0.70, 1.0)
						else:
							sm.albedo_color = Color.WHITE
					if normal_tex != null:
						sm.normal_enabled = true
						sm.normal_texture = normal_tex
						sm.normal_scale = 0.45
					if rough_tex != null:
						sm.roughness_texture = rough_tex
					sm.roughness = 0.88
					sm.metallic = 0.0
					# GLB 自带 UV 是展开图集，直接采样压成纯色 → 世界三平面按米制铺开。
					sm.uv1_triplanar = true
					sm.uv1_world_triplanar = true
					var tile: float = 0.34 if tex_set == "plaster" else 0.38
					sm.uv1_scale = Vector3(tile, tile, tile)
					_enhanced_cache[ck] = sm
					enhanced = sm
				mi.set_surface_override_material(i, enhanced)
	for child in node.get_children():
		_enhance_walk(child, normal_tex, rough_tex, set_name, tex_set, wall_col)

func stats() -> Dictionary:
	return {
		"textures": _tex_cache.size(),
		"materials": _mat_cache.size(),
		"hdri": _hdri_cache.size(),
		"models": _model_cache.size(),
		"enhanced": _enhanced_cache.size(),
		"instances": _instance_count,
	}
