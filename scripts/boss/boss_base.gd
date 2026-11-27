## BOSS 基类：三阶段状态机 + 伤害结算（装甲/弱点/惩罚窗口）+ 死亡编排。
## class_name BossBase；挂 scenes/boss.tscn 根（CharacterBody3D）。契约（审计 §4）: 绝不进 GROUP_ZOMBIE（否则被推挤/分离力/探针计数/存活统计误认），
##   可被击中靠 collision_layer = ZOMBIE 与 Weakspot 入组；死亡不发 zombie_died（扣坏
##   存活计数），走 boss_died，节点保留 3.0 秒让协程的 await 自然走完；受击霸体。
class_name BossBase
extends CharacterBody3D

enum State { ENTER, CHASE, TELEGRAPH, ACTIVE, RECOVER, STAGGER, DEAD }

const MINION_GROUP := "BossMinion"
const TURN_SPEED := 150.0                 ## 度/秒（规格值）
const TINT_COLOR := Color(0.45, 0.06, 0.06)
const DEATH_HOLD := 3.0

signal lock_done                          ## 锁定段（前摇/恢复/踉跄）计时归零

var def: Dictionary = {}
var _phase: int = 1
var _state: State = State.ENTER
var _health: HealthComponent
var _sprite: Sprite3D
var _mat: ShaderMaterial
var _sprite_base_y: float = 0.0
var _player: Node3D
var _spawner: WaveSpawner
var _lock_left: float = 0.0
var _move_busy: bool = false              ## 招式协程运行中，禁止大脑再开新招
var _gap_left: float = 0.0                ## 招与招之间的 idle_gap
var _cooldowns: Dictionary = {}           ## move 名 -> 剩余秒
var _dead_emitted: bool = false
var _aborting: bool = false

func configure(d: Dictionary) -> void:
	## 入树前调用：max_health / 速度表 / 精灵前缀 / pixel_size 全在 def 里
	def = d

func _ready() -> void:
	add_to_group("Boss")
	collision_layer = GameLayers.ZOMBIE
	collision_mask = GameLayers.MASK_ZOMBIE_BODY
	_health = get_node_or_null(^"HealthComponent") as HealthComponent
	_sprite = get_node_or_null(^"Sprite3D") as Sprite3D
	if _sprite != null:
		_sprite_base_y = _sprite.position.y
		_mat = _sprite.material_override as ShaderMaterial
		if def.has("sprite"):
			_sprite.set(&"frame_prefix", String(def["sprite"]))
		if def.has("pixel_size"):
			_sprite.pixel_size = float(def["pixel_size"])
	# PackedScene 不序列化运行时分组，照 zombie.gd 的做法在 _ready 幂等补
	var weak: Node = get_node_or_null(^"Weakspot")
	if weak != null and not weak.is_in_group(GameLayers.GROUP_WEAKSPOT):
		weak.add_to_group(GameLayers.GROUP_WEAKSPOT)
	if _health != null:
		_health.max_health = float(def.get("max_health", 1000.0))
		_health.reset_health()
		_health.died.connect(_on_died)
	_player = get_tree().get_first_node_in_group(GameLayers.GROUP_PLAYER) as Node3D
	_spawner = get_tree().get_first_node_in_group(GameLayers.GROUP_WAVE_SPAWNER) as WaveSpawner
	_gap_left = BossRoster.f(def, "idle_gap", 0, 1.0)

func _physics_process(delta: float) -> void:
	if _state == State.DEAD:
		return
	_tick_lock(delta)
	for key: String in _cooldowns:
		_cooldowns[key] = maxf(float(_cooldowns[key]) - delta, 0.0)
	match _state:
		State.ENTER, State.CHASE:
			_tick_chase(delta)
		State.ACTIVE:
			pass  # 速度已由招式协程（charge）写入，这里只负责走 move_and_slide
		_:
			velocity.x = 0.0
			velocity.z = 0.0
	velocity = ZombieSteering.apply_gravity(velocity, is_on_floor(), 1.0, delta)
	move_and_slide()
	_tick_brain(delta)

