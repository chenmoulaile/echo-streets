## 全流程 E2E 探针（M2）：真实入口跑完四章 → 结算 → 重开。
## 运行：Godot --path D:\mygame --headless res://tmp/e2e_runner.tscn
## 判定只看 === E2E === 行；退出码恒 1 属探针约定。
## 结构：launcher 把本探针挂在 root 直下（current_scene 是关卡，
## advance_chapter 的 reload_current_scene 才会重建关卡而不是探针）。
## 流程：run_started（模拟标题屏 START）→ main 冷启动（走 A2 修复后的
## 过场路径，逐章 skip）→ 每章 debug_goto_wave 到高潮段 → 持续清场杀 BOSS
## → chapter_advanced ×3 → LEVEL_COMPLETE + SettlementScreen → 真实 R 键
## restart_demo → 回到第一章 PLAYING。
extends Node

static var _active: Node = null

const MAIN := "res://scenes/main.tscn"

var _pass := 0
var _fail := 0
var _chapters: Array[int] = []
var _boss_spawns := 0
var _boss_deaths := 0
var _advances: Array[int] = []
var _perk_takes := 0

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _ready() -> void:
	_active = self
	EventBus.chapter_started.connect(func(i: int, _t: int, _ti: String, _o: String) -> void:
		_chapters.append(i))
	EventBus.chapter_advanced.connect(func(i: int) -> void: _advances.append(i))
	EventBus.boss_spawned.connect(func(_b: Node, _t: String, _m: float) -> void: _boss_spawns += 1)
	EventBus.boss_died.connect(func(_b: Node, _k: Node) -> void: _boss_deaths += 1)
	EventBus.perk_taken.connect(func(_p: String) -> void: _perk_takes += 1)
	_run.call_deferred()

