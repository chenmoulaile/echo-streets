## 血液与弹着特效层：命中血雾 + 地面血渍 + 弹着火花，全部对象池化。
## class_name: BloodFx
## 挂载节点类型: Node3D（BloodFx.ensure(level) 幂等挂在关卡根下，自装层不改 hud.gd）
##
## 存在理由: 血特效着色器（shaders/blood_hit_effect.gdshader）与 assets/fx 贴图
##   早就入库，但命中流程从来没接线 —— 打丧尸只有"闪白 + 数字"，没有血肉反馈。
##   本层只做表现，不碰任何玩法数值。
##
## 三个池（都是 Sprite3D + 独立 ShaderMaterial 实例，因为 fade 是逐实例 uniform）:
##   bursts 空中血雾   —— flesh_impact 触发，0.34 秒，billboard，朝镜头外扩并颗粒消散
##   decals 地面血渍   —— zombie_died 触发，26 秒，贴地、darken_only（只压暗不染色）
##   sparks 弹着火花   —— bullet_impact 触发，0.16 秒，金属偏亮黄、非金属偏灰尘
##
## 硬约束: 无 Light3D（探针断言场景树里零灯光），全部 unshaded。
class_name BloodFx
extends Node3D

const BLOOD_SHADER := preload("res://shaders/blood_hit_effect.gdshader")
const BLOOD_TEX := preload("res://assets/fx/blood_splat.png")
const SPARK_TEX := preload("res://assets/fx/muzzle_flash.png")

const BURST_TIME := 0.34
const DECAL_LIFE := 26.0
const SPARK_TIME := 0.16
const BURST_POOL := 14
const DECAL_POOL := 28
const SPARK_POOL := 10
## 血渍贴地高度。地面铺装缝在 y=0.006，血渍必须高于它，否则被缝盖住。
const DECAL_Y := 0.014
## 血雾沿命中法线外推的距离：贴在丧尸纸片人表面会被自身深度挡掉。
const BURST_PUSH := 0.16

static func ensure(level: Node) -> Node:
	if level == null or not level.is_inside_tree():
		return null
	var found: Node = level.get_node_or_null(^"BloodFx")
	if found != null:
		return found
	var fx := BloodFx.new()
	fx.name = "BloodFx"
	level.add_child(fx)
	return fx

var _bursts: Array[Dictionary] = []
var _decals: Array[Dictionary] = []
var _sparks: Array[Dictionary] = []
var _burst_next: int = 0
var _decal_next: int = 0
var _spark_next: int = 0

func _ready() -> void:
	for i: int in BURST_POOL:
		_bursts.append(_make(BLOOD_TEX, 0.022, true))
	for i: int in DECAL_POOL:
		_decals.append(_make(BLOOD_TEX, 0.034, false))
	for i: int in SPARK_POOL:
		_sparks.append(_make(SPARK_TEX, 0.016, true))
	EventBus.flesh_impact.connect(_on_flesh_impact)
	EventBus.zombie_died.connect(_on_zombie_died)
	EventBus.bullet_impact.connect(_on_bullet_impact)

func _exit_tree() -> void:
	if EventBus.flesh_impact.is_connected(_on_flesh_impact):
		EventBus.flesh_impact.disconnect(_on_flesh_impact)
	if EventBus.zombie_died.is_connected(_on_zombie_died):
		EventBus.zombie_died.disconnect(_on_zombie_died)
	if EventBus.bullet_impact.is_connected(_on_bullet_impact):
		EventBus.bullet_impact.disconnect(_on_bullet_impact)

## 池元素：Sprite3D + 独立材质。默认隐藏，激活时由 _spawn 写参数。
func _make(tex: Texture2D, pixel_size: float, billboard: bool) -> Dictionary:
	var sp := Sprite3D.new()
	sp.texture = tex
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sp.pixel_size = pixel_size
	sp.visible = false
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = BLOOD_SHADER
	mat.set_shader_parameter(&"albedo_texture", tex)
	mat.set_shader_parameter(&"sprite_size", Vector2(tex.get_width(), tex.get_height()))
	mat.set_shader_parameter(&"billboard", billboard)
	mat.set_shader_parameter(&"darken_only", not billboard)
	sp.material_override = mat
	add_child(sp)
	return {"node": sp, "mat": mat, "t": 0.0, "life": 1.0, "base": Vector3.ONE}

