## 尖啸者：呼叫尸群聚集（PDF p.5 R12，审计 §5.6 B.3）。
## class_name: ZombieScreamer
## 挂载节点类型: CharacterBody3D（scenes/zombie_screamer.tscn 根，extends Zombie）
## 可学习点: 前摇 1.2 秒内打它一下就打断，且打断后进 8 秒冷却。
##           全局限流：任意 6 秒内全场景只许成功呼叫一次（static 时间戳跨实例共享）。
## 依赖: ZombieSkill / WaveSpawner.spawn_external（召唤走既有池化通道）
class_name ZombieScreamer
extends Zombie

const SCREAM_RANGE_MIN := 5.0
const SCREAM_RANGE_MAX := 22.0
const FIRST_SEEN_DELAY := 1.5
const WINDUP_TIME := 1.2
const SUMMON_COUNT := 6
const SUMMON_MAX_FROM_SELF := 20.0
const SUMMON_MIN_FROM_PLAYER := 8.0
const COOLDOWN := 14.0
const INTERRUPT_COOLDOWN := 8.0
const GLOBAL_RATE_WINDOW_MS := 6000

## 全局限流时间戳（static：跨实例共享，任意 6 秒内只许一次成功呼叫）
static var _last_success_ms: int = -1000000

const FODDER_SCENE := preload("res://scenes/zombie_fodder.tscn")

var _skill: ZombieSkill = ZombieSkill.new(ZombieSkill.Skill.SCREAM)
var _seen_time: float = 0.0
var _windup: bool = false
## _windup_left 复用父类 Zombie 的同名字段（子类重复声明会解析失败）

func _ready() -> void:
	super._ready()

func _tick_chase(delta: float) -> void:
	_skill.tick_cooldown(delta)
	if _windup:
		_tick_windup(delta)
		return
	if _skill.ready() and _target != null and _target_valid() and _has_line_of_sight():
		_seen_time += delta
		var to_target: Vector3 = _target.global_position - global_position
		to_target.y = 0.0
		var dist: float = to_target.length()
		if _seen_time >= FIRST_SEEN_DELAY \
				and dist >= SCREAM_RANGE_MIN and dist <= SCREAM_RANGE_MAX \
				and _global_slot_free():
			_windup = true
			_windup_left = WINDUP_TIME
			ZombieSkill.announce(int(ZombieSkill.Skill.SCREAM), self)
			return
	super._tick_chase(delta)

func _tick_windup(delta: float) -> void:
	_decelerate(delta)
	_windup_left = maxf(_windup_left - delta, 0.0)
	if _windup_left <= 0.0:
		_windup = false
		_scream()

## 呼叫本体：占用全局限流名额，向合法刷怪点 spawn 6 只杂鱼。
func _scream() -> void:
	if not _global_slot_free():
		# 名额被占：视为一次被压制的呼叫，进打断级冷却
		_skill.start_cooldown(INTERRUPT_COOLDOWN)
		return
	_last_success_ms = Time.get_ticks_msec()
	_skill.start_cooldown(COOLDOWN)
	var spawner := ZombieSkill.find_spawner(get_tree())
	for i: int in SUMMON_COUNT:
		var pos := _pick_summon_pos(spawner)
		if spawner != null:
			spawner.spawn_external(FODDER_SCENE, pos)

## 取一个召唤点：距自己 ≤20 米且距玩家 ≥8 米的刷怪点，缺格兜底为自身周环。
func _pick_summon_pos(spawner: WaveSpawner) -> Vector3:
	var candidates: Array[Vector3] = []
	if spawner != null:
		var points := spawner.get_node_or_null(^"SpawnPoints") as Node3D
		if points != null:
			var player: Node3D = _target as Node3D
			for c: Node in points.get_children():
				var m := c as Node3D
				if m == null:
					continue
				if m.global_position.distance_to(global_position) > SUMMON_MAX_FROM_SELF:
					continue
				if player != null \
						and m.global_position.distance_to(player.global_position) < SUMMON_MIN_FROM_PLAYER:
					continue
				candidates.append(m.global_position)
	if candidates.is_empty():
		var angle := randf() * TAU
		return global_position + Vector3(cos(angle) * 5.0, 0.0, sin(angle) * 5.0)
	return candidates[randi() % candidates.size()]

static func _global_slot_free() -> bool:
	return Time.get_ticks_msec() - _last_success_ms >= GLOBAL_RATE_WINDOW_MS

func _enter_state(next: State) -> void:
	super._enter_state(next)
	if next == State.STAGGER or next == State.DEAD:
		if _windup:
			# 前摇被打断：不召唤 + 8 秒冷却（审计 §5.6 B.3 可学习点）
			_windup = false
			_windup_left = 0.0
			_skill.start_cooldown(INTERRUPT_COOLDOWN)

func _sync_anim() -> void:
	if _windup:
		if _sprite != null and _sprite.has_method(&"play"):
			_sprite.call(&"play", &"attack", true)
		return
	super._sync_anim()

func _reset_spawn_state() -> void:
	super._reset_spawn_state()
	_seen_time = 0.0
	_windup = false
	_windup_left = 0.0
	_skill.start_cooldown(0.0)
