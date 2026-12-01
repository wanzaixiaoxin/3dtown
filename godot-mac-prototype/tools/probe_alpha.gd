# ref: GF10 | Godot 4.7 材质 alpha 枚举探针
extends SceneTree
func _init() -> void:
	for c in ClassDB.class_get_integer_constant_list("BaseMaterial3D"):
		if c.contains("ALPHA") or c.contains("TRANSP"):
			print("CONST ", c, "=", ClassDB.class_get_integer_constant("BaseMaterial3D", c))
	var m = StandardMaterial3D.new()
	for p in ["alpha_mode", "transparency", "alpha_scissor_threshold"]:
		print("PROP ", p, "=", ("".join([]) if false else (p in m)), " val=", (str(m.get(p)) if p in m else "N/A"))
	quit(0)