## 取下一个池元素（环形覆盖最老的那个）。
func _take(pool: Array[Dictionary], index: int) -> Dictionary:
	var slot: Dictionary = pool[index % pool.size()]
	var sp: Sprite3D = slot["node"]
	sp.visible = true
	slot["t"] = 0.0
	return slot

# ── 事件回调 ────────────────────────────────────────────────────

func _on_flesh_impact(position: Vector3, normal: Vector3, is_weakspot: bool) -> void:
	var slot: Dictionary = _take(_bursts, _burst_next)
	_burst_next += 1
	var sp: Sprite3D = slot["node"]
	var mat: ShaderMaterial = slot["mat"]
	# 弱点命中：更大、更亮、更红 —— 不靠数字也能读出"打中了头"。
	var s: float = randf_range(0.95, 1.25) if is_weakspot else randf_range(0.55, 0.85)
	# 贴脸命中时血雾离相机不到 1 米，不缩会糊满半个屏（2026-12-05 截帧实证）。
	s *= clampf(_camera_distance(position) / 1.6, 0.4, 1.0)
	sp.global_position = position + normal.normalized() * BURST_PUSH
	sp.scale = Vector3(s, s, s)
	slot["base"] = sp.scale
	slot["life"] = BURST_TIME * (1.25 if is_weakspot else 1.0)
	mat.set_shader_parameter(&"flip_h", randf() < 0.5)
	mat.set_shader_parameter(&"darken_only", false)
	mat.set_shader_parameter(&"fade", 0.0)
	# 亮度/饱和度都要往上顶：后期调色（对比 1.14 + S 曲线）会把暗红压成黑，
	# 血必须一眼读成红。saturation_mul 默认 0.65 会把它洗成灰褐。
	mat.set_shader_parameter(&"blood_color", Color(0.70, 0.10, 0.07, 1.0))
	mat.set_shader_parameter(&"blood_dark", Color(0.34, 0.04, 0.03, 1.0))
	mat.set_shader_parameter(&"saturation_mul", 0.95)
	mat.set_shader_parameter(&"intensity", 1.8 if is_weakspot else 1.55)
	mat.set_shader_parameter(&"dissolve_power", 1.0)

func _on_zombie_died(zombie: Node, _killer: Node) -> void:
	var body := zombie as Node3D
	if body == null:
		return
	var slot: Dictionary = _take(_decals, _decal_next)
	_decal_next += 1
	var sp: Sprite3D = slot["node"]
	var mat: ShaderMaterial = slot["mat"]
	var s: float = randf_range(0.8, 1.3)
	# 贴地：绕 X 转 -90° 让纸片平躺，再绕世界 Y 随机转一个角度。
	sp.global_position = Vector3(body.global_position.x, DECAL_Y, body.global_position.z)
	sp.rotation = Vector3(-PI * 0.5, randf() * TAU, 0.0)
	sp.scale = Vector3(s, s, s)
	slot["life"] = DECAL_LIFE
	mat.set_shader_parameter(&"flip_h", randf() < 0.5)
	# 地面血渍不用 darken_only：那条路径只按原图压暗，出来是纯黑一坨，
	# 在白石地面上读成"墨水"而不是血（2026-12-05 截帧实证）。改用染色 + 暗红。
	mat.set_shader_parameter(&"darken_only", false)
	mat.set_shader_parameter(&"fade", 0.0)
	mat.set_shader_parameter(&"blood_color", Color(0.52, 0.07, 0.05, 1.0))
	mat.set_shader_parameter(&"blood_dark", Color(0.30, 0.03, 0.03, 1.0))
	mat.set_shader_parameter(&"saturation_mul", 0.9)
	mat.set_shader_parameter(&"intensity", 1.35)
	mat.set_shader_parameter(&"dissolve_power", 3.0)

