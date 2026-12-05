# ref: GF6 | 程序化 NPC：店主/访客/行旅 + 流动池 + 动物/小型兽，waypoint 线性移动
# 引擎: Godot 4.7.2-stable | 按 GDD 13.2 裁剪：不用 FBX/骨骼，全部程序化低模
# 6 组 MultiMesh（身体暖/冷、头、四肢、动物、小型兽），每帧只更新 instance transform
extends Node3D

@onready var _node_body_warm: MultiMeshInstance3D = $BodyWarm
@onready var _node_body_cool: MultiMeshInstance3D = $BodyCool
@onready var _node_heads: MultiMeshInstance3D = $Heads
@onready var _node_limbs: MultiMeshInstance3D = $Limbs
@onready var _node_animals: MultiMeshInstance3D = $Animals
@onready var _node_smalls: MultiMeshInstance3D = $Smalls
@onready var _real_humans: Node3D = $RealHumans
@onready var _real_animals: Node3D = $RealAnimals

# 近景真实模型上限：每个 GLB 多 surface，20 人 ≈ 120 DC；其余仍走 MultiMesh
const REAL_HUMAN_LIMIT: int = 20
const ANIMAL_MODEL_POOL: Array[String] = [
	"Cow.glb", "Sheep.glb", "Pig.glb", "Horse.glb", "Pug.glb",
	"animal_fox.glb", "animal_bird.glb",
]
const ANIMAL_TARGET_H: Array[float] = [1.50, 1.10, 1.00, 1.80, 0.45, 0.60, 0.35]

const HIDDEN: float = 0.0001
const MAX_DELTA: float = 0.05
const PARTS_PER_CRITTER: int = 6
# 店门口站位：必须在店铺占位框（x 7.1~12.9）之外的街面上，
# 旧值 SHOP_X_OFFSET=10.1 落在店铺体内，店主一出生就被占位判定卡死。
const DOOR_X: float = 5.6

# 四城门（与网页版 town.config.json 一致）
const GATES = [
	Vector2(0.0, 258.5), Vector2(0.0, -258.5),
	Vector2(258.5, 0.0), Vector2(-258.5, 0.0),
]

# 农场动物 / 小型兽的常驻区域
const ANIMAL_HOMES = [
	Vector2(20.0, -20.0), Vector2(-20.0, -20.0),
	Vector2(14.0, -22.0), Vector2(-14.0, -22.0),
	Vector2(22.0, 8.0), Vector2(-22.0, 10.0),
	Vector2(18.0, 20.0), Vector2(-18.0, 18.0),
]
const SMALL_HOMES = [
	Vector2(6.0, 10.0), Vector2(-10.0, 6.0),
	Vector2(24.0, -6.0), Vector2(-24.0, -10.0),
]

var _humans: Array[Dictionary] = []
var _critters: Array[Dictionary] = []
var _mm_body_warm: MultiMesh = null
var _mm_body_cool: MultiMesh = null
var _mm_heads: MultiMesh = null
var _mm_limbs: MultiMesh = null
var _mm_animals: MultiMesh = null
var _mm_smalls: MultiMesh = null
var _time: float = 0.0
var _night_target: float = 0.0
var _night_amount: float = 0.0
var _speed_scale: float = 1.0
var _spawn_timer: float = 0.0
# 索引 -> {node, file, offset, scale}；offset 为 GLB 底部对齐补偿
var _human_nodes: Dictionary = {}
var _critter_nodes: Dictionary = {}
# AnimationPlayer 实例 id -> {idle, walk}，避免每帧遍历 44 个片段
var _anim_cache: Dictionary = {}


func _ready() -> void:
	GameState.time_changed.connect(_on_time_changed)
	_night_target = 1.0 if GameState.current_time == "night" else 0.0
	_night_amount = _night_target
	_speed_scale = 1.0 - _night_amount * (1.0 - Config.NPC_NIGHT_SPEED_SCALE)

	_build_multimeshes()
	_build_humans()
	_build_critters()
	_build_real_npcs()
	_render_humans()
	_render_critters()

