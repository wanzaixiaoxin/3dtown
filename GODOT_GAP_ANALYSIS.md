# Godot 版与网页版差距诊断（2026-11-29）

> 触发：用户反馈「距离 web 版本差距很远，还都是几何图形，各种穿模，人物、动物、植物、车辆、交通、灯光、建筑全面不足」。
> 本轮为**诊断 + 修复方案**，不改代码。所有数字来自实际文件核对，非估算。

## 1. 结论摘要

用户反馈成立，且比表面更严重：**这不是"细节不足"，是资产层与避让层完全没移植**。

| 维度 | 网页版 | Godot 版 | 差距 |
|---|---|---|---|
| 3D 模型 | 37 个 FBX（12MB），含 8 个人物/6 种动物/20+ 建筑 | **0 个** | 全部几何图形替代 |
| 贴图 | 52 张 JPG（1.6MB），PBR 三通道 | **0 张** | 纯色材质 |
| HDRI | 8 张 HDR（5.7MB） | **0 张** | 纯色天空 |
| 避让/碰撞 | `colliders` 数组 + `scenery.exclusion` 遮罩 | **0 条共享数据** | 直接导致穿模 |
| 自定义 shader | 6 处（风摆/水波/粒子/车灯） | 0 | 静态表现 |

Godot 版 draw call 96、72fps 达标，但**达标的是"几何骨架"，不是"城市"**。P2 的"功能等价"标准在这个反馈下需要上调为"视觉等价"。

## 2. 适用口径

- 依据：`assets/` 实测文件清单、`godot-mac-prototype/` 全量 grep、`ground.gd`/`city.gd`/`npc.gd`/`traffic.gd`/`scenery.gd` 的 y 基准核对。
- 引擎事实：Godot 4.7.2 不支持 FBX 直接导入（用 ufbx 需 4.3+ 且实验性），**必须先转 glTF/GLB**。
- 未核验：GLB 转换后的骨骼动画Compatibility、42MB 资产对 16GB 内存的峰值影响——需原型实测。

## 3. 根因归类

### 3.1 P0：资产层缺失（决定"是不是几何图形"）

证据：

```
web版 assets/: 37 fbx + 52 jpg + 8 hdr ≈ 42MB
Godot版引用:   grep load/preload/.fbx/.glb/.png → 仅 main.tscn 一处，零资产
App 包内:      find .app -name '*.png|jpg|hdr|fbx|glb' → 空
```

后果：人物=盒子拼接、动物=盒子拼接、建筑=盒子、树=圆柱+球、车辆=盒子、水面=纯色圆盘、天空=纯色背景。**这是"表示"，不是"表现"**。

### 3.2 P0：避让层缺失（决定"穿不穿模"）

证据——网页版有两套互斥机制，Godot 版都没有：

| 机制 | 网页版 | Godot 版 |
|---|---|---|
| `colliders` AABB | 每栋建筑/店铺/道具注册占位，玩家/车/NPC 共享 | 无，各模块独立随机撒点 |
| `scenery.exclusion` | 36 条配置声明树/石/花避让区 | 无，`scenery.gd` 用 `site` 硬编码点位 |

代码层穿模源（实测 y 基准冲突）：

| 对象 | y 基准 | 冲突 |
|---|---|---|
| 地面 | -0.02 | — |
| 道路 | 0.03 / 0.031 | 与广场 0.05、铺装 0.07 叠层错乱 |
| 广场圆盘 | 0.05 | 与道路同区域 |
| 步行街铺装 | 0.07 | 与道路重叠 |
| 池塘水面 | 0.16 | 高于道路 0.09m，边缘硬切 |
| NPC 身体 | 0.80×s | 脚部 0.29×s，与铺装 0.07 无对齐 |
| 车底 | size.y×0.5+0.16 | 与路面 0.03 脱节 0.13m |

更关键的是**横向穿模**：建筑按 `gx*78` 网格撒点，树按 `site` 硬编码，车走 `ROAD_LINES`，三者没有共享占位——树干长在路中间、车穿过楼角、NPC 走进池塘都是必然结果。

### 3.3 P1：行为与光照简化（决定"像不像活的"）

- 车流：64 辆仅用相位偏移避碰，无真实信号灯状态同步、无跟车减速、无礼让行人。
- NPC：60 个用 waypoint 线性往返，无 A*、无进店、无店主状态机、无步态。
- 灯光：Bloom/tonemap 用 WorldEnvironment 基础档，无网页版的调色链（饱和1.18/对比1.08/暗角0.22/颗粒0.012）。
- 天气：雨丝 340 根、星 220 点，无 HDRI 环境反射、无窗灯错亮、无体积感。