func _on_bullet_impact(position: Vector3, normal: Vector3, is_metal: bool) -> void:
	var slot: Dictionary = _take(_sparks, _spark_next)
	_spark_next += 1
	var sp: Sprite3D = slot["node"]
	var mat: ShaderMaterial = slot["mat"]
	var s: float = randf_range(0.5, 0.8)
	sp.global_position = position + normal.normalized() * 0.06
	sp.scale = Vector3(s, s, s)
	slot["base"] = sp.scale
	slot["life"] = SPARK_TIME
	mat.set_shader_parameter(&"flip_h", randf() < 0.5)
	mat.set_shader_parameter(&"darken_only", false)
	mat.set_shader_parameter(&"fade", 0.0)
	mat.set_shader_parameter(&"dissolve_power", 1.0)
	mat.set_shader_parameter(&"saturation_mul", 0.9)
	if is_metal:
		mat.set_shader_parameter(&"blood_color", Color(1.0, 0.86, 0.45, 1.0))
		mat.set_shader_parameter(&"blood_dark", Color(0.85, 0.48, 0.12, 1.0))
		mat.set_shader_parameter(&"intensity", 1.4)
	else:
		mat.set_shader_parameter(&"blood_color", Color(0.74, 0.72, 0.68, 1.0))
		mat.set_shader_parameter(&"blood_dark", Color(0.36, 0.35, 0.33, 1.0))
		mat.set_shader_parameter(&"intensity", 0.9)

# ── 逐帧推进 ────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_tick_bursts(delta)
	_tick_decals(delta)
	_tick_sparks(delta)

func _tick_bursts(delta: float) -> void:
	for slot: Dictionary in _bursts:
		var sp: Sprite3D = slot["node"]
		if not sp.visible:
			continue
		var t: float = float(slot["t"]) + delta
		slot["t"] = t
		var k: float = clampf(t / float(slot["life"]), 0.0, 1.0)
		if k >= 1.0:
			sp.visible = false
			continue
		# 外扩用 ease-out：先冲出去再慢下来，读成"喷溅"而不是"放大"
		var grow: float = 1.0 + 0.6 * (1.0 - pow(1.0 - k, 2.0))
		var base: Vector3 = slot["base"]
		sp.scale = base * grow
		(slot["mat"] as ShaderMaterial).set_shader_parameter(&"fade", k)

func _tick_decals(delta: float) -> void:
	for slot: Dictionary in _decals:
		var sp: Sprite3D = slot["node"]
		if not sp.visible:
			continue
		var t: float = float(slot["t"]) + delta
		slot["t"] = t
		var k: float = clampf(t / float(slot["life"]), 0.0, 1.0)
		if k >= 1.0:
			sp.visible = false
			continue
		# dissolve_power=3.0：前 80% 时间几乎不消散，最后一段才颗粒化消失
		(slot["mat"] as ShaderMaterial).set_shader_parameter(&"fade", k)

func _tick_sparks(delta: float) -> void:
	for slot: Dictionary in _sparks:
		var sp: Sprite3D = slot["node"]
		if not sp.visible:
			continue
		var t: float = float(slot["t"]) + delta
		slot["t"] = t
		var k: float = clampf(t / float(slot["life"]), 0.0, 1.0)
		if k >= 1.0:
			sp.visible = false
			continue
		var grow: float = 1.0 + 0.6 * k
		var base: Vector3 = slot["base"]
		sp.scale = base * grow
		(slot["mat"] as ShaderMaterial).set_shader_parameter(&"fade", k)

## 探针/调试：当前可见特效数（验证池确实在轮转而不是全隐藏）。
func debug_visible() -> int:
	var n: int = 0
	for pool: Array[Dictionary] in [_bursts, _decals, _sparks]:
		for slot: Dictionary in pool:
			if (slot["node"] as Sprite3D).visible:
				n += 1
	return n

func _camera_distance(point: Vector3) -> float:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return 3.0
	return cam.global_position.distance_to(point)
