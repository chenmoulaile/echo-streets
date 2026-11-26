## 波次编排的纯规则层（占位生成 / 配置校验 / 刷怪队列混编；未配置时的开箱兜底）。
## class_name: WaveFallback
## 挂载节点类型: 不挂载 —— 纯静态工具类（extends RefCounted），由 WaveSpawner 调用。
## 依赖信号: 无（告警/报错文本沿用 "WaveSpawner: " 前缀，保持日志可检索）
## 抽离理由: PDF 红线「单文件 ≤ 300 行」，wave_spawner.gd 把这些规则段搬到这里，
##   给后续 bundle（boss / pacing / specials）往 spawner 里加代码腾行数余量。
class_name WaveFallback
extends RefCounted

## 生成一条递增曲线的占位波次，保证开箱即可跑。
## count 波、每波 base + growth*i 只、同屏上限钳到 initial（池预分配量）内。
static func build(count: int, base: int, growth: int, initial: int) -> Array[WaveConfig]:
	var out: Array[WaveConfig] = []
	for i: int in count:
		var cfg := WaveConfig.new()
		cfg.total_count = base + growth * i
		cfg.max_alive = mini(initial, cfg.total_count)
		cfg.spawn_interval = maxf(0.9 - 0.1 * i, 0.3)
		cfg.prepare_time = 3.0
		cfg.rest_time = 4.0
		out.append(cfg)
	push_warning("WaveSpawner: waves 为空，已自动生成 %d 波占位配置（fodder_scene 仍需赋值）。"
		% out.size())
	return out

## 逐波校验已配置的波次，问题逐条 push_error（不抛异常，不阻断启动）。
static func validate_all(waves: Array[WaveConfig]) -> void:
	for i: int in waves.size():
		var cfg: WaveConfig = waves[i]
		if cfg == null:
			push_error("WaveSpawner: waves[%d] 为 null。" % i)
			continue
		for issue: String in cfg.validate():
			push_error("WaveSpawner: waves[%d] 配置问题: %s" % [i, issue])

## 按 special_ratio 把杂鱼与特感混入队列，再 Fisher-Yates 打乱顺序。
## queue 由调用方传引用（原 _queue 成员），rng 传同一个实例保持随机序列不变。
static func build_queue(
		queue: Array[PackedScene],
		cfg: WaveConfig,
		wave_index: int,
		director_special: float,
		rng: RandomNumberGenerator,
	) -> void:
	queue.clear()
	if cfg.fodder_scene == null:
		push_error("WaveSpawner: 波次 %d 缺少 fodder_scene。" % wave_index)
		return
	var special_count: int = int(round(float(cfg.total_count) * clampf(cfg.special_ratio + director_special, 0.0, 1.0)))
	special_count = mini(special_count, cfg.total_count)
	for _i: int in (cfg.total_count - special_count):
		queue.append(cfg.fodder_scene)
	for _i: int in special_count:
		var special: PackedScene = cfg.pick_special()
		queue.append(special if special != null else cfg.fodder_scene)
	# Fisher-Yates 洗牌：让特感随机散布在波次中段
	for i: int in range(queue.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: PackedScene = queue[i]
		queue[i] = queue[j]
		queue[j] = tmp
