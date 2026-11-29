## 局内词条持有与规则层（PDF 二(四)、表 3）。
## class_name PerkState
## 挂载节点类型: 无（extends RefCounted，全 static）。
## 为什么用 static var 而不是 Autoload：词条属于"一局"，生命周期 = 进程内当前
## run；advance_chapter 重建场景后必须仍然生效（不清空），而 DEAD / restart_demo /
## run_started 要清零 —— 恰好是"跨场景、随一局"的语义，CutscenePlayer.
## enabled_for_run 同款做法（cutscene_player.gd:31）。探针重开进程即拿到干净状态。
## 规则（PDF 硬约束）:
##   单条效果 ≤10%（幅度全部来自 PerkPool 的 pct/hp 字段）；
##   同类（同 id）可叠加、上限 3 层（_add 钳制，eligible_ids 不给第 4 层）；
##   禁无敌 / 瞬间满血 / 无限弹药（池白名单把关，本层不提供任何此类接口）。
## 生效路径（调用点按语义接线，本层只算乘数）:
##   武器三乘数 + 弹匣 → apply_weapon_data 写 WeaponData（weapon_reload 经
##   effective_reload_time() 消费换弹乘数）；
##   移速 → Player._physics_process 调 PlayerMove 前乘 move_multiplier()；
##   后坐 → Player._on_weapon_fired 乘 recoil_multiplier()；
##   推挤 → PlayerShove.perform 乘 shove_multiplier()；
##   击杀回复 → Player.apply_perks 把 kill_heal_per_kill() 灌进 player_vitals
##   的 heal_amount（kill_heal 预算通道）；
##   缓慢回复 → tick_regen 由 Player._physics_process 每帧喂。
## 存档：taken_ids() 展开成 perks:[ids]（同 id 重复 n 次 = n 层），
## restore_from 反向恢复，乘数由 Player 入树/装备路径重灌。
class_name PerkState
extends RefCounted

const Pool := preload("res://scripts/core/perk_pool.gd")

## 词条层数（id → 1..3）。Dictionary 保持插入序，taken_ids 的顺序即拿取顺序。
static var _stacks: Dictionary = {}
## 已灌注过弹匣乘数的 WeaponData → 底层弹匣基值。Resource 被 Godot 缓存，
## 跨场景是同一实例，基值记一次即可；clear_all 时按它还原。
static var _mag_base: Dictionary = {}
static var _regen_accum: float = 0.0
static var _wired: bool = false

## 待发放词条的新章序号。chapter_advanced 写入，PerkPicker 在 cutscene_ended 后
## 校验 pending == GameManager.chapter_index() 再弹三选一并清掉。-1 = 无待发放。
## 第 4 章通关走 LEVEL_COMPLETE，不发 chapter_advanced，因此不再发词条。
static var pending_chapter: int = -1

# ── 接线（静态监听 EventBus，进程内一次性，照 CutscenePlayer 的静态监听模式）──

static func ensure_wired() -> void:
	if _wired:
		return
	_wired = true
	EventBus.chapter_advanced.connect(_on_chapter_advanced)
	EventBus.game_state_changed.connect(_on_state_changed)
	EventBus.run_started.connect(clear_all)

static func _on_chapter_advanced(index: int) -> void:
	pending_chapter = index

## 整章失败即清零：DEAD 一到就清（R 重开进来时词条已为空）。
## advance_chapter 不会经过 DEAD，所以换章不清空。
static func _on_state_changed(next: int) -> void:
	if next == GameManager.GameState.DEAD:
		clear_all()

# ── 持有与规则 ──────────────────────────────────────────────────

static func stacks(id: String) -> int:
	return int(_stacks.get(id, 0))

static func total_stacks() -> int:
	var n: int = 0
	for id: String in _stacks:
		n += int(_stacks[id])
	return n

## 还能进三选一的词条（第 4 层不可选 —— 超限词条不进候选）。
static func eligible_ids() -> Array[String]:
	var out: Array[String] = []
	for id: String in Pool.ids():
		if stacks(id) < Pool.MAX_STACKS:
			out.append(id)
	return out

## 已拿词条展开（同 id 重复 n 次 = n 层），供存档 perks 字段。
static func taken_ids() -> Array[String]:
	var out: Array[String] = []
	for id: String in _stacks:
		for i: int in int(_stacks[id]):
			out.append(id)
	return out

## 拿一条并广播（Player 收到后重灌乘数）。池外 id 或已满 3 层 → false。
static func take(id: String) -> bool:
	if not _add(id):
		return false
	EventBus.perk_taken.emit(id)
	return true

