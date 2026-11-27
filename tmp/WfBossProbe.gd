## boss bundle 验收探针（docs/pdf_gap_audit.md §5.2 验收 a）。运行：
## Godot_v4.7.2 --path D:\mygame --headless res://tmp/wf_boss_runner.tscn；退出码恒 1，判定只看 === WFboss === 行。
extends Node

const BossMoves := preload("res://scripts/boss/boss_moves.gd")
const MAIN := "res://scenes/main.tscn"

var _pass := 0
var _fail := 0
var _main: Node
var _boss: Node
var _phase_events: Array[int] = []
var _died_events: int = 0

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _ready() -> void:
	await _run()
	print("=== WFboss pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _boss_state() -> String:
	return String(_boss.call("debug_state")) if _boss != null and is_instance_valid(_boss) else "<freed>"

func _run() -> void:
	GameManager.set_chapter(0)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(2.0)
	var spawner: Node = _main.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.call("stop")
	await _wait(0.3)
	var def: Dictionary = BossRoster.def_for("chapter_01")

	# def 结构与弹药预算
	_ok("ch01 def 存在", not def.is_empty())
	if not def.is_empty():
		_ok("三阶段 speed/idle_gap 表",
			(def.get("speed") as Array).size() == 3 and (def.get("idle_gap") as Array).size() == 3)
		_ok("hints 3 条", (def.get("hints") as Array).size() == 3)
		_ok("HP 1100 / armor 0.85 / wave -1",
			is_equal_approx(float(def.get("max_health", 0.0)), 1100.0)
			and is_equal_approx(float(def.get("armor", 0.0)), 0.85)
			and int(def.get("wave", 0)) == -1)
		var budget: float = _ammo_budget()
		_ok("HP×2.2 ≤ 弹药伤害预算", float(def.get("max_health", 0.0)) * 2.2 <= budget,
			"hp22=%.0f budget=%.0f" % [float(def.get("max_health", 0.0)) * 2.2, budget])

	# 11 张帧图 128x128
	for f: String in ["idle_0", "idle_1", "idle_2", "idle_3", "hurt_0", "hurt_1",
			"death_0", "death_1", "death_2", "death_3", "death_4"]:
		var tex: Texture2D = load("res://assets/sprites/zombie_frames/boss_01_%s.png" % f) as Texture2D
		_ok("帧图 %s 128x128" % f, tex != null and tex.get_width() == 128 and tex.get_height() == 128)

	# 生成与树身份
	var enc: Node = _main.get_node_or_null("BossEncounter")
	_ok("BossEncounter 已接线", enc != null)
	_ok("BossBar 已接线", _main.get_node_or_null("BossBar") != null)
	if enc == null:
		return
	_boss = enc.call("debug_spawn")
	_ok("BOSS 已生成", _boss != null)
	if _boss == null:
		return
	await _wait(0.2)
	_ok("BOSS 挂在 World 下", _boss.get_parent() != null and String(_boss.get_parent().name) == "World")
	_ok("collision_layer 含 ZOMBIE", int(_boss.get("collision_layer")) & GameLayers.ZOMBIE != 0)
	_ok("不在 GROUP_ZOMBIE", not _boss.is_in_group(GameLayers.GROUP_ZOMBIE))
	var weak: Node = _boss.get_node_or_null("Weakspot")
	_ok("Weakspot 在 GROUP_WEAKSPOT", weak != null and weak.is_in_group(GameLayers.GROUP_WEAKSPOT))
	_boss.set_physics_process(false)
	_boss.call("begin_move")

	# P1 伤害倍率与阶段阈值
	var dealt_body: float = _boss.call("take_damage", 22.0, false, null)
	_ok("P1 躯干 22 → 3.3", is_equal_approx(dealt_body, 3.3), "dealt=%.2f" % dealt_body)
	var dealt_vis: float = _boss.call("take_damage", 22.0, true, null)
	_ok("P1 面罩 22 → 44", is_equal_approx(dealt_vis, 44.0), "dealt=%.2f" % dealt_vis)

	# 阶段阈值 60% / 30%（其后接 P3 SEAL 结算与后续编排）
	EventBus.boss_phase_changed.connect(_on_phase)
	var hp: HealthComponent = _boss.call("health_node")
	var cur: float = hp.current_health()
	_boss.call("take_damage", (cur - 660.0) / 0.15, false, null)
	_ok("压到 60% 恰好一次 phase_changed(2)", _phase_events == [2], str(_phase_events))
	var mat: ShaderMaterial = _boss.get_node("Sprite3D").material_override as ShaderMaterial
	var t2: Variant = mat.get_shader_parameter(&"tint_amount")
	_ok("P2 tint_amount > 0", t2 != null and float(t2) > 0.0, str(t2))
	cur = hp.current_health()
	_boss.call("take_damage", (cur - 330.0) / 0.15, false, null)
	_ok("压到 30% 再收一次 phase_changed(3)", _phase_events == [2, 3], str(_phase_events))
	var t3: Variant = mat.get_shader_parameter(&"tint_amount")
	_ok("P3 tint_amount > 0", t3 != null and float(t3) > 0.0, str(t3))

	# P3 SEAL 结算
	var dealt_seal: float = _boss.call("take_damage", 22.0, true, null)
	_ok("P3 非窗口面罩 22 → 6.6", is_equal_approx(dealt_seal, 6.6), "dealt=%.2f" % dealt_seal)
	var dealt_seal_body: float = _boss.call("take_damage", 22.0, false, null)
	_ok("P3 SEAL 躯干 22 → 0", is_equal_approx(dealt_seal_body, 0.0), "dealt=%.2f" % dealt_seal_body)
	_boss.call("enter_stagger", 3.0)
	var dealt_punish: float = _boss.call("take_damage", 22.0, true, null)
	_ok("STAGGER 窗口面罩 22 → 132", is_equal_approx(dealt_punish, 132.0), "dealt=%.2f" % dealt_punish)
	EventBus.boss_phase_changed.disconnect(_on_phase)

	await _check_charge()
	await _check_slam()
	await _check_summon()
	await _check_death()
	await _check_level_complete()
	var lights: int = _count_lights(get_tree().root)
	_ok("场景树无 Light3D", lights == 0, "lights=%d" % lights)
	if _main != null:
		_main.queue_free()

func _on_phase(_boss: Node, phase: int) -> void:
	_phase_events.append(phase)

func _on_died(_boss: Node, _killer: Node) -> void:
	_died_events += 1

func _ammo_budget() -> float:
	var total: float = 0.0
	var mount: Node = _main.get_node_or_null("Player/CameraRig/Camera3D/WeaponMount")
	if mount == null:
		return 0.0
	for w: Node in mount.get_children():
		var data: Resource = w.get("data")
		if data == null:
			continue
		total += float(data.get("damage")) * float(data.get("pellets")) \
			* float(int(data.get("magazine_size")) + int(data.get("reserve_ammo")))
	return total

func _count_lights(node: Node) -> int:
	var n: int = 1 if node is Light3D else 0
	for c: Node in node.get_children():
		n += _count_lights(c)
	return n

## 冻结大脑（预填冷却表）并回 P1；物理保持开启（wait_locked 的计时靠它推进）。
func _hold_brain() -> void:
	_boss.call("begin_move")
	_boss.call("debug_force_phase", 1)
	_boss.set("_cooldowns", {"slam": 9999.0, "charge": 9999.0, "summon": 9999.0})

## 清算召唤物并等组内不再有活体（死后回池有 0.95s 动画期，不等会污染后续计数）
func _clear_minions() -> void:
	var player: Node = _main.get_node_or_null("Player")
	for m: Node in get_tree().get_nodes_in_group("BossMinion"):
		if m.has_method("take_damage") and m.call("is_active_zombie"):
			m.call("take_damage", 99999.0, false, player)
	var t := 0.0
	while t < 2.0:
		var alive := 0
		for m: Node in get_tree().get_nodes_in_group("BossMinion"):
			if m.has_method("is_active_zombie") and m.call("is_active_zombie"):
				alive += 1
		if alive == 0:
			return
		await _wait(0.1)
		t += 0.1

func _check_charge() -> void:
	_boss.set_physics_process(true)
	var player: Node = _main.get_node_or_null("Player")
	var bpos: Vector3 = _boss.global_position
	var dir := Vector3(1.0, 0.0, 0.0)
	player.set("global_position", bpos + dir * 6.0)
	_boss.set("rotation.y", atan2(-dir.x, -dir.z))
	var wall := StaticBody3D.new()
	wall.collision_layer = GameLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 3.0, 3.0)
	shape.shape = box
	wall.add_child(shape)
	(_main.get_node("World") as Node).add_child(wall)
	wall.global_position = bpos + dir * 1.2 + Vector3(0.0, 1.5, 0.0)
	BossMoves.charge(_boss)
	var t: float = 0.0
	while _boss_state() != "STAGGER" and t < 3.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	_ok("charge 撞柱进 STAGGER", _boss_state() == "STAGGER", _boss_state())
	# 撞柱即刻压住大脑：踉跄 3 秒里 move_finished 一到，大脑不能抢到出招窗口
	_hold_brain()
	await _wait(2.9)
	_ok("STAGGER 持续 ≥ 2.9s", _boss_state() == "STAGGER", _boss_state())
	await _wait(0.6)
	wall.queue_free()
	await _clear_minions()

