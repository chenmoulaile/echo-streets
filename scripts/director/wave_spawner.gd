## 波次生成器（按 WaveConfig 编排刷怪 / 池化复用 / 波次推进）
## class_name: WaveSpawner
## 挂载节点类型: Node3D（需要 transform 作为刷怪点父级参考）
## 依赖信号:
##   监听 —— EventBus.zombie_died（统计本波剩余）
##   发出 —— EventBus.wave_started / wave_cleared / all_waves_cleared /
##           zombie_count_changed / wave_segment_changed / segment_countdown
## 节点路径假设（场景树结构）:
##   WaveSpawner            (Node3D, 本脚本, group "WaveSpawner")
##   ├── SpawnPoints        (Node3D)   ← 子节点即候选刷怪点
##   └── Pools              (Node3D)   ← 运行时挂每种敌人的 ObjectPool
## 与 PDF 的对应: 丧尸池化（同屏 60 只稳定 60 帧）；导演输出刷怪间隔；
##   五段式节奏（PREP/HOLD/BREATH/CLIMAX）由 WaveConfig.kind 驱动。
## 关键修复: WaveConfig 拆到独立文件（内部 class 无 class_name 无法跨文件类型解析）；
##   池引用用 is_empty() 显式判定；真实波次在 Level._enter_tree 塞进（早于 _ready）。
class_name WaveSpawner
extends Node3D

## 本波阶段
enum Phase { IDLE, PREPARE, SPAWNING, WAITING_CLEAR, REST, FINISHED }

@export_group("波次编排")
## 按顺序执行的波次列表。为空时用 fallback_waves 自动生成。
@export var waves: Array[WaveConfig] = []
## 波次列表为空时自动生成的波数
@export var fallback_wave_count: int = 5
## 自动生成时每波数量递增
@export var fallback_base_count: int = 8
@export var fallback_growth: int = 4

@export_group("池化")
@export var pool_initial_size: int = 24
@export var pool_max_size: int = 64

@export_group("刷怪点")
## 刷怪点父节点。其 Marker3D / Node3D 子节点即候选点。
@export var spawn_points_path: NodePath = ^"SpawnPoints"
## 池容器节点。留空时池直接挂在本节点下。
@export var pools_path: NodePath = ^"Pools"
## 刷怪点距玩家最小距离（太近会糊脸，破坏体验）
@export var min_player_distance: float = 8.0

@onready var _spawn_points_root: Node3D = get_node_or_null(spawn_points_path) as Node3D
@onready var _pools_root: Node3D = get_node_or_null(pools_path) as Node3D

var _phase: Phase = Phase.IDLE
var _wave_index: int = -1
var _queue: Array[PackedScene] = []       ## 本波待刷队列
var _spawned_total: int = 0               ## 本波已刷出总数
var _alive: int = 0                       ## 当前存活（含本波与历史残留）
var _timer: float = 0.0
var _countdown_tick: float = 0.0     ## 计时段倒计时广播节流（每 0.1 秒一次）
var _pools: Dictionary = {}               ## PackedScene -> ObjectPool
var _player: Node3D
var _rng := RandomNumberGenerator.new()
## Director 写入的运行时调参（默认 1.0 / 0.0 = 无干预）
var _director_interval: float = 1.0
var _director_special: float = 0.0

func _ready() -> void:
	add_to_group(GameLayers.GROUP_WAVE_SPAWNER)
	_rng.randomize()
	if _pools_root == null:
		_pools_root = self
	EventBus.zombie_died.connect(_on_zombie_died)
	_ensure_waves()

func _exit_tree() -> void:
	if EventBus.zombie_died.is_connected(_on_zombie_died):
		EventBus.zombie_died.disconnect(_on_zombie_died)