func _tick_chase(delta: float) -> void:
	if _state == State.ENTER:
		_state = State.CHASE
	if _player == null:
		return
	var to: Vector3 = _player.global_position - global_position
	to.y = 0.0
	if to.length_squared() < 0.01:
		return
	var dir := to.normalized()
	var speed: float = BossRoster.f(def, "speed", _phase - 1, 2.0)
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	# billboard 朝向只影响读感：150°/秒 渐进转向，不做瞬时 look_at
	var target_yaw := atan2(-dir.x, -dir.z)
	rotation.y = rotate_toward(rotation.y, target_yaw, deg_to_rad(TURN_SPEED) * delta)

func _tick_brain(delta: float) -> void:
	if _move_busy or _aborting or _player == null:
		return
	_gap_left = maxf(_gap_left - delta, 0.0)
	if _gap_left > 0.0:
		return
	var move := _pick_move()
	if move.is_empty():
		return
	_move_busy = true
	_cooldowns[move] = BossRoster.move_cooldown(def, move, _phase)
	match move:
		"slam":
			BossMoves.slam(self)
		"charge":
			BossMoves.charge(self)
		"summon":
			BossMoves.summon(self)

func _pick_move() -> String:
	var pool: Array[String] = []
	for m: String in ["slam", "summon"]:
		if float(_cooldowns.get(m, 0.0)) <= 0.0:
			pool.append(m)
	if BossRoster.charge_enabled(def, _phase) and float(_cooldowns.get("charge", 0.0)) <= 0.0:
		pool.append("charge")
	return "" if pool.is_empty() else pool[randi_range(0, pool.size() - 1)]

# ── 锁定段原语（前摇 / 恢复 / 踉跄共用一套计时）────────────────

func telegraph(t: float) -> void:
	_begin_lock(State.TELEGRAPH, t)

func recover(t: float) -> void:
	_begin_lock(State.RECOVER, t)

func enter_stagger(t: float) -> void:
	_begin_lock(State.STAGGER, t)

func set_active() -> void:
	if _state != State.DEAD and not _aborting:
		_state = State.ACTIVE

func _begin_lock(s: State, t: float) -> void:
	if _state == State.DEAD or _aborting:
		return
	_state = s
	_lock_left = maxf(t, 0.0)

func _tick_lock(delta: float) -> void:
	if _lock_left <= 0.0:
		return
	_lock_left = maxf(_lock_left - delta, 0.0)
	if _lock_left <= 0.0 and _state != State.DEAD:
		_state = State.CHASE
		lock_done.emit()

func begin_move() -> void:
	_move_busy = true

func move_finished() -> void:
	if _aborting or _state == State.DEAD:
		return
	_move_busy = false
	_gap_left = BossRoster.f(def, "idle_gap", _phase - 1, 1.0)

## 玩家死亡时由 BossEncounter 调用：停大脑、唤醒挂起协程、清水平速度
func abort() -> void:
	_aborting = true
	_lock_left = 0.0
	lock_done.emit()
	velocity.x = 0.0
	velocity.z = 0.0

func is_aborted() -> bool:
	return _aborting or _state == State.DEAD

# ── 伤害结算 ────────────────────────────────────────────────────

## 窗口 = TELEGRAPH / RECOVER / STAGGER：弱点 weakspot×punish（22×2×3=132，
## 验收口径）；P3 SEAL 平时 weakspot×0.15（=6.6）；summon 前摇 ×2.5 优先。
func damage_mult(is_weakspot: bool) -> float:
	var sealed: bool = _phase >= 3 and String(def.get("p3_rule", "")) == "SEAL"
	if is_weakspot:
		if get_meta(&"summon_bonus", false):
			return BossRoster.weak_mult(def) * BossMoves.SUMMON_BONUS
		if _in_window():
			return BossRoster.weak_mult(def) * BossRoster.punish_mult(def)
		if sealed:
			return BossRoster.weak_mult(def) * 0.15
		return BossRoster.weak_mult(def)
	return 0.0 if sealed else 1.0 - BossRoster.armor(def)