## 计入一层（不广播）。恢复存档走这里，避免恢复期惊动 Player。
static func _add(id: String) -> bool:
	if not Pool.ids().has(id):
		return false
	var n: int = stacks(id)
	if n >= Pool.MAX_STACKS:
		return false
	_stacks[id] = n + 1
	return true

## 从存档 payload 恢复（perks 缺失或非法时按空处理）。返回恢复的词条种数。
## 这里只还原层数；武器乘数由 Player 入树 / 装备路径经 apply_weapon_data 重灌。
static func restore_from(payload: Dictionary) -> int:
	clear_all()
	var raw: Variant = payload.get("perks", [])
	if raw is Array:
		for id: Variant in raw:
			_add(String(id))
	return _stacks.size()

## 清空（DEAD / restart_demo / run_started）。已灌注的 WeaponData 一并还原基值。
static func clear_all() -> void:
	_stacks.clear()
	_regen_accum = 0.0
	pending_chapter = -1
	for wd: WeaponData in _mag_base:
		wd.fire_rate_multiplier = 1.0
		wd.damage_multiplier = 1.0
		wd.reload_time_multiplier = 1.0
		wd.magazine_size = int(_mag_base[wd])
	_mag_base.clear()

# ── 效果乘数（每个调用点一个语义）──────────────────────────────

static func _pct(id: String) -> float:
	return float(Pool.entry(id).get("pct", 0.0))

static func _hp_of(id: String) -> float:
	return float(Pool.entry(id).get("hp", 0.0))

## 伤害乘数（写 WeaponData.damage_multiplier）
static func damage_multiplier() -> float:
	return 1.0 + _pct("hollow_point") * float(stacks("hollow_point"))

## 射速乘数（写 WeaponData.fire_rate_multiplier）
static func fire_rate_multiplier() -> float:
	return 1.0 + _pct("trigger_tune") * float(stacks("trigger_tune"))

## 换弹时长乘数（写 WeaponData.reload_time_multiplier，weapon_reload 消费）
static func reload_multiplier() -> float:
	return maxf(1.0 - _pct("fast_hands") * float(stacks("fast_hands")), 0.70)

## 移速乘数（Player 调 PlayerMove 前乘）
static func move_multiplier() -> float:
	return 1.0 + _pct("light_boots") * float(stacks("light_boots"))

## 后坐幅度乘数（<1 = 更稳；Player._on_weapon_fired 乘）
static func recoil_multiplier() -> float:
	return maxf(1.0 - _pct("soft_stock") * float(stacks("soft_stock")), 0.70)

## 推挤强度乘数（PlayerShove.perform 的击退初速乘）
static func shove_multiplier() -> float:
	return 1.0 + _pct("ramrod") * float(stacks("ramrod"))

## 弹匣容量乘数（≤ +10%/层；备弹字段不动）
static func mag_multiplier() -> float:
	return 1.0 + _pct("extended_mag") * float(stacks("extended_mag"))

## 每次击杀回复量（走 player_vitals 的 kill_heal 预算通道）
static func kill_heal_per_kill() -> float:
	return _hp_of("field_medic") * float(stacks("field_medic"))

## 每秒缓慢回复量（整点 HP 才治疗）
static func regen_per_second() -> float:
	return _hp_of("nano_stitch") * float(stacks("nano_stitch"))

# ── 灌装与回复结算 ──────────────────────────────────────────────

## 把词条乘数灌进一把武器的 WeaponData。幂等：每次按当前层数全量重算。
## 弹匣按记录的基值 × 乘数 floor 取整（保证 ≤ +10%/层），备弹字段不动。
## 已知取舍（复核意见 3）：基值 8（霰弹）在 1 层时 floor(8×1.1)=8，首层零增益 ——
## 这是 ≤10% 红线下的必然：整数弹匣上任何 ≥1 发的增量对 8 发都是 ≥12.5%。
## 手枪 12 发不受影响（floor(12×1.1)=13）。不许用 round/进位换手感。
static func apply_weapon_data(data: WeaponData) -> void:
	if data == null:
		return
	data.fire_rate_multiplier = fire_rate_multiplier()
	data.damage_multiplier = damage_multiplier()
	data.reload_time_multiplier = reload_multiplier()
	if not _mag_base.has(data):
		_mag_base[data] = data.magazine_size
	data.magazine_size = maxi(1, int(floor(float(_mag_base[data]) * mag_multiplier())))

## 缓慢回复结算：累计到整点 HP 才调 heal_fn（避免每帧 0.0x 的无效治疗广播）。
static func tick_regen(delta: float, heal_fn: Callable) -> void:
	var rate: float = regen_per_second()
	if rate <= 0.0:
		return
	_regen_accum += delta * rate
	var whole: int = int(_regen_accum)
	if whole >= 1:
		_regen_accum -= float(whole)
		heal_fn.call(float(whole))