func _process(delta: float) -> void:
	# 计时段（PREP 在 REST 阶段 / HOLD 在 SPAWNING·WAITING_CLEAR 阶段）广播倒计时
	if _wave_index >= 0 and _wave_index < waves.size():
		var cfg: WaveConfig = waves[_wave_index]
		if cfg.is_timed():
			_countdown_tick += delta
			if _countdown_tick >= 0.1:
				_countdown_tick = 0.0
				# PREP 的剩余时间看 REST 计时器，HOLD 看守点剩余
				var left: float = _timer if cfg.kind == WaveConfig.Kind.PREP else cfg._hold_left
				EventBus.segment_countdown.emit(maxf(left, 0.0))
			# 守点倒计时归零：停止刷怪并转入等待清空，场上清空后即可结算
			if cfg.tick(delta):
				if _phase == Phase.SPAWNING:
					_queue.clear()
					_phase = Phase.WAITING_CLEAR
				if _phase == Phase.WAITING_CLEAR:
					_check_cleared()
	match _phase:
		Phase.PREPARE, Phase.REST:
			_timer -= delta
			if _timer <= 0.0:
				_begin_wave()
		Phase.SPAWNING:
			_tick_spawn(delta)
		Phase.WAITING_CLEAR:
			pass  # 由 zombie_died / 守点归零推进

# ── 对外控制 ────────────────────────────────────────────────────

## 启动整轮波次。player 用于刷怪点距离过滤。
func start(player: Node3D = null) -> void:
	_player = player
	if _player == null:
		var found: Node = get_tree().get_first_node_in_group(GameLayers.GROUP_PLAYER)
		_player = found as Node3D
	_wave_index = -1
	_phase = Phase.REST
	_timer = 0.0

## 立即停止并清空（玩家死亡 / 关卡重置）
func stop() -> void:
	_phase = Phase.IDLE
	_queue.clear()
	_spawned_total = 0
	for pool: ObjectPool in _pools.values():
		pool.release_all()
	_alive = 0
	EventBus.zombie_count_changed.emit(0)

## 当前波序号（0 起，未开始为 -1）
func current_wave() -> int:
	return _wave_index

func current_phase() -> Phase:
	return _phase

func total_waves() -> int:
	return waves.size()

## 供 Director 每帧写入动态难度输出。参数已由 Director 归一化好，这里只做钳制。
func apply_director_output(interval_multiplier: float, special_ratio_bonus: float) -> void:
	_director_interval = clampf(interval_multiplier, 0.25, 4.0)
	_director_special = clampf(special_ratio_bonus, -0.5, 0.5)

## 跳过当前 PREP 整备段（玩家按 E 提前开门）。仅当前段为 PREP 时生效。
func skip_prep() -> void:
	if _phase != Phase.REST or _wave_index < 0 or _wave_index >= waves.size():
		return
	if waves[_wave_index].kind == WaveConfig.Kind.PREP:
		_timer = 0.0

## 当前存活数（探针用）。
func debug_alive() -> int:
	return _alive

## 跳到指定波（0 起）。清队列、回收全部、重置存活与阶段。只给探针用。
func debug_goto_wave(index: int) -> void:
	_queue.clear()
	for pool: ObjectPool in _pools.values():
		pool.release_all()
	_alive = 0
	_wave_index = index - 1
	_phase = Phase.REST
	_timer = 0.0
	EventBus.zombie_count_changed.emit(0)

# ── 波次流程 ────────────────────────────────────────────────────

func _ensure_waves() -> void:
	if not waves.is_empty():
		WaveFallback.validate_all(waves)
		return
	waves = WaveFallback.build(fallback_wave_count, fallback_base_count, fallback_growth, pool_initial_size)

func _begin_wave() -> void:
	_wave_index += 1
	if _wave_index >= waves.size():
		_phase = Phase.FINISHED
		EventBus.all_waves_cleared.emit()
		return
	var cfg: WaveConfig = waves[_wave_index]
	cfg.begin()
	_countdown_tick = 0.0
	EventBus.wave_segment_changed.emit(_wave_index, int(cfg.kind), WaveConfig.label(int(cfg.kind)))
	# PREP 整备段：不开队列、不刷怪，倒计时结束自动进下一段
	if cfg.kind == WaveConfig.Kind.PREP:
		_phase = Phase.REST
		_timer = maxf(cfg.prepare_time, 0.0)
		return
	_build_queue(cfg)
	_spawned_total = 0
	_phase = Phase.SPAWNING
	_timer = 0.0
	EventBus.wave_started.emit(_wave_index, cfg.total_count)

## 队列混编本体在 wave_fallback.gd（_queue 原对象传引用，随机序列不变）
func _build_queue(cfg: WaveConfig) -> void:
	WaveFallback.build_queue(_queue, cfg, _wave_index, _director_special, _rng)