func _check_slam() -> void:
	var player: Node = _main.get_node_or_null("Player")
	var php: Node = player.get_node("HealthComponent")
	# a) 圈内吃 28（P1 表：radius 3.4 / damage 28）
	var bpos: Vector3 = _boss.global_position
	player.set("global_position", bpos + Vector3(2.0, 0.0, 0.0))
	php.call("reset_health")
	BossMoves.slam(_boss)
	await _wait(0.95)
	var hp_a: float = php.call("current_health")
	_ok("slam 圈内扣 28", is_equal_approx(hp_a, 72.0), "hp=%.1f" % hp_a)
	# b) 前摇内走出圈外 → 0
	await _wait(0.8)
	php.call("reset_health")
	BossMoves.slam(_boss)
	await _wait(0.3)
	player.set("global_position", bpos + Vector3(40.0, 0.0, 0.0))
	await _wait(0.6)
	_ok("slam 前摇内走出圈扣 0", is_equal_approx(php.call("current_health"), 100.0))
	await _wait(1.2)
	# c) 隔柱 → 0（柱子按 boss 当前位置放，挡住 boss→玩家的 WORLD 层视线）
	php.call("reset_health")
	bpos = _boss.global_position
	player.set("global_position", bpos + Vector3(2.0, 0.0, 0.0))
	var pillar := StaticBody3D.new()
	pillar.collision_layer = GameLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 3.0, 3.0)
	shape.shape = box
	pillar.add_child(shape)
	(_main.get_node("World") as Node).add_child(pillar)
	pillar.global_position = bpos + Vector3(1.0, 1.5, 0.0)
	BossMoves.slam(_boss)
	await _wait(0.95)
	_ok("slam 隔柱扣 0", is_equal_approx(php.call("current_health"), 100.0))
	pillar.queue_free()
	await _wait(1.2)