func take_damage(amount: float, is_weakspot: bool = false, source: Node = null) -> float:
	if _state == State.DEAD or _health == null:
		return 0.0
	var dealt: float = _health.apply_damage(amount * damage_mult(is_weakspot), source)
	if dealt > 0.0:
		EventBus.zombie_hit.emit(self, dealt, is_weakspot)
		EventBus.boss_health_changed.emit(_health.current_health(), _health.max_health)
		_update_phase()
	return dealt

func _update_phase() -> void:
	var ratio: float = _health.health_ratio()
	var p: int = 3 if ratio <= 0.3 else (2 if ratio <= 0.6 else 1)
	if p == _phase:
		return
	_phase = p
	_apply_phase_look()
	EventBus.boss_phase_changed.emit(self, _phase)

func _apply_phase_look() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter(&"tint_color", TINT_COLOR)
	_mat.set_shader_parameter(&"tint_amount", 0.35 if _phase == 2 else (0.6 if _phase == 3 else 0.0))

func _on_died(source: Node) -> void:
	if _dead_emitted:
		return
	_dead_emitted = true
	_state = State.DEAD
	velocity = Vector3.ZERO
	if _sprite != null and _sprite.has_method(&"play"):
		_sprite.call(&"play", &"death", true)
	EventBus.boss_died.emit(self, source)
	get_tree().create_timer(DEATH_HOLD).timeout.connect(queue_free)

## 召唤物走 spawn_external（契约签名），入 BossMinion 组供死亡清算
func spawn_minions(count: int, min_dist: float = 8.0) -> void:
	if _spawner == null:
		return
	var scene: PackedScene = load("res://scenes/zombie_fodder.tscn") as PackedScene
	if scene == null:
		return
	var holder := _spawner.get_node_or_null(^"SpawnPoints") as Node3D
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for _i: int in count:
		var pos := SpawnPoints.pick(holder, _player, min_dist, rng, global_position)
		var minion: Node = _spawner.spawn_external(scene, pos)
		if minion != null:
			minion.add_to_group(MINION_GROUP)

## 震地结算：以 center 为圆心，水平距离 ≤ R 且视线未被 WORLD 挡住才扣血。
func shockwave(center: Vector3, radius: float, damage: float) -> void:
	if _player == null:
		return
	var flat: Vector3 = _player.global_position - center
	flat.y = 0.0
	if flat.length() > radius:
		return
	var from := center + Vector3(0.0, 1.2, 0.0)
	var to := _player.global_position + Vector3(0.0, 1.2, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, GameLayers.WORLD)
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return
	BossMoves.hit_player(self, damage)

## 水平朝向与指向 point 方向的点积（正面/背面判定与探针用）
func facing_dot(point: Vector3) -> float:
	var fwd: Vector3 = (-global_transform.basis.z).normalized()
	var to: Vector3 = point - global_position
	to.y = 0.0
	if to.length_squared() < 0.0001:
		return 1.0
	return fwd.dot(to.normalized())

func lock_dir() -> Vector3:
	if _player == null:
		return -global_transform.basis.z
	var d: Vector3 = _player.global_position - global_position
	d.y = 0.0
	return d.normalized() if d.length_squared() > 0.0001 else -global_transform.basis.z

# ── 调试接口 ────────────────────────────────────────────────────

func phase() -> int:
	return _phase

func health_node() -> HealthComponent:
	return _health

func debug_state() -> String:
	return str(State.keys()[_state])

func debug_force_phase(p: int) -> void:
	_phase = clampi(p, 1, 3)
	_apply_phase_look()
	EventBus.boss_phase_changed.emit(self, _phase)

func _in_window() -> bool:
	return _state == State.TELEGRAPH or _state == State.RECOVER or _state == State.STAGGER