## 4. 修复路径（按收益排序）

### P0-1 资产迁移（解决"几何图形"）

**前置**：Godot 4.7.2 需 glTF/GLB。用 Blender 无头批量转换：

```bash
# 检查是否有 blender
which blender || echo '需要安装 Blender 或用 assimp'
# 批量 FBX → GLB（Blender 4.x Python）
blender -b --python-expr "
import bpy, os, glob
src='/Users/cangshanmuxue/3dtown/assets/models'
dst='/Users/cangshanmuxue/3dtown/godot-mac-prototype/assets/models'
os.makedirs(dst, exist_ok=True)
for f in glob.glob(src+'/*.fbx'):
    bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete()
    bpy.ops.import_scene.fbx(filepath=f)
    bpy.ops.export_scene.gltf(filepath=os.path.join(dst, os.path.basename(f)[:-4]+'.glb'), export_format='GLB')
"
```

移植顺序（视觉收益/成本比）：
1. **8 个人物 + 6 种动物**：直接替换几何体，视觉跃迁最大
2. **20+ 建筑模型**：替换 low/mid 档盒子；CBD 塔楼可保留程序化（网页版本身也是）
3. **PBR 贴图**：6 套颜色/法线/粗糙度 → Godot StandardMaterial3D，配 tiling
4. **HDRI**：4 张 → Godot Sky（panorama），按 4 时辰切换
5. **自定义 shader**：草/叶风摆用 Godot 顶点动画；水面用 normal 滚动

### P0-2 避让层重建（解决"穿模"）

在 Autoload 新增 `Placement` 单例，作为**唯一占位真源**：

```gdscript
# autoload/placement.gd 设计草案
extends Node
# 注册：每个模块生成几何时登记 AABB
func register(kind: String, aabb: AABB, owner: Object) -> void
# 查询：树/车/NPC/建造放置前询问
func is_free(pos: Vector3, radius: float) -> bool
func find_nearest_free(pos: Vector3, radius: float, max_try: int = 8) -> Vector3
```

- 建筑/店铺/道具生成时 `register()`
- 树/车/NPC 用 `find_nearest_free()` 落位，不再硬编码或纯随机
- 统一 y 基准：定义 `Config.GROUND_Y = 0.0`，道路/广场/铺装用 0.01–0.03 薄层且不重叠区域，所有立体物底面对齐 0.0

### P1 行为与光照增强

- 车流：读 `traffic.js` 的信号灯相位逻辑，加跟车减速、礼让行人
- NPC：用 Godot NavigationAgent3D 替代 waypoint，加进店/店主状态机
- 光照：把自定义调色链搬进 Godot Compositor（或至少用 Environment 的 adjustment 参数）

## 5. 关键风险与门槛

| 风险 | 影响 | 闭合方式 |
|---|---|---|
| ~~Blender 未安装~~ **已核实：本机无 Blender、无 assimp** | 无法直接执行 FBX→GLB | 需先装 Blender（`brew install blender` 或官方 dmg），或改用在线/脚本转换；这是 P0-1 的硬前置 |
| GLB 骨骼动画兼容性 | 人物动作可能丢失 | 转 1 个人物原型验证 AnimationPlayer |
| 42MB 资产 + 16GB 内存 | 是否触发交换 | 原型阶段测峰值 |
| MultiMesh vs 独立模型 | 换独立模型后 DC 从 96 暴涨 | 同类模型用 MultiMesh 实例化，按 mesh 分组 |
| 60fps | 加资产后可能掉帧 | 每批迁移后重跑 benchmark |

## 6. 待确认清单

| 编号 | 问题 | 影响 | 不闭合后果 |
|---|---|---|---|
| Q-A1 | 是否接受引入 42MB 资产（改变"离线零依赖"口径） | 决定 P0-1 是否启动 | 只能继续做几何体，视觉差距无法消除 |
| Q-A2 | **已核实本机无 Blender/assimp**；是否允许安装 Blender（约 300MB） | 决定 FBX→GLB 路线 | P0-1 无法启动，只能停留几何体方案 |
| Q-A3 | 是否要求逐模型视觉对齐，还是"明显更像"即可 | 决定迁移深度 | 可能过度投入在某个模型上 |
| Q-A4 | 穿模是先修（保 72fps 骨架）还是随资产一起修 | 决定排期 | 先修可快速改善观感 |
| Q-A5 | 是否保留程序化 CBD 塔楼 | 影响 20+ 建筑迁移范围 | 网页版 CBD 本身就是程序化，保留合理 |

