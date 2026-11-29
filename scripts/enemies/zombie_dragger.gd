## 拖曳者（降级版「长舌拖拽」，PDF p.5 R13，审计 §5.6 B.4）：
## 原设计持续束缚太重，降级为一次性钩拽 —— 命中后玩家被拉向拖曳者并短暂失控。
## class_name: ZombieDragger
## 挂载节点类型: CharacterBody3D（scenes/zombie_dragger.tscn 根，extends Zombie）
## 数值（审计 §5.6 B.4）: max_health 90 / move_speed 3.2 / attack_damage 10（场景里配）。
## 可学习点: 前摇 0.45 秒就是躲钩窗口 —— 横向走一步让舌线脱靶（脱靶冷却缩短到 4 秒）。
## 依赖: ZombieSkill / Player.apply_stagger（6.0 m/s × 0.6 s = 3.6 米拉近）
class_name ZombieDragger
extends Zombie

const HOOK_RANGE_MIN := 6.0
const HOOK_RANGE_MAX := 14.0
const HOOK_WINDUP := 0.45
const HOOK_COOLDOWN := 9.0
const HOOK_MISS_COOLDOWN := 4.0
const HOOK_INTERRUPT_COOLDOWN := 2.0
const PULL_SPEED := 6.0
const PULL_TIME := 0.6
const TONGUE_SHOW_TIME := 0.45
const TONGUE_COLOR := Color(0.45, 0.08, 0.08)

var _skill: ZombieSkill = ZombieSkill.new(ZombieSkill.Skill.HOOK, 1.5)
var _windup: bool = false
## _windup_left 复用父类 Zombie 的同名字段（子类重复声明会解析失败）
var _tongue: MeshInstance3D

func _ready() -> void:
	super._ready()

func _exit_tree() -> void:
	_drop_tongue()

func _tick_chase(delta: float) -> void:
	_skill.tick_cooldown(delta)
	if _windup:
		_tick_windup(delta)
		return
	if _skill.ready() and _target != null and _target_valid():
		var to_target: Vector3 = _target.global_position - global_position
		to_target.y = 0.0
		var dist: float = to_target.length()
		if dist >= HOOK_RANGE_MIN and dist <= HOOK_RANGE_MAX and _has_line_of_sight():
			_windup = true
			_windup_left = HOOK_WINDUP
			ZombieSkill.announce(int(ZombieSkill.Skill.HOOK), self)
			return
	super._tick_chase(delta)

func _tick_windup(delta: float) -> void:
	_decelerate(delta)
	if _target == null or not _target_valid():
		_windup = false
		return
	_windup_left = maxf(_windup_left - delta, 0.0)
	if _windup_left <= 0.0:
		_windup = false
		_fire_hook()

## 钩拽：口部 → 玩家胸口投射线（MASK_HITSCAN，排除自身）。
## 命中目标 = 拉近 + 失控；命中墙体 = 脱靶，冷却缩到 4 秒。
func _fire_hook() -> void:
	var player := _target as Node3D
	if player == null:
		return
	var from := global_position + Vector3.UP * 0.9
	var to := player.global_position + Vector3.UP * 1.2
	var hit := _ray_hit(from, to)
	var collider: Object = hit.get("collider")
	var hit_target: bool = collider == _target \
		or (collider is Node and (collider as Node).get_parent() == _target)
	if hit_target:
		var dir: Vector3 = global_position - player.global_position
		dir.y = 0.0
		if dir.length_squared() > 0.0001:
			player.call(&"apply_stagger", dir.normalized(), PULL_SPEED, PULL_TIME)
		_show_tongue(from, to)
		_skill.start_cooldown(HOOK_COOLDOWN)
	else:
		_skill.start_cooldown(HOOK_MISS_COOLDOWN)

func _ray_hit(from: Vector3, to: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	# 勘误（审计 §5.6 B.4）：spec 写 MASK_HITSCAN，但该掩码不含 PLAYER 层
	# （那是武器打丧尸的口径，射线会直接穿过玩家）。钩拽要打的是玩家本体，
	# 改用 WORLD | PLAYER：命中墙体 = 脱靶，命中玩家胶囊 = 拉近。
	var q := PhysicsRayQueryParameters3D.create(
		from, to, GameLayers.WORLD | GameLayers.PLAYER, [get_rid()])
	return space.intersect_ray(q)

## 0.45 秒的暗红舌：BoxMesh 从口部对准玩家胸口，无光照（审计 §5.6 B.4）。
func _show_tongue(from: Vector3, to: Vector3) -> void:
	_drop_tongue()
	var length: float = from.distance_to(to)
	if length < 0.2:
		return
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.05, 0.05, length)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = TONGUE_COLOR
	mesh.material = mat
	_tongue = MeshInstance3D.new()
	_tongue.mesh = mesh
	add_child(_tongue)
	_tongue.global_position = (from + to) * 0.5
	_tongue.look_at(to, Vector3.UP)
	var timer := get_tree().create_timer(TONGUE_SHOW_TIME)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(self):
			_drop_tongue())

func _drop_tongue() -> void:
	if _tongue != null and is_instance_valid(_tongue):
		_tongue.queue_free()
	_tongue = null

func _enter_state(next: State) -> void:
	super._enter_state(next)
	if next == State.STAGGER or next == State.DEAD:
		if _windup:
			_windup = false
			_windup_left = 0.0
			_skill.start_cooldown(HOOK_INTERRUPT_COOLDOWN)
		if next == State.DEAD:
			_drop_tongue()

func _sync_anim() -> void:
	if _windup:
		if _sprite != null and _sprite.has_method(&"play"):
			_sprite.call(&"play", &"grab")
		return
	super._sync_anim()

func _reset_spawn_state() -> void:
	super._reset_spawn_state()
	_windup = false
	_windup_left = 0.0
	_skill.start_cooldown(1.5)
	_drop_tongue()