func _tick_spawn(delta: float) -> void:
	# 本段不允许刷怪（PREP 误进 / HOLD 归零后）：空转等待
	if not waves[_wave_index].allows_spawn():
		_timer = 0.2
		return
	if _queue.is_empty():
		_phase = Phase.WAITING_CLEAR
		_check_cleared()
		return
	_timer -= delta
	if _timer > 0.0:
		return
	var cfg: WaveConfig = waves[_wave_index]
	# 同屏上限：达到就等下一帧，不扩容（保帧率优先）
	if _alive >= cfg.max_alive:
		_timer = 0.15
		return
	_spawn_next(cfg)
	# Director 压力输出作用于刷怪间隔：高压时乘数 > 1 → 拉长间隔给玩家喘息
	_timer = maxf(cfg.spawn_interval * _director_interval, 0.02)

func _spawn_next(cfg: WaveConfig) -> void:
	var scene: PackedScene = _queue.pop_back()
	if scene == null:
		return
	var pool: ObjectPool = _get_pool(scene)
	if pool == null:
		return
	var zombie: Node = pool.acquire()
	if zombie == null:
		return  # 池满，丢弃本次（队列已出队，等价于跳过）
	var pos: Vector3 = SpawnPoints.pick(_spawn_points_root, _player, min_player_distance, _rng, global_position)
	var z3d: Node3D = zombie as Node3D
	if z3d != null:
		z3d.global_position = pos
		# 面向场地中心（玩家大致所在），避免生成即背对
		if _player != null:
			var flat: Vector3 = _player.global_position - pos
			flat.y = 0.0
			if flat.length_squared() > 0.01:
				z3d.rotation.y = atan2(-flat.x, -flat.z)
	_apply_difficulty(zombie, cfg)
	_spawned_total += 1
	_alive += 1
	EventBus.zombie_count_changed.emit(_alive)

## 难度曲线本体在 spawn_difficulty.gd（出池后立刻施加）
func _apply_difficulty(zombie: Node, cfg: WaveConfig) -> void:
	SpawnDifficulty.apply(zombie, cfg)

## 池外刷怪入口（BOSS 召唤物 / 特感呼叫共用，审计 §4 契约，签名不得改）。
## 走 _get_pool().acquire()，落位 pos，cfg 非空时施加难度；计入 _alive 并广播。池耗尽返回 null。
func spawn_external(scene: PackedScene, pos: Vector3, cfg: WaveConfig = null) -> Node:
	if scene == null:
		return null
	var pool: ObjectPool = _get_pool(scene)
	if pool == null:
		return null
	var unit: Node = pool.acquire()
	if unit == null:
		return null
	var u3d: Node3D = unit as Node3D
	if u3d != null:
		u3d.global_position = pos
	if cfg != null:
		_apply_difficulty(unit, cfg)
	_alive += 1
	EventBus.zombie_count_changed.emit(_alive)
	return unit

func _on_zombie_died(_zombie: Node, _killer: Node) -> void:
	_alive = maxi(_alive - 1, 0)
	EventBus.zombie_count_changed.emit(_alive)
	if _phase == Phase.WAITING_CLEAR:
		_check_cleared()

func _check_cleared() -> void:
	if _phase != Phase.WAITING_CLEAR:
		return
	# 守点段在坚持时长归零前不算清空（allows_clear false）
	if not waves[_wave_index].allows_clear():
		return
	if _alive > 0 or not _queue.is_empty():
		return
	EventBus.wave_cleared.emit(_wave_index)
	if _wave_index + 1 >= waves.size():
		_phase = Phase.FINISHED
		EventBus.all_waves_cleared.emit()
		return
	_phase = Phase.REST
	_timer = maxf(waves[_wave_index].rest_time, 0.0)

# ── 池与刷怪点 ──────────────────────────────────────────────────

func _get_pool(scene: PackedScene) -> ObjectPool:
	var cached: ObjectPool = _pools.get(scene) as ObjectPool
	if cached != null and is_instance_valid(cached):
		return cached
	var pool := ObjectPool.new()
	pool.name = "Pool_%s" % scene.resource_path.get_file().get_basename()
	pool.scene = scene
	pool.initial_size = pool_initial_size
	pool.max_size = pool_max_size
	pool.auto_expand = true
	_pools_root.add_child(pool)
	_pools[scene] = pool
	return pool