# ---------------------------------------------------------------------------
# 真实 GLB NPC：近景人物轮换 3 套角色模型，动物轮换 7 种，PBR 保留原配色
# ---------------------------------------------------------------------------
func _build_real_npcs() -> void:
	if _real_humans == null or _real_animals == null:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 909
	var n: int = mini(REAL_HUMAN_LIMIT, _humans.size())
	for i in range(n):
		var h: Dictionary = _humans[i]
		var file: String = Assets.HUMAN_MODELS[rng.randi_range(0, Assets.HUMAN_MODELS.size() - 1)]
		var target_h: float = 1.72 * float(h["scale"])
		# pbr_set 传空：人物必须保留 GLB 自带贴图与配色，
		# 旧实现传 "plaster" 会把角色 albedo 覆盖成米色墙面、normal 换成墙面法线。
		var node: Node3D = Assets.instance_model(file, _real_humans,
			Vector3(float(h["pos"].x), Config.GROUND_Y, float(h["pos"].y)),
			float(h["yaw"]), target_h, "")
		if node == null:
			continue
		node.name = "RealHuman_%d" % i
		var s: float = target_h / maxf(Assets.native_height(file), 0.001)
		var off: float = Assets.native_min_y(file) * s
		var ap: AnimationPlayer = node.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_human_nodes[i] = {"node": node, "file": file, "offset": off, "anim": ap, "scale": s}
		_play_cached_anim(ap, false)

	for idx in range(_critters.size()):
		var c: Dictionary = _critters[idx]
		var pick: int
		if str(c["kind"]) == "small":
			pick = 4 + (idx % 3)
		else:
			pick = idx % 4
		var afile: String = ANIMAL_MODEL_POOL[pick]
		var ah: float = ANIMAL_TARGET_H[pick] * float(c["scale"])
		var anode: Node3D = Assets.instance_model(afile, _real_animals,
			Vector3(float(c["pos"].x), Config.GROUND_Y, float(c["pos"].y)),
			float(c["yaw"]), ah, "")
		if anode == null:
			continue
		anode.name = "RealAnimal_%d" % idx
		var ascale: float = ah / maxf(Assets.native_height(afile), 0.001)
		var aoff: float = Assets.native_min_y(afile) * ascale
		var aap: AnimationPlayer = anode.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_critter_nodes[idx] = {"node": anode, "file": afile, "offset": aoff, "anim": aap, "scale": ascale}
		_play_cached_anim(aap, false)
	print("NPC real_humans=", _human_nodes.size(), " real_animals=", _critter_nodes.size())


# GLB 自带 Idle/Walk/Run 动画（FBX 转换保留）；按移动状态切换，避免 T-pose 僵尸感
# 关键：GLB 内有两套动画，Armature|* 那套手臂旋转轨道只有 1 个关键帧且等于绑定姿势，
# 播了也还是 T-pose；只有 HumanArmature|Man_*/Female_* 才有真实关键帧。必须筛选。
func _clip_is_real(an: Animation) -> bool:
	if an == null:
		return false
	# 退化片段只有 1~2 条骨骼轨道有多个关键帧；真动画至少 3 条
	var moving: int = 0
	for t in range(an.get_track_count()):
		if an.track_get_type(t) == Animation.TYPE_ROTATION_3D and an.track_get_key_count(t) >= 2:
			moving += 1
			if moving >= 3:
				return true
	return false

# 骨架所属节点名（HumanArmature）。GLB 里真动画的片段名以它为前缀，
# 退化的 Armature|* 片段不是，必须优先按前缀选。
func _armature_name(ap: AnimationPlayer) -> String:
	var root: Node = ap.get_node_or_null(ap.root_node)
	if root == null:
		return ""
	var sk: Skeleton3D = root.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null or sk.get_parent() == null:
		return ""
	return str(sk.get_parent().name)

