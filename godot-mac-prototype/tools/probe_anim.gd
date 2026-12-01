# ref: GF10 | GLB 导入后 AnimationPlayer 结构探针
extends SceneTree
func _init() -> void:
	for f in ["char_male_casual.glb", "Cow.glb"]:
		var s: PackedScene = load("res://assets/models/" + f) as PackedScene
		var n: Node = s.instantiate()
		print("MODEL ", f, " root=", n.name)
		_walk(n, 0)
		n.free()
	quit(0)
func _walk(n: Node, d: int) -> void:
	if n is AnimationPlayer:
		var ap: AnimationPlayer = n as AnimationPlayer
		var list: PackedStringArray = ap.get_animation_list()
		print("  AP name=", n.name, " count=", list.size(), " first=", (list[0] if list.size() > 0 else "EMPTY"))
	for c in n.get_children():
		_walk(c, d + 1)
