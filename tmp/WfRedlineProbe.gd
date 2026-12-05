## redline bundle 验收探针（docs/pdf_gap_audit.md §5.1 验收 a）。
## 运行：Godot_v4.7.2-stable_win64_console.exe --path D:\mygame --headless res://tmp/wf_redline_runner.tscn
## 退出码 1 属正常（探针约定），判定只看输出里的 === WFredline === 行。
extends Node

var _pass := 0
var _fail := 0

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS  ", label, ("  [" + detail + "]") if detail != "" else "")
	else:
		_fail += 1
		print("  FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

## 行数（只读信息用）。2026-12-05 起不再当门禁，所以也不必再走 PowerShell 的
## System.IO.File.ReadAllLines 口径 —— 那个实现每数一个文件就起一个 powershell 进程，
## scripts/ 下 60 多个 .gd 要跑两三分钟，探针因此经常被判超时。改用 FileAccess 直接读。
func _line_count(res_path: String) -> int:
	var text: String = FileAccess.get_file_as_string(res_path)
	if text.is_empty():
		return -1
	return text.split("\n").size()

func _ready() -> void:
	print("=== WF REDLINE PROBE ===")
	await _run()
	print("=== WFredline pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _run() -> void:
	# —— 1. 行数（已降级为只读信息）——
	# 2026-12-05 用户明确解除 300 行红线：「可以超过三百行修改红线」。
	# 探针不再把行数当门禁：只打印当前最大值，方便需要时回看。
	# 旧口径（per-file 预算 + 全局 ≤300）已与现状不符，不要再为它改代码。
	var caps: Dictionary = {
		"res://scripts/enemies/zombie.gd": 290,
		"res://scripts/weapons/weapon.gd": 285,
		"res://scripts/player/player.gd": 290,
		"res://scripts/core/game_manager.gd": 295,
		"res://scripts/director/wave_spawner.gd": 300,
	}
	for path: String in caps:
		var n: int = _line_count(path)
		print("[info] 行数 %s = %d（旧预算 %d）" % [path.get_file(), n, caps[path]])
	var global_max: int = 0
	var global_max_file: String = ""
	for sub: String in ["", "core", "enemies", "player", "weapons", "director", "level", "ui", "components"]:
		var d2: DirAccess = DirAccess.open("res://scripts/" + sub)
		if d2 == null:
			continue
		for f: String in d2.get_files():
			if not f.ends_with(".gd"):
				continue
			var rel: String = "res://scripts/" + sub + "/" + f if sub != "" else "res://scripts/" + f
			var n2: int = _line_count(rel)
			if n2 > global_max:
				global_max = n2
				global_max_file = rel
	print("[info] scripts 下最大 .gd = %d (%s)" % [global_max, global_max_file])
	# —— 2. 六个新类可加载 ——
	for cls: String in [
		"res://scripts/enemies/zombie_senses.gd",
		"res://scripts/enemies/zombie_anim.gd",
		"res://scripts/weapons/weapon_reload.gd",
		"res://scripts/player/player_move.gd",
		"res://scripts/director/wave_fallback.gd",
		"res://scripts/director/spawn_points.gd",
	]:
		var script: GDScript = load(cls) as GDScript
		_ok("类可加载 %s" % cls.get_file(), script != null and script.new() != null)

	# —— 3. 实例化 main.tscn，2 秒内有丧尸 CHASE 且 anim=run ——
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	# pacing 批次把首段改成 PREP 整备（不刷怪只倒计时），不跳过则 2 秒内
	# 一只丧尸都没有，CHASE 断言必然落空。skip_prep 是 pacing 的公开 API。
	await _wait(0.4)
	var spawner_pre: Node = main.get_node_or_null("WaveSpawner")
	if spawner_pre != null:
		spawner_pre.call("skip_prep")
	# 轮询 4 秒：director 会按压力拉长刷怪间隔（最高 4 倍），固定 2 秒偶发落空
	var zombie_chase_run := false
	var poll := 0.0
	while poll < 4.0 and not zombie_chase_run:
		await _wait(0.25)
		poll += 0.25
		for n: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
			if not n.is_active_zombie():
				continue
			var sprite: Node = n.get("_sprite")
			var anim: String = str(sprite.call("current_anim")) if sprite != null else ""
			if int(n.get("_state")) == 1 and anim == "run":  # ZombieBase.State.CHASE == 1
				zombie_chase_run = true
				break
	var spawner: Node = main.get_node_or_null("WaveSpawner")
	var player: Node = main.get_node_or_null("Player")
	_ok("4 秒内有丧尸 CHASE 且 anim=run", zombie_chase_run)

	# —— 4. 手枪连喷打空 → 自动换弹，1.6 秒后弹匣回 12 ——
	var pistol: Node = player.get_node("CameraRig/Camera3D/WeaponMount").get_child(0)
	var mag_size: int = int(pistol.get("data").magazine_size)
	var guard: int = 0
	while int(pistol.mag_ammo()) > 0 and guard < 40:
		pistol.try_fire()
		guard += 1
		await _wait(0.2)
	_ok("连续开火打空弹匣", int(pistol.mag_ammo()) == 0, "mag=%d" % int(pistol.mag_ammo()))
	_ok("空仓自动换弹已启动", bool(pistol.is_reloading()))
	await _wait(1.6)
	_ok("1.6s 后弹匣回满", int(pistol.mag_ammo()) == mag_size,
		"mag=%d/%d" % [int(pistol.mag_ammo()), mag_size])

	# —— 5. 玩家伤害 / 治疗（先停刷怪并复位，保证从满血起算）——
	if spawner != null:
		spawner.stop()
	await _wait(0.6)
	player.reset_player()
	await _wait(0.5)  # 等受击无敌帧窗口走过，否则 take_damage 会被无敌帧吞掉
	var dealt: float = player.take_damage(30.0, false, null)
	var hp: float = float(player.get_node("HealthComponent").current_health())
	_ok("take_damage(30) 后血量 70", is_equal_approx(hp, 70.0), "dealt=%.1f hp=%.1f" % [dealt, hp])
	var healed: float = player.heal(10.0)
	var hp2: float = float(player.get_node("HealthComponent").current_health())
	_ok("heal(10) 后血量 80", is_equal_approx(hp2, 80.0), "healed=%.1f hp=%.1f" % [healed, hp2])

	# —— 6. 存档往返 ——
	var saved: bool = GameManager.save_game()
	var data: Dictionary = GameManager.load_game()
	_ok("save_game 成功", saved)
	_ok("load_game version==2 且含 chapter_index",
		int(data.get("version", 0)) == 2 and data.has("chapter_index"),
		"version=%s" % str(data.get("version")))

	# —— 7. waves 清空后仍得到占位配置（push_warning 在 stderr 可见）——
	# 用特征值区分占位配置与关卡配置：fallback 第一波 total=8/prepare=3.0，
	# 关卡第一章第一波是 total=10/prepare=3.0 → total_count 是唯一区分点。
	if spawner != null:
		var empty: Array[WaveConfig] = []
		spawner.set("waves", empty)
		spawner.call("_ensure_waves")
		var w: Array = spawner.get("waves")
		var fallback_first: int = int(w[0].get("total_count")) if w.size() > 0 and w[0] != null else -1
		_ok("waves 清空后重建 5 波占位配置（push_warning 应在 stderr）",
			w.size() == 5 and fallback_first == 8,
			"waves=%d total0=%d" % [w.size(), fallback_first])
	else:
		_ok("WaveSpawner 存在", false)

	main.queue_free()
	await _wait(0.1)
