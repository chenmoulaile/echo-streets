## perks bundle 验收探针（PDF 二(四) 局内肉鸽词条系统）。运行：
## Godot_v4.7.2 --path D:\mygame --headless res://tmp/wf_perks_runner.tscn
## 退出码恒 1 属探针约定（RID 泄漏），判定只看 === WFperks === 行。
## 断言口径：池 ≥9 且单条 ≤10%、三选一后 WeaponData 乘数实测变化、同类第 4 层
## 不出现、DEAD 重开清零、存档往返含 perks、全程无 Light3D。
## 弹匣基值从 .tres 现读快照（霰弹实际 8/32，不许写死审计旧值 6/24）。
## 确定性技巧：把无关词条逐个补到 3 层封顶，让 eligible 恰好剩目标 3 条。
## restart_demo 的清空接线在 GameManager.restart_demo 内部（reload_current_scene
## 会把探针自身当 current_scene 重载，不能实机直调），用源码接线断言替代；
## 同语义的 run_started → clear_all 在 T7 实机验证。
extends Node

const MAIN := "res://scenes/main.tscn"
const GM_SCRIPT := "res://scripts/core/game_manager.gd"
## 与 {hollow_point, trigger_tune, nano_stitch} 相对的三选一目标集
const TRIO := ["hollow_point", "trigger_tune", "nano_stitch"]
## 其余 6 条（逐个补到 3 层封顶，给 TRIO 腾出确定性的候选位）
const FILLER := ["extended_mag", "fast_hands", "light_boots",
	"soft_stock", "ramrod", "field_medic"]

var _pass := 0
var _fail := 0
var _main: Node
var _player: Node
var _spawner: Node
var _picker: Node
var _offered: Array = []
var _offer_count: int = 0
var _taken: Array[String] = []
var _p_mag0: int = 0
var _s_mag0: int = 0
var _p_res0: int = 0
var _s_res0: int = 0

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _weapons() -> Array[Weapon]:
	var out: Array[Weapon] = []
	var mount: Node = _player.get_node_or_null("CameraRig/Camera3D/WeaponMount")
	if mount != null:
		for c: Node in mount.get_children():
			if c is Weapon:
				out.append(c as Weapon)
	return out

func _kill_all() -> void:
	for z: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
		if z.is_active_zombie():
			z.call("take_damage", 9999.0, false, null)
	await _wait(1.0)

## 把 id 补到 n 层（走正式 take 路径，触发 perk_taken → Player 重灌）
func _cap_to(id: String, n: int) -> void:
	while PerkState.stacks(id) < n:
		PerkState.take(id)

func _vitals_heal_amount() -> float:
	var vit: Variant = _player.get("_vitals")
	return float(vit.get("heal_amount")) if vit != null else -1.0

