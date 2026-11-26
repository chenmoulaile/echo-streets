## 出池难度曲线（波次乘数施加，全部 static、显式传参）。
## class_name: SpawnDifficulty
## 挂载节点类型: 不挂载 —— 纯静态工具类（extends RefCounted），由 WaveSpawner 调用。
## 依赖信号: 无
## 抽离理由: PDF 红线「单文件 ≤ 300 行」+ 给后续 bundle（boss / pacing）腾行数余量，
##   wave_spawner.gd 把难度规则搬到这里，本体只留一行转发。
class_name SpawnDifficulty
extends RefCounted

## 难度曲线：波次乘数在出池后立刻施加（Zombie 的 _on_pool_acquired 已复位基础值）。
## 非 Zombie 实例静默跳过（召唤物走各自路径，不吃波次乘数）。
static func apply(zombie: Node, cfg: WaveConfig) -> void:
	var z: Zombie = zombie as Zombie
	if z == null:
		return
	z.move_speed *= maxf(cfg.speed_multiplier, 0.1)
	z.max_health *= maxf(cfg.health_multiplier, 0.1)
	if z.health_node() != null:
		var hp: HealthComponent = z.health_node()
		hp.max_health = z.max_health
		hp.reset_health()
