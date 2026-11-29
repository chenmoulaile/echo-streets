## 冲锋者：直线冲锋击倒玩家（PDF p.5 表 2 R10，审计 §5.6 B.1）。
## class_name: ZombieCharger
## 挂载节点类型: CharacterBody3D（scenes/zombie_charger.tscn 根，extends Zombie）
## 可学习点（审计 R7）: 前摇期打它一下就打断 —— 受击硬直就是天然打断窗口，
##           打断后 2 秒内不再冲撞，玩家用这一窗换走位。
## 依赖: ZombieSkill（冷却底座）/ Player.apply_stagger（撞飞失控）
class_name ZombieCharger
extends Zombie

const WINDUP_TIME := 0.5
const CHARGE_SPEED := 8.5
const CHARGE_MAX_TIME := 1.2
const CHARGE_MIN_DIST := 5.0
const CHARGE_MAX_DIST := 16.0
const HIT_DAMAGE := 16.0
## 撞飞失控参数：8.0 m/s × 0.7 s ≈ 5.6 米位移，满足审计「0.7 秒内 ≥ 2 米」且留缓冲。
const HIT_STAGGER_SPEED := 8.0
const HIT_STAGGER_TIME := 0.7
const COOLDOWN := 6.0
const INTERRUPT_COOLDOWN := 2.0

var _skill: ZombieSkill = ZombieSkill.new(ZombieSkill.Skill.CHARGE)
## 0 待命 / 1 前摇 / 2 冲刺（探针经 debug_phase 读取）
## _windup_left 复用父类 Zombie 的同名字段（子类重复声明会解析失败）
var _phase: int = 0
var _dash_left: float = 0.0
var _dash_dir: Vector3 = Vector3.ZERO

func _ready() -> void:
	super._ready()

func _tick_chase(delta: float) -> void:
	_skill.tick_cooldown(delta)
	match _phase:
		1:
			_tick_windup(delta)
			return
		2:
			_tick_dash(delta)
			return
	if _skill.ready() and _target != null and _target_valid():
		var to_target: Vector3 = _target.global_position - global_position
		to_target.y = 0.0
		var dist: float = to_target.length()
		if dist >= CHARGE_MIN_DIST and dist <= CHARGE_MAX_DIST and _has_line_of_sight():
			_phase = 1
			_windup_left = WINDUP_TIME
			ZombieSkill.announce(int(ZombieSkill.Skill.CHARGE), self)
			return
	super._tick_chase(delta)

func _tick_windup(delta: float) -> void:
	_decelerate(delta)
	if _target == null or not _target_valid():
		_cancel()
		return
	_windup_left = maxf(_windup_left - delta, 0.0)
	if _windup_left <= 0.0:
		var to_target: Vector3 = _target.global_position - global_position
		to_target.y = 0.0
		if to_target.length() < 1.0:
			_cancel()
			return
		_dash_dir = to_target.normalized()
		_dash_left = CHARGE_MAX_TIME
		_phase = 2

func _tick_dash(delta: float) -> void:
	_dash_left = maxf(_dash_left - delta, 0.0)
	velocity.x = _dash_dir.x * CHARGE_SPEED
	velocity.z = _dash_dir.z * CHARGE_SPEED
	if _dash_left <= 0.0:
		_end_dash()

## 冲刺命中检测在 super 的 move_and_slide 之后做（碰撞列表当帧有效）。
func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _phase != 2 or _state == State.DEAD:
		return
	for i: int in get_slide_collision_count():
		var col := get_slide_collision(i)
		var other: Object = col.get_collider()
		if other == null:
			continue
		if other is Player:
			var victim := other as Player
			victim.take_damage(HIT_DAMAGE, false, self)
			victim.apply_stagger(_dash_dir, HIT_STAGGER_SPEED, HIT_STAGGER_TIME)
			_end_dash()
			return
		# 只有法线接近水平的才算撞墙终止 —— 地面行走时每帧都有一条
		# 朝上的地板接触（实测把它当墙会让冲刺当帧取消，diag t=0.4 cd=5.95 实证）
		if other is StaticBody3D and absf(col.get_normal().y) < 0.5:
			_end_dash()
			return

func _end_dash() -> void:
	_phase = 0
	_skill.start_cooldown(COOLDOWN)

func _cancel() -> void:
	_phase = 0
	_windup_left = 0.0
	_dash_left = 0.0

func _enter_state(next: State) -> void:
	super._enter_state(next)
	if next == State.STAGGER or next == State.DEAD:
		if _phase == 1:
			# 前摇被打断：2 秒冷却（审计 §5.6 D.a 断言口径）
			_cancel()
			_skill.start_cooldown(INTERRUPT_COOLDOWN)
		elif _phase == 2:
			_cancel()
			_skill.start_cooldown(COOLDOWN)

func _sync_anim() -> void:
	if _sprite != null and _sprite.has_method(&"play"):
		if _phase == 1:
			_sprite.call(&"play", &"grab")
			return
		if _phase == 2:
			_sprite.call(&"play", &"run", true)
			return
	super._sync_anim()

func _reset_spawn_state() -> void:
	super._reset_spawn_state()
	_cancel()
	_skill.start_cooldown(0.0)

func debug_phase() -> int:
	return _phase
