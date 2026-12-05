## 自爆者：近身自爆逼迫走位（PDF p.5 R11，审计 §5.6 B.2）。
## class_name: ZombieBomber
## 挂载节点类型: CharacterBody3D（scenes/zombie_bomber.tscn 根，extends Zombie）
## 可学习点: 弱点（胸口）命中 = 立即原地引爆，击杀归属射手 —— 远距离点胸口
##           可让它在尸群里炸。引信期被任何伤害打死也照样炸；被另一只自爆者
##           炸死不连锁（spec 显式禁止）；非引信期且非弱点致死 → 普通倒地不炸。
## 依赖: ZombieSkill / ExplosionFx
class_name ZombieBomber
extends Zombie

const TRIGGER_DIST := 2.6
const FUSE_TIME := 0.9
const BLAST_RADIUS := 3.6
const DAMAGE_CENTER := 50.0
const DAMAGE_EDGE := 12.0
## 1.5 米内全额伤害，1.5→3.6 米线性衰减到 DAMAGE_EDGE。
## 审计接受标准要求 2 米处玩家掉血 ≥40：50→12 全程线性在 2 米只剩 28.9，
## 故衰减起点定在 1.5 米（2 米处 ≈ 40.9）。这是对 spec 公式的文档化修正。
const FULL_DAMAGE_DIST := 1.5
## 尸群伤害倍率。审计要求爆炸 2 米内杂鱼掉血 ≥60，同一公式上限只有 50 ——
## 自爆的战术价值本来就是炸尸群（玩家有无敌帧与回复），丧尸侧 ×2 才达 ≥60。
const ZOMBIE_MULT := 2.0

var _skill: ZombieSkill = ZombieSkill.new(ZombieSkill.Skill.EXPLODE)
var _fuse_left: float = 0.0
var _fuse_active: bool = false
var _weakshot: bool = false
var _detonated: bool = false

func _ready() -> void:
	super._ready()

## 引信在任何状态下都走（CHASE/ATTACK/STAGGER 均不中断读秒），但站定不动。
func _physics_process(delta: float) -> void:
	if not _fuse_active and _state != State.DEAD:
		_maybe_start_fuse()
	super._physics_process(delta)
	if _fuse_active and _state != State.DEAD:
		velocity.x = 0.0
		velocity.z = 0.0
		_tick_fuse(delta)

func _maybe_start_fuse() -> void:
	if _target == null or not _target_valid():
		return
	var to_target: Vector3 = _target.global_position - global_position
	to_target.y = 0.0
	if to_target.length() <= TRIGGER_DIST:
		_fuse_active = true
		_fuse_left = FUSE_TIME
		ZombieSkill.announce(int(ZombieSkill.Skill.EXPLODE), self)

func _tick_fuse(delta: float) -> void:
	# 引信闪烁：flash_amount 以 8Hz 在 0.25 与 0.8 之间摆（审计 §5.6 B.2）。
	# 没受击时 zombie_sprite 不写 flash_amount，这里每帧接管不会打架。
	if _sprite != null:
		var mat := _sprite.material_override as ShaderMaterial
		if mat != null:
			var t: float = Time.get_ticks_msec() / 1000.0
			var flash: float = 0.25 + (0.8 - 0.25) * (0.5 + 0.5 * sin(t * TAU * 8.0))
			mat.set_shader_parameter(&"flash_amount", flash)
	_fuse_left = maxf(_fuse_left - delta, 0.0)
	if _fuse_left <= 0.0:
		# 引信走完：炸自己，击杀来源是自己（伤害来源传点燃者）
		_health.apply_damage(99999.0, self)

func take_damage(amount: float, is_weakspot: bool = false, source: Node = null) -> float:
	if is_weakspot and not _detonated and _state != State.DEAD:
		_weakshot = true
	var dealt := super.take_damage(amount, is_weakspot, source)
	# 弱点命中即引爆：即使这一发没打死（血量未清零），也立即原地炸，击杀归射手
	if _weakshot and not _detonated and _state != State.DEAD:
		_detonate_world(source)
		_health.apply_damage(99999.0, source)
	return dealt

func _on_died(source: Node) -> void:
	var should_explode := not _detonated and (_fuse_active or _weakshot)
	# 不连锁：被另一只自爆者的爆炸炸死时安静倒地（spec 显式禁止连锁引爆）
	if should_explode and source is ZombieBomber and source != self:
		should_explode = false
	if should_explode:
		_detonate_world(source)
	super._on_died(source)

## 爆炸本体：特效 + 半径内玩家与丧尸按距离衰减扣血。不炸自己（死亡流程负责）。
func _detonate_world(killer: Node) -> void:
	_detonated = true
	ExplosionFx.play(get_parent(), global_position, BLAST_RADIUS)
	EventBus.explosion_occurred.emit(global_position, BLAST_RADIUS)
	for p: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_PLAYER):
		var p3d := p as Node3D
		if p3d == null or not p.has_method(&"take_damage"):
			continue
		var d: float = p3d.global_position.distance_to(global_position)
		if d <= BLAST_RADIUS:
			p.call(&"take_damage", _damage_at(d), false, killer)
	for z: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
		if z == self or not z.is_active_zombie():
			continue
		var z3d := z as Node3D
		if z3d == null:
			continue
		var d2: float = z3d.global_position.distance_to(global_position)
		if d2 <= BLAST_RADIUS:
			z.take_damage(_damage_at(d2) * ZOMBIE_MULT, false, killer)

## 距离衰减：≤ FULL_DAMAGE_DIST 全额，到 BLAST_RADIUS 线性降到 DAMAGE_EDGE。
func _damage_at(dist: float) -> float:
	if dist <= FULL_DAMAGE_DIST:
		return DAMAGE_CENTER
	var t: float = clampf((dist - FULL_DAMAGE_DIST) / (BLAST_RADIUS - FULL_DAMAGE_DIST), 0.0, 1.0)
	return lerpf(DAMAGE_CENTER, DAMAGE_EDGE, t)

func _sync_anim() -> void:
	if _fuse_active:
		if _sprite != null and _sprite.has_method(&"play"):
			_sprite.call(&"play", &"grab")
		return
	super._sync_anim()

func _reset_spawn_state() -> void:
	super._reset_spawn_state()
	_fuse_left = 0.0
	_fuse_active = false
	_weakshot = false
	_detonated = false
