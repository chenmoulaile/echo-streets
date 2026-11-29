## 复核探针（过场复核员·第1轮）：带窗口实机核对 docs/pdf_gap_audit.md §5.4 cutscene。
## mode=real：进程内只走真实入口（title -> START），先冷启动第一局看是否播，
##            再进第二局做交互验证（E 翻格 / ESC 跳过 / 横幅 3.2 秒 / 鼠标 CAPTURED）。
## mode=probe：全新进程直接实例化 main.tscn 为探针子节点，断言不播不暂停。
## 只读复核：不改任何 scripts/ 与资源；截图存 tmp/wf/。
extends Node

var passes := 0
var fails := 0
var _started: Array = []
var _ended: Array = []
var _mode := "real"

func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			_mode = a.substr(7)
	EventBus.cutscene_started.connect(func(i: int) -> void: _started.append(i))
	EventBus.cutscene_ended.connect(func(i: int, s: bool) -> void: _ended.append([i, s]))
	_run.call_deferred()

func _run() -> void:
	await get_tree().process_frame
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tmp/wf"))
	if _mode == "probe":
		await _probe_direct()
	else:
		await _real_flow()
	print("=== WFreview mode=%s pass=%d fail=%d ===" % [_mode, passes, fails])
	get_tree().quit()

# ── mode=probe：探针直接实例化 main.tscn ────────────────────────

func _probe_direct() -> void:
	_check(CutscenePlayer.enabled_for_run == false, "C0 全新进程 enabled_for_run=false")
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await _wait(0.6)
	var cp: Node = main.get_node_or_null(^"CutscenePlayer")
	_check(cp != null, "C1 main 下有 CutscenePlayer 实例")
	_check(cp == null or not (cp as CutscenePlayer).is_active(),
			"C2 探针直接实例化 main.tscn 不播过场")
	_check(not get_tree().paused, "C3 树未暂停")
	_check(not GameManager.ui_modal, "C4 ui_modal=false")
	_check(_started.is_empty(), "C5 未收到 cutscene_started")
	_shot("probe_direct_main")

# ── mode=real：真实标题屏入口 ───────────────────────────────────

func _real_flow() -> void:
	var played := await _enter_via_title("A")
	if played:
		await _wait(1.2)
		_shot("a_cold_p1_t1s")
		# 保险：若冷启动真的在播，先跳过并取消暂停再进第二局
		CutscenePlayer.skip_all()
		await _wait(0.3)
	# 第二局：静态监听器在第一局 ensure 时已装，run_started 应生效
	get_tree().change_scene_to_file("res://scenes/title.tscn")
	await _wait(0.4)
	var title: Node = get_tree().current_scene
	_check(title != null, "B0 回到标题屏")
	if title == null:
		return
	title.call("_on_start")
	await _wait(0.8)
	var main: Node = get_tree().current_scene
	_check(main != null and String(main.name) == "Main", "B1 第二局进入 Main")
	if main == null:
		return
	var cp: Node = main.get_node_or_null(^"CutscenePlayer")
	var play2: bool = cp != null and (cp as CutscenePlayer).is_active()
	_check(play2, "B2 第二局 START 过场应播放")
	if not play2:
		return
	_check(get_tree().paused, "B3 播放时树暂停")
	_check(GameManager.ui_modal, "B4 ui_modal=true")
	# A2 修复后冷启动第一局也播（规格行为），所以是两局各一条 [0, 0]
	_check(_started == [0, 0], "B5 两局各收到一次 cutscene_started(0)")
	_shot("b_run2_p1")
	await _wait(1.2)
	_shot("b_run2_p1_t1s")
	_tap(KEY_E)
	await _wait(0.3)
	_check((cp as CutscenePlayer).panel_index() == 1, "B6 E 键翻到第 2 格")
	_shot("b_run2_p2")
	_tap(KEY_ESCAPE)
	await _wait(0.3)
	_check(_ended == [[0, true], [0, true]], "B7 两次跳过各收到 cutscene_ended(0, true)")
	_check(not get_tree().paused, "B8 跳过后树取消暂停")
	_check(not GameManager.ui_modal, "B9 ui_modal=false")
	_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED,
			"B10 跳过后鼠标 CAPTURED (got %d)" % Input.mouse_mode)
	var hud: Node = main.get_node_or_null(^"Hud")
	_check(hud != null, "B11 Hud 在")
	if hud == null:
		return
	var banner: Label = hud.get(&"_chapter_title") as Label
	_check(banner != null, "B12 hud._chapter_title 仍是 Label（ChapterFlow 契约）")
	if banner == null:
		return
	_check(banner.text != "", "B13 横幅标题非空（%s）" % banner.text)
	_check(banner.modulate.a > 0.9, "B14 跳过后横幅仍满不透明 a=%.2f" % banner.modulate.a)
	_shot("b_banner_after_skip")
	await _wait(3.6)
	_check(banner.modulate.a <= 0.001, "B15 3.2 秒后横幅淡出 a=%.3f" % banner.modulate.a)
	_shot("b_banner_after_3s6")

## 冷启动第一局：change 到标题屏 -> 点 START -> 观察是否播
func _enter_via_title(tag: String) -> bool:
	get_tree().change_scene_to_file("res://scenes/title.tscn")
	await _wait(0.4)
	var title: Node = get_tree().current_scene
	_check(title != null, "%s0 标题屏就绪" % tag)
	if title == null:
		return false
	title.call("_on_start")
	await _wait(0.8)
	var main: Node = get_tree().current_scene
	_check(main != null and String(main.name) == "Main", "%s1 START 后进入 Main" % tag)
	var cp: Node = main.get_node_or_null(^"CutscenePlayer") if main else null
	var played: bool = cp != null and (cp as CutscenePlayer).is_active()
	_check(played, "%s2 冷启动第一局过场应播放（规格：真实一局才播）" % tag)
	if not played:
		print("COLD-START active=%s enabled=%s entry=%s" % [
			str(cp.is_active()) if cp else "null",
			str(CutscenePlayer.enabled_for_run),
			str(cp._is_real_scene_entry()) if cp else "null",
		])
		return false
	_check(get_tree().paused, "%s3 播放时树暂停" % tag)
	_check(GameManager.ui_modal, "%s4 ui_modal=true" % tag)
	_shot(tag + "_cold_p1_t0")
	return true

# ── 公用 ────────────────────────────────────────────────────────

func _tap(keycode: Key) -> void:
	var down: InputEventKey = InputEventKey.new()
	down.keycode = keycode
	down.physical_keycode = keycode
	down.pressed = true
	Input.parse_input_event(down)
	var up: InputEventKey = InputEventKey.new()
	up.keycode = keycode
	up.physical_keycode = keycode
	up.pressed = false
	Input.parse_input_event(up)

func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("res://tmp/wf/%s.png" % tag))
	print("SHOT ", tag)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
		print("PASS ", label)
	else:
		fails += 1
		print("FAIL ", label)
