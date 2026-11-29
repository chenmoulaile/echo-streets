## 特感技能公共底座（specials bundle，审计 §5.6 A）。
## class_name: ZombieSkill
## 挂载节点类型: 不是节点 —— extends RefCounted，由各特感脚本实例化持有。
## 依赖信号: EventBus.special_skill_started（announce 转发）
## 设计约束: 每个特感脚本持有一个技能对象；_reset_spawn_state() 里复位冷却，
##           保证回池再出池后技能完整重置（审计 §5.6 D.a 断言口径）。
class_name ZombieSkill
extends RefCounted

enum Skill { CHARGE, EXPLODE, SCREAM, HOOK }

## 冷却剩余秒数。> 0 表示技能不可用。
var cooldown_left: float = 0.0
## 技能种类（探针与 HUD 识别用）。
var kind: Skill = Skill.CHARGE

func _init(skill_kind: Skill = Skill.CHARGE, initial_cooldown: float = 0.0) -> void:
	kind = skill_kind
	cooldown_left = maxf(initial_cooldown, 0.0)

## 推进冷却。特感在 _tick_chase 开头调用。
func tick_cooldown(delta: float) -> void:
	if cooldown_left > 0.0:
		cooldown_left = maxf(cooldown_left - delta, 0.0)

## 技能是否可用。
func ready() -> bool:
	return cooldown_left <= 0.0

## 进入冷却。
func start_cooldown(seconds: float) -> void:
	cooldown_left = maxf(seconds, 0.0)

## 打断钩子：受击硬直 / 死亡时由特感的 _enter_state 调用，子类按需覆盖。
func interrupt() -> void:
	pass

## 找到场景里的 WaveSpawner（尖啸者呼叫共用 spawn_external 的入口）。
static func find_spawner(tree: SceneTree) -> WaveSpawner:
	if tree == null:
		return null
	return tree.get_first_node_in_group(GameLayers.GROUP_WAVE_SPAWNER) as WaveSpawner

## 广播技能起手（探针断言与将来 HUD 提示用）。
static func announce(skill_kind: int, user: Node) -> void:
	EventBus.special_skill_started.emit(skill_kind, user)
