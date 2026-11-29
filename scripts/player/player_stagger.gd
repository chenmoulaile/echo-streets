## 外力失控（stagger）状态层：冲锋者撞飞 / 拖曳者钩拽共用的强制位移结算。
## 挂载节点类型: 无（extends RefCounted，由 Player 持有实例）
## 拆出理由（PDF 硬红线：单文件 ≤ 300 行）：
##   specials 契约把 apply_stagger 定为 Player 公开门面（zombie_charger /
##   zombie_dragger 调用），player.gd 已贴预算顶，位移状态与推进结算下沉到这里。
## body 显式传入 —— 本层不引用 Player 类型，无 Cyclic reference。
## player_staggered 信号的发射留在 Player.apply_stagger 门面，不搬。
extends RefCounted

## 剩余失控时长（秒）。归零后水平速度交还给玩家输入。
var _left: float = 0.0
## 失控方向（水平单位向量）。apply 时归一化，tick 期间不变。
var _dir: Vector3 = Vector3.ZERO
## 失控速度（米/秒，水平轴）。
var _speed: float = 0.0

## 被外力沿 dir 以 speed 强制位移 duration 秒（水平轴）。
func apply(dir: Vector3, speed: float, duration: float) -> void:
	_dir = dir.normalized()
	_speed = maxf(speed, 0.0)
	_left = maxf(duration, 0.0)

## 推进失控位移；返回 true 表示本帧水平速度由失控接管（重力仍生效）。
func tick(body: CharacterBody3D, delta: float) -> bool:
	if _left <= 0.0:
		return false
	_left = maxf(_left - delta, 0.0)
	body.velocity.x = _dir.x * _speed
	body.velocity.z = _dir.z * _speed
	return true

## 关卡重置 / 复活时清空失控状态。
func reset() -> void:
	_left = 0.0
