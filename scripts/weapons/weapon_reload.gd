## 换弹状态机（换弹计时 / 逐发装填节奏）。
## class_name: WeaponReload
## 挂载节点类型: 无（extends RefCounted，每把 Weapon 持有一个实例）。
## 依赖信号:
##   发出 —— EventBus.reload_started / reload_cancelled / reload_finished
##   （发射时机与拆分前 Weapon 内的发射点一一对应）
## 抽离理由: PDF 红线「单文件 ≤ 300 行」，weapon.gd 把换弹状态搬到这里，
##   本体只留转发；弹匣/备弹计数仍归 Weapon（开火同样消费它们），
##   装填结果经 broadcast 回调回写 —— 本层不引用 Weapon，无 Cyclic reference。
class_name WeaponReload
extends RefCounted

var is_active: bool = false  ## 原 Weapon._is_reloading
var left: float = 0.0        ## 原 Weapon._reload_left

## 复位（池化 / 关卡重置用）
func reset() -> void:
	is_active = false
	left = 0.0

## 开始换弹。返回是否真的开始（判定条件与拆分前一致）。
## burst_reset 在判定通过后调用 —— Weapon 用它清点射余量。
func start(data: WeaponData, mag_ammo: int, reserve_ammo: int, burst_reset: Callable) -> bool:
	if data == null or is_active:
		return false
	if mag_ammo >= data.magazine_size or reserve_ammo <= 0:
		return false
	is_active = true
	burst_reset.call()
	left = data.effective_reload_time()
	EventBus.reload_started.emit(left)
	return true

## 打断换弹（切枪 / 死亡 / 手动取消）。未在进行中时静默。
func cancel() -> void:
	if not is_active:
		return
	is_active = false
	left = 0.0
	EventBus.reload_cancelled.emit()

## 推进换弹计时。返回 true 表示计时走完，调用方应立即结算一段装填。
func tick(delta: float) -> bool:
	left -= delta
	return left <= 0.0

## 换弹进度 0.0~1.0（HUD 进度条用）
func progress(data: WeaponData) -> float:
	if not is_active or data == null:
		return 0.0
	var total: float = data.effective_reload_time()
	if total <= 0.0:
		return 1.0
	return clampf(1.0 - left / total, 0.0, 1.0)

## 结算一段装填。整匣武器一次装满；逐发装填（霰弹枪/狙击枪）每段只装 1 发。
## 装填结果经 broadcast(mag, reserve) 回写 Weapon，再由它广播 ammo_changed；
## 信号发射顺序与拆分前一致。返回 true 表示换弹仍在继续（逐发装填的中间段）。
func finish_step(data: WeaponData, mag_ammo: int, reserve_ammo: int, broadcast: Callable) -> bool:
	var need: int = data.magazine_size - mag_ammo
	var available: int = mini(need, reserve_ammo)
	if available <= 0:
		reset()
		EventBus.reload_finished.emit()
		return false
	var mag_after: int
	var reserve_after: int
	if data.reload_per_shell:
		mag_after = mag_ammo + 1
		reserve_after = reserve_ammo - 1
	else:
		mag_after = mag_ammo + available
		reserve_after = reserve_ammo - available
	broadcast.call(mag_after, reserve_after)
	if data.reload_per_shell and mag_after < data.magazine_size and reserve_after > 0:
		# 单发装填时长 = 总时长 / 弹匣容量
		left = data.effective_reload_time() / float(data.magazine_size)
		EventBus.reload_started.emit(left)
		return true
	reset()
	EventBus.reload_finished.emit()
	return false
