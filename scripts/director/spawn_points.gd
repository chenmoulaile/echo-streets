## 刷怪点选取（候选点过滤 + 环形兜底，全部 static、显式传参）。
## class_name: SpawnPoints
## 挂载节点类型: 不挂载 —— 纯静态工具类（extends RefCounted），由 WaveSpawner 调用。
## 依赖信号: 无
## 抽离理由: PDF 红线「单文件 ≤ 300 行」，wave_spawner.gd 把选点段搬到这里，
##   root / player / rng / fallback_origin 全部显式传入，本层不持有任何节点状态。
class_name SpawnPoints
extends RefCounted

## 从 root 的可见子节点里选一个距玩家足够远的刷怪点。
## 过滤后为空时在 fallback_origin 周围取 10~16m 环形兜底，保证波次不会卡死。
static func pick(
		root: Node3D,
		player: Node3D,
		min_dist: float,
		rng: RandomNumberGenerator,
		fallback_origin: Vector3,
	) -> Vector3:
	var candidates: Array[Vector3] = []
	if root != null:
		for child: Node in root.get_children():
			var marker: Node3D = child as Node3D
			if marker == null or not marker.visible:
				continue
			if player != null and marker.global_position.distance_to(player.global_position) < min_dist:
				continue
			candidates.append(marker.global_position)
	if candidates.is_empty():
		var angle: float = rng.randf() * TAU
		var radius: float = rng.randf_range(10.0, 16.0)
		return fallback_origin + Vector3(cos(angle), 0.0, sin(angle)) * radius
	return candidates[rng.randi_range(0, candidates.size() - 1)]