**我的建议**：先做 Q-A4（P0-2 避让层，半天，立刻消除穿模）验证方向，同时确认 Q-A1/Q-A2 后启动 P0-1 资产迁移。不要继续在原几何体上堆细节——那是投入产出比最低的路径。

---

## 7. P0-2 执行结果（2026-11-29 已完成）

用户「开始」授权后执行避让层重建。**本节只解决穿模，不解决"几何图形"——视觉差距仍在，需 P0-1 资产迁移。**

### 7.1 落地内容

| 改动 | 文件 | 说明 |
|---|---|---|
| 新增唯一占位真源 | `autoload/placement.gd` | 空间哈希网格（16m cell）；`register/is_free/find_nearest_free/unregister/box_at/count`；reserved（道路/广场/水域/廊道）与 occupied（建筑/店铺/树/亭）两类 |
| 注册 Autoload | `project.godot` | Placement 在 Config 之后、GameState 之前 |
| 初始化顺序 | `main/main.tscn` | Ground 移到 City 之前，保证道路先注册 reserved |
| 统一 y 基准 | `config.gd` | 新增 GROUND_Y=0.0 / ROAD_SURFACE_Y=0.02 / PAVING_SURFACE_Y=0.03 / WATER_SURFACE_Y=0.035 |
| 地面注册 | `ground.gd` | 14 条路 + 广场 + 步行街廊道 + 4 段城墙注册占位；路面高度 0.03→0.02，广场 0.08→0.04 |
| 建筑避让 | `city.gd` | 分区中心/地标生成前查 is_free，压路则跳过立体建筑只留规划框 |
| 店铺避让 | `pedestrian.gd` | 店铺主体生成前查 is_free |
| 树木避让 | `scenery.gd` | `_try_tree` 手写避让改为 `find_nearest_free`；水域/亭子先注册；荷叶/水面 y 对齐 |
| NPC 避障 | `npc.gd` | 行人每帧查前方 AABB，碰撞沿 X/Z 轴绕行或回退；动物碰撞换目标 |
| 基准诊断 | `benchmark.gd` | 输出 `placement` 统计（occupied/reserved 数量） |

### 7.2 实测数据

| 指标 | 改造前 | 改造后 | 结论 |
|---|---|---|---|
| draw calls | 96 | 94 | 无增长 |
| 三角面 | 150,360 | 151,992 | +1.1%，可忽略 |
| FPS | 72.0 | 72.0 | 无损耗 |
| 占位数量 | 0 | 872 reserved + 1321 occupied | 避让层生效 |

自检：引擎导入零错误、运行 240 帧零错误、冻结编号 18/18=100%、`build/Town.app` 重新导出并启动 180 帧零错误。

### 7.3 仍未解决（P0-1 范围）

| 用户反馈 | 当前状态 |
|---|---|
| 人物/动物是几何体 | **未解决**——需迁移 8 人物 + 6 动物 FBX |
| 建筑是几何体 | **未解决**——需迁移 20+ 建筑 FBX + PBR 贴图 |
| 植物是几何体 | **未解决**——需 PBR 贴图 + 风摆 shader |
| 车辆/交通细节不足 | **未解决**——车造型仍为盒体；行为已简化 |
| 灯光不足 | **未解决**——无 HDRI、无窗灯错亮、无调色链 |
| 穿模 | **已解决**——统一占位真源 + y 基准 |

**硬前置**：本机无 Blender、无 assimp。P0-1 启动前须确认 Q-A1（接受 42MB 资产）与 Q-A2（允许安装 Blender）。

---

## 8. 第一人称不可用排障（2026-11-29 已修复）

**症状**：用户反馈「第一人称视角都用不了」。归类为**功能 bug**，非视觉问题。

### 8.1 根因（引擎探针实测，非推测）

| # | 根因 | 证据 |
|---|---|---|
| 1 | **全场景零碰撞体**——地面/建筑/城墙都是纯 MeshInstance3D，玩家 `move_and_slide()` 检测不到地面 | 探针：切第一人称后 120 帧，玩家 y 从 1.0 掉到 -5.8，`is_on_floor()` 恒为 false；grep 全工程仅 player 自己有 CollisionShape3D |
| 2 | **WASD 前后反向**——相机朝 -Z，但 `forward=(sin yaw, cos yaw)` 指向 +Z | 探针：按 W 玩家往 +Z 走（相机背后） |
| 3 | 按钮夺焦后无法转视角——鼠标捕获条件过严 | 代码审查：`_unhandled_input` 仅在 mouse_mode==CAPTURED 时处理旋转 |

