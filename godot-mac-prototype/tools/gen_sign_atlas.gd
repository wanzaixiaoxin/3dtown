# ref: GF10 | 生成招牌 / 幌旗图集贴图（一次性落盘到 assets/textures，运行时直接 load）
# 用法: Godot --path . res://tools/gen_sign_atlas.tscn
# 运行时用 SubViewport 渲染图集有两个坑：ViewportTexture 在 3D 材质里上下翻转，
# 会取到相邻业态那一行；且导出包不保证视口按预期初始化。落盘成 PNG 最稳。
extends Node

const SIGN_CELL: Vector2 = Vector2(1024.0, 320.0)
const FLAG_CELL: Vector2 = Vector2(512.0, 512.0)
const COLS: int = 2
const ROWS: int = 4

const SHOP_COLORS: Array[Color] = [
	Color(0.6196, 0.2471, 0.1961, 1.0),
	Color(0.2471, 0.4392, 0.3294, 1.0),
	Color(0.3216, 0.4196, 0.6157, 1.0),
	Color(0.3216, 0.4549, 0.2627, 1.0),
	Color(0.5765, 0.3608, 0.2078, 1.0),
	Color(0.6392, 0.4824, 0.2078, 1.0),
	Color(0.2235, 0.4549, 0.4824, 1.0),
	Color(0.4118, 0.3176, 0.5137, 1.0),
]


func _ready() -> void:
	# 每种业态一张独立贴图：图集（2 列 × 4 行）在 3D 材质里寻址会取到相邻行，
	# 独立贴图 UV 恒为 (0,0)-(1,1)，不存在寻址误差。
	for i in range(Config.SHOP_TYPES.size()):
		var sign_img: Image = await _render_one(SIGN_CELL, true, i)
		sign_img.save_png("res://assets/textures/shop_sign_%d.png" % i)
		var flag_img: Image = await _render_one(FLAG_CELL, false, i)
		flag_img.save_png("res://assets/textures/shop_flag_%d.png" % i)
		print("ATLAS ", i, " sign=", sign_img.get_size(), " flag=", flag_img.get_size())
	get_tree().quit(0)


func _render_one(cell: Vector2, is_name: bool, index: int) -> Image:
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(int(cell.x), int(cell.y))
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var font: SystemFont = SystemFont.new()
	font.font_names = PackedStringArray([
		"Songti SC", "STSong", "PingFang SC", "Hiragino Sans GB",
		"Noto Serif CJK SC", "Source Han Serif SC", "SimSun", "Microsoft YaHei",
	])
	font.font_weight = 700
	for i in [index]:
		var origin: Vector2 = Vector2.ZERO
		var accent: Color = SHOP_COLORS[i]
		var bw: float = 20.0 if is_name else 28.0

		var bg: ColorRect = ColorRect.new()
		bg.color = Color(0.169, 0.110, 0.075, 1.0)
		bg.position = origin
		bg.size = cell
		vp.add_child(bg)
		for edge in range(4):
			var bar: ColorRect = ColorRect.new()
			bar.color = accent
			match edge:
				0:
					bar.position = origin
					bar.size = Vector2(cell.x, bw)
				1:
					bar.position = origin + Vector2(0.0, cell.y - bw)
					bar.size = Vector2(cell.x, bw)
				2:
					bar.position = origin
					bar.size = Vector2(bw, cell.y)
				_:
					bar.position = origin + Vector2(cell.x - bw, 0.0)
					bar.size = Vector2(bw, cell.y)
			vp.add_child(bar)
		var inner: ColorRect = ColorRect.new()
		inner.color = Color(0.169, 0.110, 0.075, 1.0)
		inner.position = origin + Vector2(bw, bw)
		inner.size = cell - Vector2(bw, bw) * 2.0
		vp.add_child(inner)

		var lbl: Label = Label.new()
		lbl.text = str(Config.SHOP_NAMES[i]) if is_name else str(Config.SHOP_TYPES[i])
		lbl.add_theme_font_override("font", font)
		lbl.add_theme_font_size_override("font_size", 164 if is_name else 336)
		lbl.add_theme_color_override("font_color", Color(0.949, 0.875, 0.706, 1.0))
		lbl.add_theme_color_override("font_outline_color", Color(0.10, 0.06, 0.04, 1.0))
		lbl.add_theme_constant_override("outline_size", 10)
		lbl.position = origin
		lbl.size = cell
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		vp.add_child(lbl)

	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	vp.queue_free()
	return img
