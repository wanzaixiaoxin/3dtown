# ref: GF7, GF8 | GLB 结构探针：递归统计 MeshInstance3D / AABB / 材质 / 贴图
# 用法: Godot --headless --path <project> --script res://tools/probe_models.gd
# 说明: 旧探针用 int 按值传递导致计数恒为 0；本脚本改为返回值递归。
extends SceneTree

const MODEL_DIR: String = "res://assets/models/"

var _mesh_count: int = 0
var _total_triangles: int = 0
var _mat_names: Dictionary = {}
var _tex_names: Dictionary = {}
var _mesh_aabb: AABB = AABB()


func _init() -> void:
	var dir: DirAccess = DirAccess.open(MODEL_DIR)
	if dir == null:
		print("PROBE error: cannot open ", MODEL_DIR)
		quit(1)
		return
	var files: Array[String] = []
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry.ends_with(".glb") and not entry.ends_with(".import"):
			files.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	files.sort()

	print("=== GLB STRUCTURE PROBE ===")
	for file in files:
		_probe_one(file)


func _probe_one(file: String) -> void:
	_mesh_count = 0
	_total_triangles = 0
	_mat_names.clear()
	_tex_names.clear()
	_mesh_aabb = AABB()

	var path: String = MODEL_DIR + file
	var scene: PackedScene = load(path) as PackedScene
	if scene == null:
		print("MODEL ", file, " LOAD_FAIL")
		return
	var root: Node = scene.instantiate()
	_walk(root, Transform3D.IDENTITY)
	var size: Vector3 = _mesh_aabb.size
	var center: Vector3 = _mesh_aabb.position + size * 0.5
	print("MODEL %-30s mesh=%d tri=%d size=(%.2f,%.2f,%.2f) center=(%.2f,%.2f,%.2f) mat=%d tex=%d" % [
		file, _mesh_count, _total_triangles,
		size.x, size.y, size.z, center.x, center.y, center.z,
		_mat_names.size(), _tex_names.size(),
	])
	root.free()


func _walk(node: Node, parent_xform: Transform3D) -> void:
	var xform: Transform3D = parent_xform
	if node is Node3D:
		xform = parent_xform * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		_mesh_count += 1
		var mesh: Mesh = mi.mesh
		if mesh != null:
			_total_triangles += _triangles_of(mesh)
			var a: AABB = mesh.get_aabb()
			var world_a: AABB = xform * a
			if _mesh_count == 1:
				_mesh_aabb = world_a
			else:
				_mesh_aabb = _mesh_aabb.merge(world_a)
		for i in range(mi.get_surface_override_material_count()):
			var m: Material = mi.get_surface_override_material(i)
			if m != null:
				_mat_names[m.get_instance_id()] = m.get_name()
				_collect_tex(m)
		if mesh != null:
			for i in range(mesh.get_surface_count()):
				var m: Material = mesh.surface_get_material(i)
				if m != null:
					_mat_names[m.get_instance_id()] = m.get_name()
					_collect_tex(m)
	for child in node.get_children():
		_walk(child, xform)


func _triangles_of(mesh: Mesh) -> int:
	var arrays: Array = mesh.surface_get_arrays(0)
	if arrays.is_empty():
		return 0
	var idx: Variant = arrays[Mesh.ARRAY_INDEX]
	if idx is Array and not (idx as Array).is_empty():
		return int((idx as Array).size() / 3)
	var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	if verts is Array:
		return int((verts as Array).size() / 3)
	return 0


func _collect_tex(mat: Material) -> void:
	if not (mat is StandardMaterial3D):
		return
	var sm: StandardMaterial3D = mat as StandardMaterial3D
	for prop in ["albedo_texture", "normal_texture", "roughness_texture", "emission_texture"]:
		var tex: Texture2D = sm.get(prop) as Texture2D
		if tex != null:
			_tex_names[tex.get_instance_id()] = tex.get_name()
