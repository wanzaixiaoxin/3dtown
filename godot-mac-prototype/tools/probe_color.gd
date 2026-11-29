# ref: GF10 | 验证 MultiMesh instance color 接入 albedo 的正确属性
extends SceneTree

func _init() -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	for prop in ["vertex_color_use_as_albedo", "vertex_color_is_srgb", "use_vertex_color"]:
		print("PROP ", prop, " exists=", "".join([]) if false else (prop in mat),
			" value=", (str(mat.get(prop)) if prop in mat else "N/A"))
	var mm: MultiMesh = MultiMesh.new()
	print("MULTIMESH use_colors=", "use_colors" in mm, " value=", mm.get("use_colors"))
	quit(0)