func _run() -> void:
	await get_tree().process_frame
	print("=== E2E RUN START ===")
	# 模拟标题屏 START 的两步：先 run_started 再切主场景（title_screen.gd:161-162 同序）
	EventBus.run_started.emit()
	get_tree().change_scene_to_file(MAIN)
	await _wait(1.6)
	_check_main("E1 冷启动进入 Main")
	if get_tree().current_scene == null or get_tree().current_scene.name != "Main":
		print("=== E2E pass=%d fail=%d ===" % [_pass, _fail])
		get_tree().quit(1)
		return

	# ── 四章逐章推进 ──
	for ch: int in 4:
		await _finish_chapter(ch)
	_ok("四章 chapter_started 0..3", _chapters == [0, 1, 2, 3], str(_chapters))
	_ok("chapter_advanced 1..3", _advances == [1, 2, 3], str(_advances))
	_ok("BOSS 生成 ×4", _boss_spawns == 4, str(_boss_spawns))
	_ok("BOSS 死亡 ×4", _boss_deaths == 4, str(_boss_deaths))

	# ── 结算 ──
	await _wait(0.6)
	var cur := get_tree().current_scene
	_ok("E2 末章 LEVEL_COMPLETE", GameManager.state() == GameManager.GameState.LEVEL_COMPLETE,
		"state=%d" % int(GameManager.state()))
	var text := ""
	var hud: Node = cur.get_node_or_null("Hud") if cur != null else null
	if hud != null:
		var st: Node = hud.get("_status")
		if st != null:
			text = String(st.get("_state_text").get("text"))
	_ok("E3 Hud 状态文字保持契约", text == "DEMO CLEARED   -   R TO RESTART", "\"%s\"" % text)
	var ss: Node = cur.get_node_or_null("SettlementScreen") if cur != null else null
	_ok("E4 SettlementScreen 已挂载", ss != null, "")
	_ok("E5 结算屏可见", ss != null and ss.visible, "")
	if ss != null and ss.visible:
		var kills_label: Label = ss.get("_kills_label")
		var time_label: Label = ss.get("_time_label")
		_ok("E6 结算击杀数 > 0", kills_label != null and kills_label.text != "KILLS  0",
			kills_label.text if kills_label != null else "null")
		_ok("E7 结算用时非零", time_label != null and time_label.text != "TIME  0:00",
			time_label.text if time_label != null else "null")
	_ok("E8 击杀计数 > 0", GameManager.kill_count() > 0, str(GameManager.kill_count()))
	_ok("E9 通关自动存档", GameManager.has_save(), "")

	# ── 真实 R 键重开（level._unhandled_input 的 reload 动作）──
	var evs := InputMap.action_get_events(&"reload")
	var used_key := false
	if evs.size() > 0 and evs[0] is InputEventKey:
		var bound := evs[0] as InputEventKey
		var down := InputEventKey.new()
		down.keycode = bound.keycode
		down.physical_keycode = bound.physical_keycode
		down.pressed = true
		Input.parse_input_event(down)
		var up := InputEventKey.new()
		up.keycode = bound.keycode
		up.physical_keycode = bound.physical_keycode
		up.pressed = false
		Input.parse_input_event(up)
		used_key = true
	_ok("E10 reload 动作已绑定键盘", used_key, "")
	var t := 0.0
	while t < 6.0 and (GameManager.chapter_index() != 0
			or GameManager.state() != GameManager.GameState.PLAYING):
		await _wait(0.2)
		t += 0.2
	_ok("E11 R 重开回到第一章 PLAYING", GameManager.chapter_index() == 0
		and GameManager.state() == GameManager.GameState.PLAYING,
		"ch=%d state=%d" % [GameManager.chapter_index(), int(GameManager.state())])
	var cur2 := get_tree().current_scene
	_ok("E12 场景重建为 Main", cur2 != null and cur2.name == "Main", "")
	var ss2: Node = cur2.get_node_or_null("SettlementScreen") if cur2 != null else null
	_ok("E13 新一局结算屏不可见", ss2 != null and not ss2.visible, "")
	_ok("E14 三次换章各选了一条词条", _perk_takes >= 3, str(_perk_takes))
	_check_no_lights()
	print("=== E2E pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _check_main(label: String) -> void:
	var cur := get_tree().current_scene
	_ok(label, cur != null and cur.name == "Main",
		str(cur.name) if cur != null else "null")

# ── 单章推进 ────────────────────────────────────────────────────

func _finish_chapter(index: int) -> void:
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline:
		await _wait(0.4)
		var cur := get_tree().current_scene
		if cur == null or cur.name != "Main":
			continue
		# 过场开着就跳（每章开场都会播，enabled_for_run 已被 run_started 打开）
		CutscenePlayer.skip_all()
		# 换章后的三选一词条面板也在暂停等输入：探针共用入口直接选第一条
		var picker: Node = cur.get_node_or_null("PerkPicker")
		if picker != null and picker.call("is_active") == true:
			picker.call("select", 0)
		if get_tree().paused:
			continue
		if GameManager.state() != GameManager.GameState.PLAYING:
			continue
		var pl: Node = cur.get_node_or_null("Player")
		var sp: Node = cur.get_node_or_null("WaveSpawner")
		if pl == null or sp == null:
			continue
		pl.call("heal", 40.0)  # E2E 不测生存压力，保活即可
		if int(sp.call("current_wave")) < int(sp.call("total_waves")) - 1:
			sp.call("debug_goto_wave", int(sp.call("total_waves")) - 1)
		# 清场：杂鱼 + BOSS 召唤物
		for z: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
			if z.is_active_zombie():
				z.call("take_damage", 9999.0, false, pl)
		var world: Node = cur.get_node_or_null("World")
		if world != null:
			for n: Node in world.get_children():
				if n is BossBase:
					n.call("take_damage", 200000.0, false, pl)
		# 本章完成判定：0..2 章看 chapter_index 前进，第 3 章看 LEVEL_COMPLETE
		if index < 3 and GameManager.chapter_index() == index + 1:
			return
		if index == 3 and GameManager.state() == GameManager.GameState.LEVEL_COMPLETE:
			return
	_ok("第 %d 章在时限内完成" % (index + 1), false,
		"ch_seen=%s" % str(_chapters))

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