### 8.2 修复

| 改动 | 文件 | 说明 |
|---|---|---|
| 地板碰撞 | `ground.tscn` / `ground.gd` | 新增 StaticBody3D + BoxShape3D（520m 覆盖，顶面 GROUND_Y=0） |
| 建筑碰撞 | `collision.tscn` / `collision.gd`（新增） | 从 Placement 的 occupied 按 tag 前缀（district/landmark/wall/shop/pavilion）批量生成 58 个 StaticBody3D；树不生成避免物理体过多 |
| 移动方向 | `player.gd` | `forward=(-sin yaw, 0, -cos yaw)`，W 朝相机前方 |
| 鼠标重捕获 | `player.gd` | 第一人称下点击画面重新捕获鼠标 |
| 机位冲突 | `game_state.gd` | apply_viewpoint 先退出第一人称，避免双相机争 current |
| 占位接口 | `placement.gd` | 新增 `all_occupied()` 供碰撞层批量读取 |

### 8.3 验收

| 项 | 修复前 | 修复后 |
|---|---|---|
| 玩家 y（120 帧） | -5.8（持续下坠） | 0.83（站稳地面） |
| is_on_floor | false | true |
| W 键位移 | +0.48m（反向） | -0.48m（朝相机前方） |
| 碰撞体数量 | 0 | 58 |
| FPS / DC | 72 / 94 | 72 / 94（无退化） |

引擎导入零错误、运行 240 帧零错误、冻结 19/19=100%、`Town.app` 重导出并启动 180 帧零错误。

**未做**：真实 GUI 内的鼠标捕获/旋转目视验收——headless 下 mouse_mode 恒为 0，需用户在窗口内确认。

---

## 9. P0-3 资产层迁移（一次性收口）

用户指令：`你不要一步步的，你一次性全部搞定，我同意安装所需要的软件`。本轮把 web 版真实资产迁入 Godot 工程，并完成视觉回归。

### 9.1 资产转换与导入

| 项 | 结果 |
|---|---|
| Blender | 5.3.0（阿里云镜像 dmg，本地 `/tmp/godot-install/blender-app/Blender.app`） |
| FBX → GLB | 37/37 成功，`CONVERT_DONE ok=37 fail=0` |
| PBR 贴图 | 22 张主贴图（6 套 color/normal/roughness）导入 Godot |
| HDRI | 4 张（morning/noon/afternoon/night），实测 1024×512 equirectangular |
| GLB 结构探针 | 37/37 均含 MeshInstance3D，旧探针 `meshes=0` 系 int 按值传递缺陷 |

### 9.2 模型接入范围

| 模块 | 接入内容 | 实例数 |
|---|---|---|
| `city.gd` | qhouse/House/老宅轮换，古镇核心 x=±22/38/54 带 | 42 |
| `pedestrian.gd` | 7 种古镇店面轮换，门面朝街心 | 35 |
| `npc.gd` | 近景 3 套人物模型（前 20 名 NPC）+ 7 种动物 | 20 + 12 |
| `scenery.gd` | 水井/风车/谷仓/鸡舍/寺庙/老宅 | 9 |
| 合计 | `Assets.stats().instances` | 118 |

### 9.3 关键缺陷与修复

| 缺陷 | 根因 | 修复 |
|---|---|---|
| 全场建筑/树木纯白 | Godot 4 的 `StandardMaterial3D.vertex_color_use_as_albedo` 默认 false，MultiMesh instance color 未参与着色 | 所有 MultiMesh 材质统一开启 `vertex_color_use_as_albedo` + `vertex_color_is_srgb` |
| 19 个分区高楼整片消失 | 分区占位框半宽 0.42×78=65m，横跨 x/z=100 道路，全部 `is_free=false` 退化为规划框 | 半宽缩到 0.26×78，并加 `find_nearest_free` 二次取位 |
| 地标变成纯橙黄巨柱 | landmark 材质 `emission_energy_multiplier=0.9` 作用于全部体块 | 降到 0.12，仅保留轮廓辉光 |
| GLB 模型底部对齐错误 | AABB.position 是最小角点，偏移应为 `center_y - h/2` 而非 `center_y` | 修正 `Assets.instance_model()` |
| 探针 `meshes=0` | 递归计数函数 int 按值传递 | 改为返回累计值，新增 `tools/probe_models.gd` |

### 9.4 验收数据