func _anim_gender(ap: AnimationPlayer) -> String:
	var root: Node = ap.get_node_or_null(ap.root_node)
	if root == null:
		return ""
	var stack: Array = [root]
	while not stack.is_empty():
		var x: Node = stack.pop_back()
		if x is MeshInstance3D and x.name.to_lower().contains("female"):
			return "female"
		for c in x.get_children():
			stack.append(c)
	return "male"

func _play_cached_anim(ap: AnimationPlayer, moving: bool) -> void:
	if ap == null:
		return
	var key: int = ap.get_instance_id()
	if not _anim_cache.has(key):
		var valid: Array[String] = []
		var fallback: Array[String] = []
		var has_gender: bool = false
		for a in ap.get_animation_list():
			var low: String = a.to_lower()
			if low.contains("death") or low.contains("armatureaction") or low.contains("plane"):
				continue
			fallback.append(a)
			if not _clip_is_real(ap.get_animation(a)):
				continue
			valid.append(a)
			if low.contains("man_") or low.contains("female_"):
				has_gender = true
		# animal_bird / animal_fox 的片段只有 1~2 条骨骼轨道有多个关键帧，
		# 过不了「真动画」判定 → 角色完全静止。动物退而求其次用任意可用片段。
		if valid.is_empty():
			valid = fallback
		var gender: String = _anim_gender(ap) if has_gender else ""
		var arm: String = _armature_name(ap)
		var idle: String = ""
		var walk: String = ""
		var run: String = ""
		# 两轮：先只认「片段名前缀 = 骨架节点名」的真动画，再退回通用有效片段
		for pass_index in range(2):
			for a in valid:
				var low2: String = a.to_lower()
				if pass_index == 0 and (arm == "" or not a.begins_with(arm + "|")):
					continue
				if gender == "female" and not low2.contains("female"):
					continue
				if gender == "male" and low2.contains("female"):
					continue
				if idle == "" and low2.contains("idle"):
					idle = a
				if walk == "" and low2.contains("walk"):
					walk = a
				if run == "" and low2.contains("run"):
					run = a
			if idle != "":
				break
		if walk == "":
			walk = run
		if idle == "" and not valid.is_empty():
			idle = valid[0]
		_anim_cache[key] = {"idle": idle, "walk": walk}
		print("NPC anim model=", ap.get_node_or_null(ap.root_node).name if ap.get_node_or_null(ap.root_node) != null else "?",
			" gender=", gender, " valid=", valid.size(), " idle=", idle, " walk=", walk)
	var entry: Dictionary = _anim_cache[key]
	var target: String = str(entry["walk"]) if (moving and str(entry["walk"]) != "") else str(entry["idle"])
	if target == "":
		return
	# FBX 转出的片段 loop_mode 全是 NONE，播完骨骼回 rest 姿势。强制循环。
	var an: Animation = ap.get_animation(target)
	if an != null and an.loop_mode == Animation.LOOP_NONE:
		an.loop_mode = Animation.LOOP_LINEAR
	if ap.current_animation != target:
		ap.play(target)


func _sync_real_human(h: Dictionary, info: Dictionary) -> void:
	var node: Node3D = info["node"] as Node3D
	if node == null:
		return
	if not bool(h["active"]):
		node.visible = false
		return
	node.visible = true
	_play_cached_anim(info.get("anim") as AnimationPlayer, bool(h["moving"]))
	var pos: Vector2 = h["pos"]
	var yaw: float = float(h["yaw"])
	var s: float = float(h["scale"])
	var model_s: float = float(info.get("scale", 1.0))
	var bob: float = 0.0
	var sway: float = 0.0
	if bool(h["moving"]):
		bob = absf(sin(_time * 7.0 + float(h["phase"]))) * 0.045 * s
		sway = sin(_time * 7.0 + float(h["phase"])) * 0.035
	# 必须带上模型缩放：旧实现每帧用未缩放 basis 覆盖 transform，
	# instance_model 设好的缩放被丢弃，人物以 4.84m 原生高度渲染（巨人）。
	var basis: Basis = (Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, sway)).scaled(
		Vector3(model_s, model_s, model_s))
	node.transform = Transform3D(basis, Vector3(
		pos.x, Config.GROUND_Y - float(info["offset"]) + bob, pos.y))