func _ready() -> void:
	EventBus.perk_offered.connect(func(choices: Array) -> void:
		_offered = choices.duplicate()
		_offer_count += 1)
	EventBus.perk_taken.connect(func(perk: String) -> void:
		_taken.append(perk))
	PerkState.clear_all()
	await _run()
	print("=== WFperks pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _run() -> void:
	# ── T1 池红线 ────────────────────────────────────────────────
	var pool: Array[Dictionary] = PerkPool.POOL
	_ok("池 ≥9 条", pool.size() >= 9, str(pool.size()))
	var seen := {}
	var cats_ok := true
	var bounds_ok := true
	for e: Dictionary in pool:
		var id: String = String(e.get("id", ""))
		seen[id] = int(seen.get(id, 0)) + 1
		if not PerkPool.ALLOWED_CATS.has(String(e.get("cat", ""))):
			cats_ok = false
		if float(e.get("pct", 0.0)) > 0.10:
			bounds_ok = false
		if String(e.get("cat", "")) == "kill_heal" and float(e.get("hp", 0.0)) > 2.0:
			bounds_ok = false
		if String(e.get("cat", "")) == "regen" and float(e.get("hp", 0.0)) > 10.0:
			bounds_ok = false
	_ok("词条 id 唯一", seen.size() == pool.size(), str(seen.size()))
	_ok("类别全部在白名单（禁无敌/满血/无限弹药）", cats_ok)
	_ok("单条效果 ≤10%", bounds_ok)

	# ── 场景与基线 ───────────────────────────────────────────────
	GameManager.set_chapter(0)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(1.2)
	_spawner = _main.get_node_or_null("WaveSpawner")
	_player = _main.get_node_or_null("Player")
	_picker = _main.get_node_or_null("PerkPicker")
	if _spawner == null or _player == null or _picker == null:
		_ok("主场景节点齐（含 PerkPicker）", false)
		return
	_spawner.call("stop")
	await _kill_all()
	var ws: Array[Weapon] = _weapons()
	# 第三把枪 DMR 已加进 WeaponMount，但默认锁定（第 2 章拾取才解锁），
	# 词条相关的"在手"口径仍然是手枪 + 霰弹枪两把。
	if ws.size() != 3 or not ws[2].locked:
		_ok("手枪+霰弹枪在手、DMR 锁定", false,
			"size=%d locked=%s" % [ws.size(), str(ws[2].locked if ws.size() > 2 else true)])
		return
	var pistol: Weapon = ws[0]
	var shotgun: Weapon = ws[1]
	_p_mag0 = pistol.data.magazine_size
	_s_mag0 = shotgun.data.magazine_size
	_p_res0 = pistol.data.reserve_ammo
	_s_res0 = shotgun.data.reserve_ammo

	# ── T2 键盘路径（干净池 9 选 3，内容随机但选择确定）──────────
	_picker.call("offer")
	_ok("三选一弹出（首测）", bool(_picker.call("is_active")) and _offer_count == 1)
	_ok("面板期间树暂停 + ui_modal", get_tree().paused and GameManager.ui_modal)
	_ok("候选 3 条", _offered.size() == 3, str(_offered))
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_2
	ev.pressed = true
	Input.parse_input_event(ev)
	await _wait(0.2)
	_ok("键盘 2 选择并关闭", not bool(_picker.call("is_active"))
		and not get_tree().paused and not GameManager.ui_modal)
	# headless 的 DisplayServer 不存鼠标模式（set 后读回仍为 0，WfCutsceneProbe
	# 同款降级口径）；带窗口时才真实验证 CAPTURED。
	if DisplayServer.get_name() == "headless":
		_ok("选择后处于 PLAYING（CAPTURED 分支条件）",
			int(GameManager.call("state")) == int(GameManager.GameState.PLAYING))
	else:
		_ok("选择后鼠标 CAPTURED", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED,
			str(Input.mouse_mode))
	_ok("perk_taken 已广播 1 次", _taken.size() == 1, str(_taken.size()))

	# ── T3 同类第 4 层不可选 ─────────────────────────────────────
	_cap_to("ramrod", 3)
	_ok("ramrod 3 层推挤乘数 1.24", is_equal_approx(PerkState.shove_multiplier(), 1.24))
	_ok("已满 3 层的 id 不在候选集", not PerkState.eligible_ids().has("ramrod"))
	_picker.call("offer")
	_ok("三选一里不出现超限词条", _offer_count == 2 and not _offered.has("ramrod"),
		str(_offered))
	_picker.call("select", 0)  # 收尾关闭，拿任意一条

	# ── T4 三选一 → WeaponData 乘数实测 ──────────────────────────
	for id: String in FILLER:
		_cap_to(id, 3)
	var trio_sorted: Array = TRIO.duplicate()
	trio_sorted.sort()
	var elig_sorted: Array = []
	for x: String in PerkState.eligible_ids():
		elig_sorted.append(x)
	elig_sorted.sort()
	_ok("封顶后候选恰为 TRIO", elig_sorted.size() == 3 and elig_sorted == trio_sorted,
		str(elig_sorted))
	_ok("弹匣乘数 1.3 落到两把枪（floor 不越基值×1.3）",
		pistol.data.magazine_size == int(floor(_p_mag0 * 1.3))
		and shotgun.data.magazine_size == int(floor(_s_mag0 * 1.3)),
		"%d/%d" % [pistol.data.magazine_size, shotgun.data.magazine_size])
	_ok("备弹字段不动", pistol.data.reserve_ammo == _p_res0
		and shotgun.data.reserve_ammo == _s_res0)
	_ok("击杀回复灌进 vitals 预算通道（3 层 × 2HP）",
		is_equal_approx(_vitals_heal_amount(), 6.0), str(_vitals_heal_amount()))

	PerkState.pending_chapter = GameManager.chapter_index()
	EventBus.cutscene_ended.emit(0, false)
	# 复核意见 1 回归：CutscenePlayer._finish（cutscene_player.gd:161-165）在
	# emit 之后同步复位模态 —— 这里原样模拟尾段，修复前同步 offer 会被它覆盖。
	GameManager.ui_modal = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# offer 已改 deferred，帧末弹出、落在尾段之后（断言意图不变：过场结束后弹三选一）
	await get_tree().process_frame
	await get_tree().process_frame
	_ok("过场结束弹三选一且经 _finish 尾段覆盖后仍暂停+ui_modal",
		bool(_picker.call("is_active")) and _offer_count == 3
		and get_tree().paused and GameManager.ui_modal)
	var offered_sorted: Array = _offered.duplicate()
	offered_sorted.sort()
	_ok("候选=剩余可用 3 条且无超限", offered_sorted == trio_sorted, str(_offered))
	var idx: int = _offered.find("hollow_point")
	_ok("候选中含 hollow_point", idx >= 0, str(_offered))
	if idx < 0:
		return
	# T2/T3 的随机收尾可能已给 hollow_point 留了 1-2 层：期望按既有层数动态算，
	# 断言意图不变（选择后 WeaponData 乘数实测变化且两枪同步）。
	var hp_before: int = PerkState.stacks("hollow_point")
	var want: float = 1.0 + 0.08 * float(hp_before + 1)
	var dmg0: float = pistol.data.effective_damage()
	_picker.call("select", idx)
	_ok("选择后关闭/取消暂停/退出模态",
		not bool(_picker.call("is_active")) and not get_tree().paused
		and not GameManager.ui_modal)
	if DisplayServer.get_name() == "headless":
		_ok("选择后处于 PLAYING（CAPTURED 分支条件）",
			int(GameManager.call("state")) == int(GameManager.GameState.PLAYING))
	else:
		_ok("选择后鼠标 CAPTURED", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	_ok("手枪伤害乘数实测 %.2f" % want, is_equal_approx(float(pistol.data.damage_multiplier), want),
		str(pistol.data.damage_multiplier))
	_ok("霰弹伤害乘数同步（两把枪都乘）",
		is_equal_approx(float(shotgun.data.damage_multiplier), want))
	_ok("effective_damage 跟着变",
		is_equal_approx(pistol.data.damage * want, pistol.data.effective_damage()),
		"%.2f→%.2f" % [dmg0, pistol.data.effective_damage()])
	_player.call("_cycle_weapon", 1)
	_ok("换枪后乘数保持", is_equal_approx(float(shotgun.data.damage_multiplier), want)
		and is_equal_approx(float(pistol.data.damage_multiplier), want))
	_player.call("_cycle_weapon", 1)

	# ── T5 DEAD → 重开清零 ───────────────────────────────────────
	_player.call("take_damage", 9999.0, false, null)
	await _wait(0.3)
	_ok("进入 DEAD", int(GameManager.call("state")) == int(GameManager.GameState.DEAD))
	_ok("DEAD 即清零", PerkState.total_stacks() == 0, str(PerkState.total_stacks()))
	_ok("武器乘数还原 1.0", is_equal_approx(float(pistol.data.damage_multiplier), 1.0)
		and is_equal_approx(float(pistol.data.reload_time_multiplier), 1.0)
		and is_equal_approx(float(pistol.data.fire_rate_multiplier), 1.0))
	_ok("弹匣还原基值（手枪/霰弹）", pistol.data.magazine_size == _p_mag0
		and shotgun.data.magazine_size == _s_mag0,
		"%d/%d" % [pistol.data.magazine_size, shotgun.data.magazine_size])
	GameManager.call("restart_level")
	await _wait(0.4)
	_spawner.call("stop")
	await _kill_all()
	_ok("重开后 PLAYING 且词条仍为空",
		int(GameManager.call("state")) == int(GameManager.GameState.PLAYING)
		and PerkState.total_stacks() == 0 and bool(_player.call("is_alive")))
	# heal_amount 是灌装缓存：DEAD 清层即时生效（层数/乘数/弹匣上面已断），
	# 数值在下一次灌装点（reset_player → apply_perks）归零；死亡期间无可回复路径。
	_ok("击杀回复经重开灌装还原 0", is_equal_approx(_vitals_heal_amount(), 0.0),
		str(_vitals_heal_amount()))

	# ── T6 存档往返含 perks + load 恢复 ──────────────────────────
	var taken_before: int = _taken.size()
	PerkState.take("field_medic")
	PerkState.take("fast_hands")
	_ok("存档写入成功", bool(GameManager.call("save_game")))
	var payload: Dictionary = GameManager.call("load_game")
	_ok("version 仍为 2", int(payload.get("version", -1)) == 2)
	_ok("往返含 perks:[ids]", payload.get("perks", []) == ["field_medic", "fast_hands"],
		str(payload.get("perks", [])))
	_ok("load 恢复层数", PerkState.stacks("field_medic") == 1
		and PerkState.stacks("fast_hands") == 1)
	_ok("恢复只加 2 次广播（拿取 2 + 恢复 0）", _taken.size() == taken_before + 2,
		"%d→%d" % [taken_before, _taken.size()])
	_ok("换弹乘数经恢复重算 0.9", is_equal_approx(PerkState.reload_multiplier(), 0.9))

	# ── T7 清空→恢复→重灌闭环 ────────────────────────────────────
	PerkState.clear_all()
	_ok("clear 后乘数 1.0 且弹匣还原基值",
		is_equal_approx(float(pistol.data.reload_time_multiplier), 1.0)
		and pistol.data.magazine_size == _p_mag0)
	var restored: int = PerkState.restore_from(payload)
	_ok("restore_from 恢复 2 种", restored == 2, str(restored))
	_player.call("apply_perks")
	_ok("重灌后 reload 0.9 / damage 1.0 / 弹匣基值",
		is_equal_approx(float(pistol.data.reload_time_multiplier), 0.9)
		and is_equal_approx(float(pistol.data.damage_multiplier), 1.0)
		and pistol.data.magazine_size == _p_mag0)

	# ── T8 run_started 清零 + restart_demo 接线 ──────────────────
	PerkState.pending_chapter = 2
	EventBus.run_started.emit()
	_ok("run_started 清空词条与 pending", PerkState.total_stacks() == 0
		and PerkState.pending_chapter == -1)
	var gm_src: String = (load(GM_SCRIPT) as GDScript).source_code
	_ok("restart_demo 内有 PerkState.clear_all() 接线", gm_src.contains("PerkState.clear_all()"))

	# ── T9 清洁 ──────────────────────────────────────────────────
	_check_no_lights()

func _check_no_lights() -> void:
	var lights := 0
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Light3D:
			lights += 1
		for c: Node in n.get_children():
			stack.append(c)
	_ok("全程无 Light3D", lights == 0, str(lights))
