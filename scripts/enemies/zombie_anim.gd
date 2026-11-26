## 丧尸精灵帧动画映射（AI 状态 → 动画帧，全部 static）。
## class_name: ZombieAnim
## 挂载节点类型: 不挂载 —— 纯静态工具类（extends RefCounted），由 Zombie 调用。
## 依赖信号: 无
## 抽离理由: PDF 红线「单文件 ≤ 300 行」，动画映射段从 zombie.gd 搬出，
##   本体只留一行转发。状态枚举引用 ZombieBase.State（单向依赖，无环）。
class_name ZombieAnim
extends RefCounted

## 把 AI 状态映射到精灵帧动画。ATTACK 分两段：
##   抬手期（windup_left > 0）播 grab —— 4 帧里第 2 帧就是双手合拢钳住的姿态，
##   attack_windup 0.25s 恰好走到那一帧，然后才结算伤害，玩家有反应窗口；
##   结算后播 attack（张爪挥空），避免两次攻击之间僵在伸爪姿势上。
## attack 是非循环 3 帧，播完重放。DEAD 不在表里：死亡动画由死亡流程直接播。
static func sync(sprite: Sprite3D, state: int, windup_left: float, sprinting: bool) -> void:
	if sprite == null or not sprite.has_method(&"play"):
		return
	match state:
		ZombieBase.State.IDLE:
			sprite.call(&"play", &"idle")
		ZombieBase.State.CHASE:
			sprite.call(&"play", &"run" if sprinting else &"walk")
		ZombieBase.State.ATTACK:
			if windup_left > 0.0:
				sprite.call(&"play", &"grab")
			elif bool(sprite.call(&"is_anim_done")):
				sprite.call(&"play", &"attack", true)
			else:
				sprite.call(&"play", &"attack")
		ZombieBase.State.STAGGER:
			sprite.call(&"play", &"hurt")

## 追击中是否用跑动帧。判据是「实际水平速度」而不是 move_speed 配置 ——
## 刚起步、被击退、绕障时速度都远低于 move_speed，那时播跑步帧会像在冰上滑行。
## 阈值用绝对速度（默认 2.0）而非 move_speed 的比例：
## charger 4.1 / screamer 2.9 / fodder 2.4 过线会跑，bomber 1.8 永远只走 ——
## 胖子跑不动，这个差异本身就是可读的性格。
static func is_sprinting(velocity: Vector3, threshold: float) -> bool:
	var flat := Vector2(velocity.x, velocity.z).length()
	return flat > threshold