func _sync_real_critter(c: Dictionary, info: Dictionary, idx: int) -> void:
	var node: Node3D = info["node"] as Node3D
	if node == null:
		return
	_play_cached_anim(info.get("anim") as AnimationPlayer, bool(c["moving"]))
	var pos: Vector2 = c["pos"]
	var bob: float = 0.0
	if bool(c["moving"]):
		bob = absf(sin(_time * 8.0 + float(c["phase"]))) * 0.025
	var cs: float = float(info.get("scale", 1.0))
	node.transform = Transform3D(
		Basis(Vector3.UP, float(c["yaw"])).scaled(Vector3(cs, cs, cs)),
		Vector3(pos.x, Config.GROUND_Y - float(info["offset"]) + bob, pos.y))


func _on_time_changed(_preset: String) -> void:
	_night_target = 1.0 if GameState.current_time == "night" else 0.0


func _new_material(color: Color, roughness: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = 0.0
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _new_multimesh(mesh: Mesh, count: int) -> MultiMesh:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	return mm


func _build_multimeshes() -> void:
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE

	var keeper_n: int = mini(Config.NPC_KEEPER_COUNT, Config.NPC_VILLAGER_COUNT)
	var traveler_n: int = maxi(0, Config.NPC_VILLAGER_COUNT - Config.NPC_TRAVELER_FROM)
	var warm_n: int = Config.NPC_VILLAGER_COUNT - traveler_n
	var cool_n: int = traveler_n + Config.NPC_FLOW_POOL
	var human_n: int = warm_n + cool_n

	_mm_body_warm = _new_multimesh(box, warm_n)
	_node_body_warm.multimesh = _mm_body_warm
	_node_body_warm.material_override = _new_material(Config.COL_WOOD, 0.9)

	_mm_body_cool = _new_multimesh(box, cool_n)
	_node_body_cool.multimesh = _mm_body_cool
	_node_body_cool.material_override = _new_material(Config.COL_GLASS, 0.8)

	_mm_heads = _new_multimesh(box, human_n)
	_node_heads.multimesh = _mm_heads
	_node_heads.material_override = _new_material(Color(0.86, 0.72, 0.58, 1.0), 0.95)

	_mm_limbs = _new_multimesh(box, human_n * 4)
	_node_limbs.multimesh = _mm_limbs
	_node_limbs.material_override = _new_material(Color(0.22, 0.21, 0.24, 1.0), 0.95)

	_mm_animals = _new_multimesh(box, Config.NPC_ANIMAL_COUNT * PARTS_PER_CRITTER)
	_node_animals.multimesh = _mm_animals
	_node_animals.material_override = _new_material(Color(0.58, 0.46, 0.36, 1.0), 1.0)

	_mm_smalls = _new_multimesh(box, Config.NPC_SMALL_COUNT * PARTS_PER_CRITTER)
	_node_smalls.multimesh = _mm_smalls
	_node_smalls.material_override = _new_material(Color(0.74, 0.52, 0.30, 1.0), 1.0)


func _gate_in(gate_index: int, inset: float) -> Vector2:
	var gate: Vector2 = GATES[gate_index % GATES.size()]
	return gate - Vector2(signf(gate.x), signf(gate.y)) * inset


func _street_z(slot: int) -> float:
	var slots: int = maxi(Config.SHOP_Z_POSITIONS - 1, 1)
	var t: float = clampf(float(slot) / float(slots), 0.0, 1.0)
	return Config.ARCADE_Z_START + t * (Config.ARCADE_Z_END - Config.ARCADE_Z_START)


func _add_human(role: String, warm: bool, pos: Vector2, wps: Array, speed: float, body_idx: int, index: int) -> void:
	_humans.append({
		"role": role,
		"warm": warm,
		"pos": pos,
		"wps": wps,
		"wp": 0,
		"dwell": randf_range(0.0, 0.5),
		"yaw": 0.0,
		"speed": speed,
		"scale": 0.94 + float(index % 5) * 0.03,
		"phase": float(index) * 1.37,
		"moving": false,
		"active": true,
		"body_idx": body_idx,
		"head_idx": index,
		"limb_base": index * 4,
	})


func _set_traveler_route(h: Dictionary, index: int) -> void:
	var gi: int = (index + int(_time * 0.13)) % GATES.size()
	var exit_i: int = (gi + 1 + index % 3) % GATES.size()
	var start: Vector2 = _gate_in(gi, 8.0)
	var exit: Vector2 = _gate_in(exit_i, 8.0)
	h["pos"] = start
	h["wps"] = [start, Vector2(0.0, 0.0), exit]
	h["wp"] = 0
	h["active"] = true
	h["dwell"] = 0.0


func _set_flow_route(h: Dictionary, index: int) -> void:
	var gi: int = (index * 3 + int(_time * 0.21)) % GATES.size()
	var exit_i: int = (gi + 2 + index % 2) % GATES.size()
	var start: Vector2 = _gate_in(gi, 6.0)
	var shop: Vector2 = Vector2(
		DOOR_X if index % 2 == 0 else -DOOR_X,
		_street_z(2 + (index * 3) % maxi(Config.SHOP_Z_POSITIONS - 4, 1)),
	)
	h["pos"] = start
	h["wps"] = [start, shop, _gate_in(exit_i, 6.0)]
	h["wp"] = 0
	h["active"] = true
	h["dwell"] = 0.0


func _build_humans() -> void:
	_humans = []
	var warm_cursor: int = 0
	var cool_cursor: int = 0
	var keeper_n: int = mini(Config.NPC_KEEPER_COUNT, Config.NPC_VILLAGER_COUNT)
	var traveler_n: int = maxi(0, Config.NPC_VILLAGER_COUNT - Config.NPC_TRAVELER_FROM)

	for i in range(Config.NPC_VILLAGER_COUNT):
		if i < keeper_n:
			# 店主：店铺门口小幅走动，朝向步行街
			var slot: int = int(round(float(i + 1) * float(Config.SHOP_Z_POSITIONS) / float(keeper_n + 1)))
			var z: float = _street_z(slot)
			var x: float = DOOR_X if i % 2 == 0 else -DOOR_X
			var door: Vector2 = Vector2(x, z)
			var yaw: float = -PI * 0.5 if x > 0.0 else PI * 0.5
			_add_human("keeper", true, door, [door + Vector2(-1.0, -0.5), door + Vector2(1.0, 0.5)],
				Config.NPC_SPEED * 0.45, warm_cursor, i)
			var h: Dictionary = _humans[_humans.size() - 1]
			h["yaw"] = yaw
			warm_cursor += 1
		elif i < Config.NPC_TRAVELER_FROM:
			# 访客：沿步行街 z 轴来回
			var x: float = 1.6 if i % 2 == 0 else -1.6
			var z: float = _street_z(3 + (i * 5) % maxi(Config.SHOP_Z_POSITIONS - 6, 1))
			var a: Vector2 = Vector2(x, Config.ARCADE_Z_START + 2.0)
			var b: Vector2 = Vector2(x, Config.ARCADE_Z_END - 2.0)
			_add_human("visitor", true, Vector2(x, z), [a, b], Config.NPC_SPEED, warm_cursor, i)
			warm_cursor += 1
		else:
			# 行旅：四门进出，穿过中心后可换门离开
			var h: Dictionary = {}
			_add_human("traveler", false, Vector2.ZERO, [], Config.NPC_SPEED * 1.1, cool_cursor, i)
			h = _humans[_humans.size() - 1]
			_set_traveler_route(h, i)
			cool_cursor += 1

	# 流动人口池：22 个实例，初始 14 个在途，其余休眠后由生成器唤醒
	for k in range(Config.NPC_FLOW_POOL):
		var index: int = Config.NPC_VILLAGER_COUNT + k
		_add_human("flow", false, Vector2.ZERO, [], Config.NPC_SPEED, cool_cursor, index)
		var h: Dictionary = _humans[_humans.size() - 1]
		_set_flow_route(h, index)
		if k >= Config.NPC_FLOW_INITIAL:
			h["active"] = false
		cool_cursor += 1


func _build_critters() -> void:
	_critters = []
	for i in range(Config.NPC_ANIMAL_COUNT):
		var home: Vector2 = ANIMAL_HOMES[i % ANIMAL_HOMES.size()]
		_critters.append({
			"kind": "animal",
			"idx": i,
			"pos": home,
			"home": home,
			"target": home + Vector2(1.0, 0.0),
			"yaw": 0.0,
			"speed": 0.45 + float(i % 4) * 0.06,
			"radius": 5.0 + float(i % 3) * 1.5,
			"scale": 1.0,
			"phase": float(i) * 0.9,
			"dwell": randf_range(0.0, 1.0),
			"moving": false,
		})
	for i in range(Config.NPC_SMALL_COUNT):
		var home: Vector2 = SMALL_HOMES[i % SMALL_HOMES.size()]
		_critters.append({
			"kind": "small",
			"idx": i,
			"pos": home,
			"home": home,
			"target": home + Vector2(0.8, 0.6),
			"yaw": 0.0,
			"speed": 0.5 + float(i % 3) * 0.08,
			"radius": 6.0 + float(i % 2) * 2.0,
			"scale": 0.55,
			"phase": float(i) * 1.1,
			"dwell": randf_range(0.0, 1.0),
			"moving": false,
		})


func _write(mm: MultiMesh, index: int, pos: Vector3, size: Vector3, yaw: float) -> void:
	# 先缩放再旋转（局部缩放）；Basis.scaled() 是全局轴缩放，旋转后长宽会错位
	var basis: Basis = Basis(Vector3.UP, yaw) * Basis.from_scale(size)
	mm.set_instance_transform(index, Transform3D(basis, pos))


func _hide(mm: MultiMesh, index: int) -> void:
	mm.set_instance_transform(index, Transform3D(
		Basis().scaled(Vector3(HIDDEN, HIDDEN, HIDDEN)),
		Vector3(0.0, -1000.0, 0.0),
	))


func _move_human(h: Dictionary, dt: float, index: int) -> void:
	if h["dwell"] > 0.0:
		h["dwell"] = float(h["dwell"]) - dt
		h["moving"] = false
		return
	var wps: Array = h["wps"]
	if wps.is_empty():
		h["moving"] = false
		return
	var target: Vector2 = wps[int(h["wp"])]
	var to: Vector2 = target - h["pos"]
	var dist: float = to.length()
	var step: float = float(h["speed"]) * _speed_scale * dt
	if dist <= maxf(step, 0.25):
		h["pos"] = target
		h["wp"] = (int(h["wp"]) + 1) % wps.size()
		if int(h["wp"]) == 0:
			if str(h["role"]) == "traveler":
				_set_traveler_route(h, index)
			elif str(h["role"]) == "flow":
				h["active"] = false
				h["dwell"] = randf_range(1.0, 2.0)
			else:
				h["dwell"] = randf_range(0.3, 0.9)
		else:
			h["dwell"] = randf_range(0.2, 0.7)
		h["moving"] = false
		return
	var dir: Vector2 = to / dist
	var next_pos: Vector2 = h["pos"] + dir * step
	# 占位避障：只避让建筑/树/店铺（occupied），道路与步行街廊道（reserved）可以走。
	# 旧实现用 is_free 会把 reserved 也算成阻挡，步行街上的 NPC 全部原地卡死。
	var body_box: AABB = Placement.box_at(
		Vector3(next_pos.x, Config.GROUND_Y + 0.9, next_pos.y),
		Vector3(0.7, 1.8, 0.7))
	if not Placement.is_free_actor(body_box):
		var axis_x: Vector2 = h["pos"] + Vector2(dir.x * step, 0.0)
		var axis_z: Vector2 = h["pos"] + Vector2(0.0, dir.y * step)
		if Placement.is_free_actor(Placement.box_at(
				Vector3(axis_x.x, Config.GROUND_Y + 0.9, axis_x.y),
				Vector3(0.7, 1.8, 0.7))):
			next_pos = axis_x
		elif Placement.is_free_actor(Placement.box_at(
				Vector3(axis_z.x, Config.GROUND_Y + 0.9, axis_z.y),
				Vector3(0.7, 1.8, 0.7))):
			next_pos = axis_z
		else:
			# 被建筑挡住：跳过当前路点，避免永久顶墙
			h["wp"] = (int(h["wp"]) + 1) % wps.size()
			h["moving"] = false
			return
	h["pos"] = next_pos
	h["yaw"] = atan2(dir.x, dir.y)
	h["moving"] = true


func _move_critter(c: Dictionary, dt: float) -> void:
	if c["dwell"] > 0.0:
		c["dwell"] = float(c["dwell"]) - dt
		c["moving"] = false
		return
	var to: Vector2 = c["target"] - c["pos"]
	var dist: float = to.length()
	var step: float = float(c["speed"]) * _speed_scale * dt
	if dist <= maxf(step, 0.2):
		var offset: Vector2 = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
		if offset.length() < 0.001:
			offset = Vector2.RIGHT
		c["target"] = c["home"] + offset.normalized() * randf_range(0.5, float(c["radius"]))
		c["dwell"] = randf_range(0.2, 1.2)
		c["moving"] = false
		return
	var dir: Vector2 = to / dist
	var next_pos: Vector2 = c["pos"] + dir * step
	var animal_box: AABB = Placement.box_at(
		Vector3(next_pos.x, Config.GROUND_Y + 0.4, next_pos.y),
		Vector3(0.9, 0.8, 1.3))
	if not Placement.is_free_actor(animal_box):
		# 撞到占位就换一个随机目标，不穿模
		var offset: Vector2 = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
		if offset.length() < 0.001:
			offset = Vector2.RIGHT
		c["target"] = c["home"] + offset.normalized() * randf_range(0.5, float(c["radius"]))
		c["moving"] = false
		return
	c["pos"] = next_pos
	c["yaw"] = atan2(dir.x, dir.y)
	c["moving"] = true


func _update_flow_spawner(dt: float) -> void:
	_spawn_timer -= dt
	if _spawn_timer > 0.0:
		return
	_spawn_timer = randf_range(1.0, 2.0)
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		if str(h["role"]) == "flow" and not bool(h["active"]):
			_set_flow_route(h, i)
			return


func _render_humans() -> void:
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		var warm: bool = bool(h["warm"])
		var mm: MultiMesh = _mm_body_warm if warm else _mm_body_cool
		var bi: int = int(h["body_idx"])
		var hi: int = int(h["head_idx"])
		var lb: int = int(h["limb_base"])
		# 近景 GLB 人物：隐藏对应 MultiMesh 实例，避免两套躯体重叠穿模
		if _human_nodes.has(i):
			_sync_real_human(h, _human_nodes[i])
			_hide(mm, bi)
			_hide(_mm_heads, hi)
			for k in range(4):
				_hide(_mm_limbs, lb + k)
			continue
		if not bool(h["active"]):
			_hide(mm, bi)
			_hide(_mm_heads, hi)
			for k in range(4):
				_hide(_mm_limbs, lb + k)
			continue

		var s: float = float(h["scale"])
		var pos: Vector2 = h["pos"]
		var yaw: float = float(h["yaw"])
		var forward: Vector2 = Vector2(sin(yaw), cos(yaw))
		var right: Vector2 = Vector2(cos(yaw), -sin(yaw))
		var swing: float = sin(_time * 6.5 + float(h["phase"])) * (0.13 * s if bool(h["moving"]) else 0.0)

		_write(mm, bi, Vector3(pos.x, 0.80 * s, pos.y), Vector3(0.46 * s, 0.76 * s, 0.30 * s), yaw)
		_write(_mm_heads, hi, Vector3(pos.x, 1.34 * s, pos.y), Vector3(0.30 * s, 0.32 * s, 0.30 * s), yaw)

		var arm_l: Vector2 = pos + right * (-0.31 * s) + forward * swing
		var arm_r: Vector2 = pos + right * (0.31 * s) - forward * swing
		var leg_l: Vector2 = pos + right * (-0.14 * s) - forward * swing
		var leg_r: Vector2 = pos + right * (0.14 * s) + forward * swing
		_write(_mm_limbs, lb, Vector3(arm_l.x, 0.90 * s, arm_l.y), Vector3(0.13 * s, 0.52 * s, 0.13 * s), yaw)
		_write(_mm_limbs, lb + 1, Vector3(arm_r.x, 0.90 * s, arm_r.y), Vector3(0.13 * s, 0.52 * s, 0.13 * s), yaw)
		_write(_mm_limbs, lb + 2, Vector3(leg_l.x, 0.29 * s, leg_l.y), Vector3(0.15 * s, 0.56 * s, 0.15 * s), yaw)
		_write(_mm_limbs, lb + 3, Vector3(leg_r.x, 0.29 * s, leg_r.y), Vector3(0.15 * s, 0.56 * s, 0.15 * s), yaw)


func _render_critters() -> void:
	for idx in range(_critters.size()):
		var c: Dictionary = _critters[idx]
		var mm: MultiMesh = _mm_animals if str(c["kind"]) == "animal" else _mm_smalls
		var base: int = int(c["idx"]) * PARTS_PER_CRITTER
		# 真实 GLB 动物：隐藏程序化 6 部件，避免穿模
		if _critter_nodes.has(idx):
			_sync_real_critter(c, _critter_nodes[idx], idx)
			for k in range(PARTS_PER_CRITTER):
				_hide(mm, base + k)
			continue
		var s: float = float(c["scale"])
		var pos: Vector2 = c["pos"]
		var yaw: float = float(c["yaw"])
		var forward: Vector2 = Vector2(sin(yaw), cos(yaw))
		var right: Vector2 = Vector2(cos(yaw), -sin(yaw))
		var swing: float = sin(_time * 7.0 + float(c["phase"])) * (0.09 * s if bool(c["moving"]) else 0.0)

		_write(mm, base, Vector3(pos.x, 0.52 * s, pos.y), Vector3(0.90 * s, 0.55 * s, 1.30 * s), yaw)
		var head: Vector2 = pos + forward * (0.82 * s)
		_write(mm, base + 1, Vector3(head.x, 0.74 * s, head.y), Vector3(0.42 * s, 0.42 * s, 0.42 * s), yaw)
		var legs: Array[Vector2] = [
			pos + right * (-0.32 * s) + forward * (0.42 * s + swing),
			pos + right * (0.32 * s) + forward * (0.42 * s - swing),
			pos + right * (-0.32 * s) - forward * (0.42 * s - swing),
			pos + right * (0.32 * s) - forward * (0.42 * s + swing),
		]
		for k in range(4):
			var leg: Vector2 = legs[k]
			_write(mm, base + 2 + k, Vector3(leg.x, 0.24 * s, leg.y), Vector3(0.16 * s, 0.46 * s, 0.16 * s), yaw)


func _process(delta: float) -> void:
	var dt: float = minf(delta, MAX_DELTA)
	_time += dt
	_night_amount += (_night_target - _night_amount) * minf(1.0, dt * 2.5)
	_speed_scale = 1.0 - _night_amount * (1.0 - Config.NPC_NIGHT_SPEED_SCALE)

	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		if bool(h["active"]):
			_move_human(h, dt, i)
	_update_flow_spawner(dt)
	for c in _critters:
		_move_critter(c, dt)
	_render_humans()
	_render_critters()
