# ref: GF7 | HDRI 加载探针（--script 模式无 Autoload，直接读路径）
# 用法: Godot --headless --path <project> --script res://tools/probe_hdri.gd
extends SceneTree

const HDRI_DIR: String = "res://assets/hdri/"
const FILES: Array[String] = [
	"spruit_sunrise.hdr", "kloppenheim_06_puresky.hdr",
	"sunset_jhbcentral.hdr", "dikhololo_night.hdr",
]

func _init() -> void:
	for file in FILES:
		var path: String = HDRI_DIR + file
		var exists: bool = ResourceLoader.exists(path)
		var tex: Texture2D = load(path) as Texture2D if exists else null
		print("HDRI ", file, " exists=", exists,
			" texture=", (str(tex.get_size()) if tex != null else "NULL"))
	quit(0)