| 指标 | P2 几何版 | 本轮资产版 |
|---|---|---|
| draw calls | 96 | 302 |
| 三角面 | 150,360 | 434,322 |
| 帧时间（无 vsync） | 13.89ms | 8.33ms |
| FPS（无 vsync） | 72 | 120 |
| 真实模型实例 | 0 | 118 |
| HDRI 缓存 | 0 | 1 |
| PBR 贴图缓存 | 0 | 15 |
| 冻结编号覆盖 | 100% | 100%（22/22） |

引擎导入零错误、主场景 180 帧零错误、导出包 120 帧零错误。昼夜三机位已用引擎内截图（`tools/capture.gd`）目视验收：白天可见真实瓦顶老宅、木纹骑楼、彩色行道树与霓虹玻璃高楼；夜间灯笼发光、路面纹理可辨、地标不再过曝。

### 9.5 未闭合

| 项 | 状态 | 闭合方式 |
|---|---|---|
| Q3 Apple Developer ID / 公证 | 未闭合 | ad-hoc 签名仅本机可运行，外发需 Developer ID 重签名+公证 |
| 第一人称真实窗口目视 | 未做 | 需用户双击 `Town.app` 在窗口内确认鼠标捕获与旋转 |
| 37 个 GLB 中剩余 10 个 | 未接入 | 已转换待用，当前 27 个被实际加载 |

---

## 10. 布局 / 地面 / 树木 / 建筑材质纠偏

用户反馈：`房屋建设布局，地面材质，树木质感，建筑材质都不对`。本轮以 web 版为唯一验收基准逐项对齐，不做主观发挥。

### 10.1 根因与修复

| 反馈项 | 根因（已核验） | 修复 |
|---|---|---|
| 房屋布局 | web 版 `CITY_ZONES` 是原始格坐标 `×3.125` 的内环 4×4 功能分区 + 外环带状设施；Godot 用 `gx×78`，中心错位 28–72m，且完全缺 `BLOCK_CENTERS` 街坊填充 | `config.gd` 换成 19 个 web 版坐标分区；`city.gd` 加 6×6 街坊填充（本轮生成 13 块）、`parking` 专用建造、小街区按 18m 缩放体块 |
| 地面材质 | web 版 `grassTexture(60)`、`roadStone=stone_paving repeat18`、`cobble repeat4`、`wallStone=brick repeat14`；Godot 是 granite repeat32 + stone repeat8 的灰色地 | 生成 `grass_card.png`，补齐 30 张 Poly Haven 贴图，按 web 版键与 repeat 值重设 5 类地面材质 |
| 树木质感 | web 版是 `树皮树干 + 3 分枝 + 5 簇 alpha 叶片交叉卡片 + 风摆`；Godot 是彩色球柱树 | 程序化生成 5 张叶片/花/柳条 alpha 贴图；实现 `_crossed_card_mesh()` 与 4 组叶色 MultiMesh（428 树 / 2140 叶片簇 / 6 DC）；树干用 `chinese_cedar_bark`，显式写 `instance_color=WHITE` 修复默认透明黑导致的乘黑 |
| 建筑材质 | `city.gd` 把 `roof` 的 normal/rough 与 `plaster_color` 的 albedo 混搭；GLB 白模无 albedo 贴图，整片纯白 | 按 web 版 `materials.js` 重设 plaster/granite repeat2；GLB 按用途补 `beige_wall` / `wood_plank` 贴图并压暗去糖果感；门店从亮橙杉木改深棕主木纹 |

附带修复：人物/动物 GLB 自带 44/6 条骨骼动画（Idle/Walk/Run），接入按移动状态切换；此前用 `is_playing` 做重播条件会把骨骼钉在第 0 帧（T-pose），已改为仅目标动画变化时 `play()`。

### 10.2 验收

引擎导入零错误、主场景 120 帧零错误、冻结 22/22=100%、导出包 120 帧零错误。昼夜三机位引擎内截图目视：草地/石板路分区清晰、功能街坊成网格、树冠可辨为绿色团块、老宅蓝灰瓦顶与米色墙面分离、店面不再刺眼橙色。

基准（2560×1440，`--no-vsync`，360 帧）：`DC=300`、`frame_ms=15.86`、`primitives=517792`、`occupied=1637`、`reserved=872`。15.86ms 仍在 60fps 的 16.67ms 预算内。导出 `build/Town.app` 234MB Universal（x86_64+arm64）。

### 10.3 未闭合

人物近景骨骼动画的最终观感仍需窗口内目视；Q3 Developer ID 签名公证未闭合；37 个 GLB 中剩余 10 个未接入。

银橙AI出品，官网 https://yinchengai.cn/，反馈邮箱：yincheng@yinchengai.cn，微信公众号：银橙AI。