func _check_summon() -> void:
	var n: int = BossRoster.summon_count(_boss.get("def"), int(_boss.call("phase")))
	_boss.call("spawn_minions", n)
	# 立即测：minion 出池即开追，等待会让最近的一只逼近到 7.5m 内造成误报
	var fresh := 0
	var far := true
	var player: Node = _main.get_node_or_null("Player")
	for m: Node in get_tree().get_nodes_in_group("BossMinion"):
		if m.has_method("is_active_zombie") and m.call("is_active_zombie"):
			fresh += 1
			if player != null and (m as Node3D).global_position.distance_to(player.global_position) < 7.5:
				far = false
	_ok("summon 生成数等于 N 且都在 BossMinion 组", fresh == n, "fresh=%d N=%d" % [fresh, n])
	_ok("minion 距玩家 ≥8m", fresh == n and far, "far=%s" % str(far))

func _check_death() -> void:
	EventBus.boss_died.connect(_on_died)
	var player: Node = _main.get_node_or_null("Player")
	_boss.call("take_damage", 999999.0, true, player)  # P3 SEAL 躯干 0 倍，走弱点处决
	await _wait(0.5)
	_ok("boss_died 恰好发一次", _died_events == 1, "n=%d" % _died_events)
	var alive := 0
	for m: Node in get_tree().get_nodes_in_group("BossMinion"):
		if m.has_method("is_active_zombie") and m.call("is_active_zombie"):
			alive += 1
	_ok("Minion 全部死亡", alive == 0, "alive=%d" % alive)
	await _wait(2.8)
	_ok("3.2s 内节点被释放", not is_instance_valid(_boss))
	_ok("ch01 chapter_clear_held 复位 false", GameManager.chapter_clear_held == false)
	EventBus.boss_died.disconnect(_on_died)
	_boss = null

func _check_level_complete() -> void:
	GameManager.set_chapter(3)
	_main.queue_free()
	await _wait(0.3)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(1.0)
	var spawner: Node = _main.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.call("stop")
	var enc: Node = _main.get_node_or_null("BossEncounter")
	var boss2: Node = enc.call("debug_spawn") if enc != null else null
	_ok("ch04 回退生成 BOSS（boss_roster bundle 前无专属 def）", boss2 != null)
	if boss2 == null:
		return
	var player: Node = _main.get_node_or_null("Player")
	boss2.call("take_damage", 999999.0, false, player)
	await _wait(0.3)
	EventBus.all_waves_cleared.emit()
	await _wait(0.4)
	_ok("击杀 BOSS 后 LEVEL_COMPLETE", GameManager.state() == GameManager.GameState.LEVEL_COMPLETE,
		"state=%d" % int(GameManager.state()))
	var text := ""
	var hud: Node = _main.get_node_or_null("Hud")
	if hud != null:
		var st: Node = hud.get("_status")
		if st != null:
			text = String(st.get("_state_text").get("text"))
	_ok("Hud 状态文字 DEMO CLEARED", text == "DEMO CLEARED   -   R TO RESTART", "\"%s\"" % text)
	_ok("末章 chapter_clear_held == false", GameManager.chapter_clear_held == false)
