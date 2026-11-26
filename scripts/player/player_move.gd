## 玩家移动数学层（重力 / 地面移动 / 目标速度，全部 static）。
## class_name: PlayerMove
## 挂载节点类型: 不挂载 —— 纯静态工具类（extends RefCounted），由 Player 调用。
## 依赖信号: 无
## 抽离理由: PDF 红线「单文件 ≤ 300 行」，player.gd 把移动段搬到这里，本体只留转发。
## body 与手感参数全部显式传入 —— 本层不引用 Player 类型，无 Cyclic reference；
## Input / ProjectSettings 是全局单例，读取点与拆分前一致。
class_name PlayerMove
extends RefCounted

## 重力只累加垂直分量（落地由 move_and_slide 归零）
static func apply_gravity(body: CharacterBody3D, gravity_scale: float, delta: float) -> void:
	if not body.is_on_floor():
		body.velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity", 9.8) * gravity_scale * delta

## 地面移动：跳跃起量 + 输入方向向目标速度线性逼近。
## 帧率无关：accel/decel * delta（修复旧骨架固定减速量的量纲错误，见 player.gd 头注）。
static func apply_movement(
		body: CharacterBody3D,
		jump_velocity: float,
		move_speed: float,
		sprint_multiplier: float,
		crouch_multiplier: float,
		acceleration: float,
		deceleration: float,
		air_control: float,
		delta: float,
	) -> void:
	if Input.is_action_just_pressed(&"jump") and body.is_on_floor():
		body.velocity.y = jump_velocity

	var input_dir: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	# 移动方向只跟身体朝向（yaw），不跟镜头俯仰
	var direction: Vector3 = (body.transform.basis * Vector3(input_dir.x, 0.0, input_dir.y))
	direction.y = 0.0
	direction = direction.normalized()

	var desired: Vector3 = direction * target_speed(move_speed, sprint_multiplier, crouch_multiplier)
	var horizontal := Vector3(body.velocity.x, 0.0, body.velocity.z)

	# 帧率无关：accel * delta 线性逼近目标速度
	var rate: float = acceleration
	if direction.length_squared() < 0.01:
		rate = deceleration
	if not body.is_on_floor():
		rate *= air_control
	horizontal = horizontal.move_toward(desired, rate * delta)
	body.velocity.x = horizontal.x
	body.velocity.z = horizontal.z

## 当前目标速度（疾跑 / 蹲伏乘数只作用于水平速度）
static func target_speed(move_speed: float, sprint_multiplier: float, crouch_multiplier: float) -> float:
	var speed: float = move_speed
	if Input.is_action_pressed(&"sprint"):
		speed *= sprint_multiplier
	if Input.is_action_pressed(&"crouch"):
		speed *= crouch_multiplier
	return speed
