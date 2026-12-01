# ref: GF10 | 验证 GLB Idle 动画是否真正驱动骨骼
extends Node
func _ready() -> void:
	var s: PackedScene = load("res://assets/models/char_male_casual.glb") as PackedScene
	var n: Node3D = s.instantiate() as Node3D
	add_child(n)
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var sk: Skeleton3D = n.find_child("Skeleton3D", true, false) as Skeleton3D
	print("ANIMPROBE ap=", (ap != null), " skel=", (sk != null), " bones=", (sk.get_bone_count() if sk else 0))
	if ap == null or sk == null:
		get_tree().quit(0)
		return
	var target: String = ""
	for a in ap.get_animation_list():
		if a.to_lower().contains("idle"):
			target = a
			break
	print("ANIMPROBE target=", target, " len=", ap.get_animation(target).length)
	ap.play(target)
	var b: int = mini(5, sk.get_bone_count() - 1)
	print("ANIMPROBE before bone", b, "=", sk.get_bone_pose(b))
	await get_tree().create_timer(1.2).timeout
	print("ANIMPROBE after  bone", b, "=", sk.get_bone_pose(b), " playing=", ap.is_playing(), " cur=", ap.current_animation)
	get_tree().quit(0)
