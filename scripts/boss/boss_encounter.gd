## 章节 BOSS 触发与通关扣留。
## class_name BossEncounter
## 挂载节点类型: Node（BossEncounter.ensure(level, spawner) 幂等挂在关卡根下）
## 契约（审计 §4）:
##   - 触发点 = EventBus.wave_started 且 wave_index == def.wave（-1 = 本章最后一波，
##     即 spawner.total_waves() - 1）。pacing 改波次类型不影响触发。
##   - 高潮段开始置 GameManager.chapter_clear_held = true，1.2 秒后在 def.pos 生成
##     BOSS 并发 boss_spawned；boss_died 时清算召唤物、解除扣留并 request_chapter_clear。
##   - 玩家死亡（game_state_changed == DEAD）时 boss.abort() 并解除扣留。
class_name BossEncounter
extends Node

const Roster := preload("res://scripts/boss/boss_roster.gd")
const BOSS_SCENE := preload("res://scenes/boss.tscn")
const SPAWN_DELAY := 1.2

static func ensure(level: Node, spawner: WaveSpawner) -> Node:
	if level == null or not level.is_inside_tree():
		return null
	var found: Node = level.get_node_or_null(^"BossEncounter")
	if found != null:
		return found
	var enc: BossEncounter = BossEncounter.new()
	enc.name = "BossEncounter"
	enc._spawner = spawner
	level.add_child(enc)
	return enc

var _spawner: WaveSpawner
var _boss: Node

func _ready() -> void:
	EventBus.wave_started.connect(_on_wave_started)
	EventBus.boss_died.connect(_on_boss_died)
	EventBus.game_state_changed.connect(_on_game_state)

func _chapter_def() -> Dictionary:
	var level := get_parent()
	if level == null or not level.has_method(&"chapter_data"):
		return {}
	var data: Variant = level.call(&"chapter_data")
	if data == null:
		return {}
	return Roster.def_for(String(data.get("id")))

func _target_wave(def: Dictionary) -> int:
	var w: int = int(def.get("wave", -1))
	if w >= 0:
		return w
	return _spawner.total_waves() - 1 if _spawner != null else -1

func _on_wave_started(wave_index: int, _total: int) -> void:
	if _boss != null and is_instance_valid(_boss):
		return
	var def := _chapter_def()
	if def.is_empty() or wave_index != _target_wave(def):
		return
	# 高潮段开始：扣留通关，等 BOSS 死亡（或玩家死亡）再放行
	GameManager.chapter_clear_held = true
	get_tree().create_timer(SPAWN_DELAY).timeout.connect(_spawn_boss.bind(def))

func _spawn_boss(def: Dictionary) -> void:
	if is_inside_tree():
		debug_spawn_with(def)

## 探针与调试入口：直接生成本章 BOSS（幂等，重复调用返回同一节点）
func debug_spawn() -> Node:
	var def := _chapter_def()
	if def.is_empty():
		def = Roster.first_def()
	return debug_spawn_with(def)

func debug_spawn_with(def: Dictionary) -> Node:
	if def.is_empty():
		return null
	if _boss != null and is_instance_valid(_boss):
		return _boss
	var world: Node = get_parent().get_node_or_null(^"World")
	if world == null:
		return null
	var boss: Node = BOSS_SCENE.instantiate()
	boss.call(&"configure", def)
	world.add_child(boss)
	boss.global_position = def.get("pos", Vector3.ZERO)
	_boss = boss
	EventBus.boss_spawned.emit(boss, String(def.get("title", "BOSS")), float(def.get("max_health", 1000.0)))
	return boss

func _on_boss_died(boss: Node, killer: Node) -> void:
	if boss != _boss:
		return
	# 召唤物走正常死亡流程（计入击杀），不直接 free
	var src: Node = killer
	if src == null:
		src = get_tree().get_first_node_in_group(GameLayers.GROUP_PLAYER)
	for m: Node in get_tree().get_nodes_in_group(BossBase.MINION_GROUP):
		if not m.has_method(&"take_damage"):
			continue
		if m.has_method(&"is_active_zombie") and not m.call(&"is_active_zombie"):
			continue
		m.call(&"take_damage", 99999.0, false, src)
	GameManager.chapter_clear_held = false
	GameManager.request_chapter_clear()

func _on_game_state(new_state: int) -> void:
	if new_state != int(GameManager.GameState.DEAD):
		return
	GameManager.chapter_clear_held = false
	if _boss != null and is_instance_valid(_boss):
		_boss.call(&"abort")
