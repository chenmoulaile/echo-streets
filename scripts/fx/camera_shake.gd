## 震屏：把 trauma 换成相机的小幅位移 + 轻微滚转，衰减式回正。
## class_name: CameraShake
## 挂载节点类型: Node（CameraShake.ensure(level) 幂等挂在关卡根下）
##
## 为什么用 Camera3D.h_offset / v_offset 而不是转相机：
##   h_offset/v_offset 只平移相机、不改朝向 —— 射线弹道仍然指向准星方向，
##   震屏不会让玩家的下一发打偏。滚转绕前向轴，同样不改前向。
##
## trauma 口径（0~1，平方后乘最大位移，所以小 trauma 几乎无感、大 trauma 明显）：
##   开火   0.07 × recoil（手枪 1.2 → 0.084，霰弹 3.6 → 0.25）
##   受击   0.30 + 伤害 0.02（上限 0.6）
##   推搡   0.22
##   被扑倒 0.55
##   爆炸   按距离衰减，中心 0.8
class_name CameraShake
extends Node

const MAX_OFFSET := 0.030   # 米。0.03m ≈ 480x270 屏上 2~3 像素，再大就晕
const MAX_ROLL := 0.016     # 弧度
const DECAY := 2.4          # trauma 每秒衰减
const FIRE_GAIN := 0.07
const HIT_BASE := 0.30
const HIT_PER_DAMAGE := 0.02
const SHOVE_GAIN := 0.22
const STAGGER_GAIN := 0.55
const BLAST_MAX := 0.8
const BLAST_RANGE := 12.0

static func ensure(level: Node) -> Node:
	if level == null or not level.is_inside_tree():
		return null
	var found: Node = level.get_node_or_null(^"CameraShake")
	if found != null:
		return found
	var shake := CameraShake.new()
	shake.name = "CameraShake"
	level.add_child(shake)
	return shake

var _trauma: float = 0.0
var _time: float = 0.0
var _camera: Camera3D = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.player_fired.connect(_on_player_fired)
	EventBus.player_hit.connect(_on_player_hit)
	EventBus.player_shoved.connect(_on_player_shoved)
	EventBus.player_staggered.connect(_on_player_staggered)
	EventBus.explosion_occurred.connect(_on_explosion)

func _exit_tree() -> void:
	EventBus.player_fired.disconnect(_on_player_fired)
	EventBus.player_hit.disconnect(_on_player_hit)
	EventBus.player_shoved.disconnect(_on_player_shoved)
	EventBus.player_staggered.disconnect(_on_player_staggered)
	EventBus.explosion_occurred.disconnect(_on_explosion)
	_restore()

func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)

func current_trauma() -> float:
	return _trauma

func _process(delta: float) -> void:
	if _trauma <= 0.0:
		if _camera != null:
			_restore()
		return
	# 用真实帧时间而不是 scaled：慢动作（处决 slow-mo）里震屏照常衰减
	var step: float = delta / maxf(Engine.time_scale, 0.05)
	_time += step * 38.0
	_trauma = maxf(_trauma - step * DECAY, 0.0)
	_camera = get_viewport().get_camera_3d()
	if _camera == null:
		return
	var power: float = _trauma * _trauma
	# 两个不同频率的正弦叠出"抖"而不是"晃"：同频正弦读成摆锤
	var ox: float = sin(_time * 1.31) * 0.6 + sin(_time * 2.77 + 1.3) * 0.4
	var oy: float = sin(_time * 1.73 + 0.7) * 0.6 + sin(_time * 3.11 + 2.1) * 0.4
	_camera.h_offset = ox * power * MAX_OFFSET
	_camera.v_offset = oy * power * MAX_OFFSET
	_camera.rotation.z = sin(_time * 2.09 + 0.4) * power * MAX_ROLL

func _restore() -> void:
	if _camera != null and is_instance_valid(_camera):
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0
		_camera.rotation.z = 0.0

# ── 事件回调 ────────────────────────────────────────────────────

func _on_player_fired(_weapon_data: Resource, recoil: float) -> void:
	add_trauma(clampf(recoil * FIRE_GAIN, 0.06, 0.32))

func _on_player_hit(damage: float, _source: Node) -> void:
	add_trauma(minf(HIT_BASE + damage * HIT_PER_DAMAGE, 0.6))

func _on_player_shoved(_hits: int) -> void:
	add_trauma(SHOVE_GAIN)

func _on_player_staggered(_duration: float) -> void:
	add_trauma(STAGGER_GAIN)

func _on_explosion(position: Vector3, radius: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var dist: float = cam.global_position.distance_to(position)
	var reach: float = maxf(radius * 2.0, BLAST_RANGE)
	var k: float = clampf(1.0 - dist / reach, 0.0, 1.0)
	add_trauma(BLAST_MAX * k)
