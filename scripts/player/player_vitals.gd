## 玩家血量与击杀回复策略层。
## 挂载节点类型: 无（extends RefCounted，Player 每实例持有一个）
## 为什么单独拆出来（PDF 硬红线：单文件 ≤ 300 行）：
##   player.gd 在补齐受击无敌帧、击杀回复预算、死亡清理后涨到 316 行，超红线。
##   职责切分：player.gd 管"运动与武器"（移动/视角/切枪），
##   本文件管"生命值结算规则" —— 连接血量组件、伤害/治疗/存活判定、
##   死亡流程（标记+清理+广播）、击杀回复预算。
##   两者唯一的耦合是 HealthComponent 与 EventBus，都通过参数显式传入。
## 与 PDF 的对应:
##   "战地医疗包：击杀回 2 血，每秒上限 20" —— 这个每秒上限就是 kill_heal 预算，
##   必须有状态（本秒已用多少），所以放在一个可实例化的类里而不是纯 static 函数。
extends RefCounted

## 每秒击杀回复上限（PDF 词条硬约束）
var heal_per_second_cap: float = 20.0
## 每次击杀回复量
var heal_amount: float = 0.0

var _budget: float = 0.0  ## 本秒剩余可回复量

## 死亡标记（原 Player._is_dead）。物理帧 / 输入 / 击杀回复都读它。
var is_dead: bool = false

## 死亡流程要用的两个回调（连接信号时由 Player 注入，本层不反向引用 Player）：
## _weapon_getter 取当前武器（打断换弹用），_aim_reset 复位开镜状态。
var _weapon_getter: Callable
var _aim_reset: Callable

## 每帧回充预算（上限封顶，不累积到下一帧）
func tick(delta: float) -> void:
	_budget = minf(_budget + heal_per_second_cap * delta, heal_per_second_cap)

## 结算一次击杀回复。返回实际回复量（可能被预算截断）。
## heal_fn 由调用方给（player 传自己的 heal），避免本层依赖节点。
func on_kill(heal_fn: Callable) -> float:
	if heal_amount <= 0.0:
		return 0.0
	var want: float = minf(heal_amount, _budget)
	if want <= 0.0:
		return 0.0
	var gained: float = float(heal_fn.call(want))
	_budget -= gained
	return gained

## 重置（复活 / 关卡重开）。预算与死亡标记一起复位。
func reset() -> void:
	_budget = 0.0

# ── 生命值结算（原 Player 血量段整体迁入）──────────────────────

## 连接生命组件信号（原 Player._connect_health）。
## max_health 下限与无敌帧秒数由 Player 的导出参数经参传入；
## 死亡流程的两个回调在这里一并注入。
func connect_health(
		health: HealthComponent,
		invulnerable_time: float,
		weapon_getter: Callable,
		aim_reset: Callable,
	) -> void:
	_weapon_getter = weapon_getter
	_aim_reset = aim_reset
	if health == null:
		push_warning("Player: health_path 未解析到 HealthComponent，玩家将不会受伤。")
		return
	health.max_health = maxf(health.max_health, 1.0)
	health.invulnerable_time = invulnerable_time
	# 子节点 _ready 早于宿主节点，改完 max_health 需重置内部当前值保持一致
	health.reset_health()
	health.health_changed.connect(_on_health_changed)
	health.died.connect(_on_died)

## 供丧尸 / 爆炸调用（经 Player 转发）。签名与 Weapon 的 take_damage 保持一致。
func take_damage(health: HealthComponent, amount: float, _is_weakspot: bool, source: Node) -> float:
	if health == null or is_dead:
		return 0.0
	var dealt: float = health.apply_damage(amount, source)
	if dealt > 0.0:
		EventBus.player_hit.emit(dealt, source)
	return dealt

func heal(health: HealthComponent, amount: float) -> float:
	return health.heal(amount) if health != null else 0.0

func is_alive() -> bool:
	return not is_dead

func _on_health_changed(current: float, max_value: float) -> void:
	EventBus.player_health_changed.emit(current, max_value)

func _on_died(_source: Node) -> void:
	is_dead = true
	# 打断换弹 + 松开扳机 + 交还鼠标：三条收在 handle_death，
	# 这里只剩"标记死亡 + 广播"。
	handle_death(_weapon_getter.call())
	_aim_reset.call()
	EventBus.player_died.emit()

## 死亡时的统一清理：打断换弹、松开扳机、交还鼠标。
## 抽成 static 是因为它只依赖传入的 weapon 与 Input 单例，
## 不读任何本类状态 —— 放在这里让 player 的 _on_died 只剩三行。
static func handle_death(weapon: Weapon) -> void:
	if weapon != null:
		weapon.cancel_reload(Weapon.ReloadCancelReason.DEATH)
		weapon.release_trigger()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
