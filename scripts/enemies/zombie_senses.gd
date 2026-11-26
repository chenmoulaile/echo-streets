## 丧尸感知工具层（目标选取 / 视线 / 精灵朝向，全部 static、显式传参）。
## class_name: ZombieSenses
## 挂载节点类型: 不挂载 —— 纯静态工具类（extends RefCounted），由 Zombie 调用。
## 依赖信号: 无
## 抽离理由: PDF 红线「单文件 ≤ 300 行」，zombie.gd 把感知与朝向段搬到这里，
##   本体只留转发；与 zombie_steering.gd 同一模式（调用方显式传参，不持有状态）。
class_name ZombieSenses
extends RefCounted

## 目标是否仍有效（非空且存活）。没有 is_alive 方法的节点视为存活，
## 与 ZombieSteering.node_alive 的语义一致，测试替身也能被追击。
static func target_valid(target: Node3D) -> bool:
	if target == null:
		return false
	return ZombieSteering.node_alive(target)

## 就近选敌：在 players 里找距 self_pos 最近且存活的 Node3D，无可选返回 null。
## 丢目标计时的复位由调用方在拿到非 null 结果后自己做（本层不持有调用方状态）。
static func acquire_target(self_pos: Vector3, players: Array[Node]) -> Node3D:
	var best: Node3D = null
	var best_dist: float = INF
	for node: Node in players:
		var candidate: Node3D = node as Node3D
		if candidate == null:
			continue
		if not ZombieSteering.node_alive(candidate):
			continue
		var d: float = self_pos.distance_squared_to(candidate.global_position)
		if d < best_dist:
			best_dist = d
			best = candidate
	return best

## 视线检测：从自身胸口（+1m）到目标胸口，命中自身则忽略，命中目标则可见。
## 目标为空直接 false（与拆分前 Zombie._has_line_of_sight 的守卫一致）。
static func has_line_of_sight(
		world: World3D,
		self_rid: RID,
		self_pos: Vector3,
		target: Node3D,
		mask: int,
	) -> bool:
	if target == null:
		return false
	return ZombieSteering.has_line_of_sight(
		world,
		self_rid,
		self_pos + Vector3.UP * 1.0,
		target.global_position + Vector3.UP * 1.0,
		target,
		mask,
	)

## billboard 精灵不转向；只按目标在左/右决定 flip_h（计算在 ZombieSteering）。
## 精灵或目标缺位时静默返回，不打断物理帧。
static func update_sprite_facing(
		sprite: Sprite3D,
		camera: Camera3D,
		self_pos: Vector3,
		target: Node3D,
	) -> void:
	if sprite == null or target == null:
		return
	ZombieSteering.sprite_flip_h(sprite, camera, self_pos, target.global_position)
