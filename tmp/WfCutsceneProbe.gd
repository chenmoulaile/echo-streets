## cutscene bundle 验收探针（规格 docs/pdf_gap_audit.md §5.4 验收 a）。
## 运行：Godot --headless --path D:/mygame res://tmp/wf_cutscene_runner.tscn
## 打印 === WFcutscene pass=N fail=M === 后 quit。探针退出码恒 1 属正常，
## 判定只看输出里的本行。
extends Node

const MAIN := "res://scenes/main.tscn"
const CUT := preload("res://scripts/ui/cutscene_player.gd")
const DATA := preload("res://scripts/ui/cutscene_data.gd")

var _pass: int = 0
var _fail: int = 0
var _started: Array[int] = []
var _ended: Array = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await _run()
	print("=== WFcutscene pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _check(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		print("[FAIL] ", what)

func _run() -> void:
	EventBus.cutscene_started.connect(_on_cs_started)
	EventBus.cutscene_ended.connect(_on_cs_ended)
	_check_data()
	_check_shots()
	_check_lines()
	await _phase_disabled()
	await _phase_enabled()

func _on_cs_started(index: int) -> void:
	_started.append(index)

func _on_cs_ended(index: int, skipped: bool) -> void:
	_ended.append([index, skipped])

# ── 数据层断言 ──────────────────────────────────────────────────

func _check_data() -> void:
	for i: int in 4:
		var panels: Array[Dictionary] = DATA.panels_for(i)
		_check(panels.size() == 5, "ch%d 有 5 格（实际 %d）" % [i + 1, panels.size()])
		for p: Dictionary in panels:
			var text: String = String(p.get("text", ""))
			_check(not text.is_empty(), "ch%d 文案非空" % (i + 1))
			var lines: PackedStringArray = text.split("\n")
			_check(lines.size() <= 2, "ch%d 文案不超过 2 行" % (i + 1))
			for line: String in lines:
				_check(line.length() <= 44, "ch%d 每行不超过 44 字符" % (i + 1))
			_check(ResourceLoader.exists(String(p.get("shot", ""))),
				"ch%d 分镜图存在 %s" % [i + 1, p.get("shot", "")])
		var poses: Array[Dictionary] = DATA.poses_for(i)
		_check(poses.size() == 5, "ch%d 有 5 组位姿（实际 %d）" % [i + 1, poses.size()])
		for q: Dictionary in poses:
			_check(q.has("pos") and q.has("yaw_deg") and q.has("pitch_deg"),
				"ch%d 位姿键齐全" % (i + 1))
	var total: float = CUT.PANEL_TIME * 5.0
	_check(total >= 30.0 and total <= 60.0, "总时长 %.0f 秒落在 30-60" % total)

# ── 分镜图断言 ──────────────────────────────────────────────────

func _check_shots() -> void:
	var count: int = 0
	for n: int in range(1, 5):
		for k: int in range(1, 6):
			var path := "res://assets/cutscene/ch%02d_%d.png" % [n, k]
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			_check(img != null, "分镜 %s 可读" % path)
			if img != null:
				_check(img.get_width() == 480 and img.get_height() == 270,
					"%s 尺寸 480x270（实际 %dx%d）" % [path, img.get_width(), img.get_height()])
				count += 1
	_check(count == 20, "20 张分镜齐全（实际 %d）" % count)

# ── 行数红线（ReadAllLines 口径：按 \n 计行）────────────────────

func _check_lines() -> void:
	_check(_lines("res://scripts/ui/hud.gd") <= 270, "hud.gd 不超过 270 行")
	_check(_lines("res://scripts/ui/hud_status.gd") <= 220, "hud_status.gd 不超过 220 行")

func _lines(path: String) -> int:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n: int = 0
	while not f.eof_reached():
		f.get_line()
		n += 1
	return n

# ── 运行期相位 ──────────────────────────────────────────────────

func _phase_disabled() -> void:
	_check(CUT.enabled_for_run == false, "初始 enabled_for_run 为 false")
	GameManager.set_chapter(0)
	var main: Node = (load(MAIN) as PackedScene).instantiate()
	add_child(main)
	for _i: int in 4:
		await get_tree().process_frame
	var cs: Node = main.get_node_or_null(^"CutscenePlayer")
	_check(cs != null, "ensure 已把 CutscenePlayer 入树")
	_check(cs != null and cs.call(&"is_active") == false, "禁用时实例化 main 不播过场")
	_check(get_tree().paused == false, "禁用时不暂停树")
	_check(GameManager.ui_modal == false, "禁用时不占 ui_modal")
	_check(_started.is_empty(), "未收到 cutscene_started")
	_check(_no_forbidden_nodes(main), "场景树无 AudioStreamPlayer / Light3D")
	main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

func _phase_enabled() -> void:
	EventBus.run_started.emit()
	_check(CUT.enabled_for_run == true, "emit run_started 后 enabled_for_run 为 true")
	var main: Node = (load(MAIN) as PackedScene).instantiate()
	add_child(main)
	for _i: int in 4:
		await get_tree().process_frame
	var cs: Node = main.get_node_or_null(^"CutscenePlayer")
	_check(cs != null and cs.call(&"is_active") == true, "启用后 chapter_started 触发过场")
	_check(get_tree().paused == true, "过场激活时树已暂停")
	_check(GameManager.ui_modal == true, "过场激活时 ui_modal 为真")
	_check(_started.size() == 1 and _started[0] == 0, "收到 cutscene_started(0)")
	if cs == null or cs.call(&"is_active") == false:
		main.queue_free()
		return
	_check(cs.call(&"panel_index") == 0, "初始 panel_index 为 0")
	# 左键：翻格且玩家弹药不变（过场吃掉输入，Player 的 _unhandled_input 收不到）
	var player: Node = main.get_node_or_null(^"Player")
	var mag0: int = -1
	if player != null and player.has_method(&"active_weapon"):
		var w: Node = player.call(&"active_weapon")
		if w != null and w.has_method(&"mag_ammo"):
			mag0 = int(w.call(&"mag_ammo"))
	_click(MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(cs.call(&"panel_index") == 1, "左键翻到第 2 格（实际 %d）" % int(cs.call(&"panel_index")))
	if player != null and player.has_method(&"active_weapon"):
		var w2: Node = player.call(&"active_weapon")
		if w2 != null and w2.has_method(&"mag_ammo"):
			_check(int(w2.call(&"mag_ammo")) == mag0,
				"过场期间左键不耗弹药（mag=%d）" % mag0)
	_tap(KEY_E)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(cs.call(&"panel_index") == 2, "E 翻到第 3 格（实际 %d）" % int(cs.call(&"panel_index")))
	_tap(KEY_ESCAPE)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_ended.size() >= 1 and _ended[0][0] == 0 and _ended[0][1] == true,
		"收到 cutscene_ended(0, true)")
	_check(cs.call(&"is_active") == false, "ESC 跳过后过场结束")
	_check(get_tree().paused == false, "跳过后树取消暂停")
	_check(GameManager.ui_modal == false, "跳过后 ui_modal 复位")
	# headless 的 DisplayServer 不存鼠标模式（实测 set 后读回仍为 0），
	# 这条只在带窗口运行时能真实验证；headless 下降级为断言 _finish 的
	# CAPTURED 分支条件（state==PLAYING）成立。
	if DisplayServer.get_name() == "headless":
		_check(GameManager.state() == GameManager.GameState.PLAYING,
			"跳过时处于 PLAYING（CAPTURED 分支条件；headless 无法读鼠标模式）")
	else:
		_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "跳过后鼠标 CAPTURED")
	main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	# 自动推进：等 8 个游戏秒 > 7 秒单格时长。time_scale=10 下 create_timer 与
	# _process 的 delta 同被缩放，8 游戏秒 = 0.8 真实秒。
	Engine.time_scale = 10.0
	var main2: Node = (load(MAIN) as PackedScene).instantiate()
	add_child(main2)
	for _i: int in 4:
		await get_tree().process_frame
	var cs2: Node = main2.get_node_or_null(^"CutscenePlayer")
	_check(cs2 != null and cs2.call(&"is_active") == true, "换局实例化过场再次播放")
	await get_tree().create_timer(8.0).timeout
	var idx: int = int(cs2.call(&"panel_index")) if cs2 != null else -1
	_check(idx >= 1, "无输入下 panel_index 自动 +1（实际 %d）" % idx)
	CUT.skip_all()
	Engine.time_scale = 1.0
	main2.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

func _click(button: MouseButton) -> void:
	var down: InputEventMouseButton = InputEventMouseButton.new()
	down.button_index = button
	down.pressed = true
	Input.parse_input_event(down)
	var up: InputEventMouseButton = InputEventMouseButton.new()
	up.button_index = button
	up.pressed = false
	Input.parse_input_event(up)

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

func _no_forbidden_nodes(root: Node) -> bool:
	var ok_audio: bool = root.find_children("*", "AudioStreamPlayer", true, false).is_empty()
	var ok_audio3d: bool = root.find_children("*", "AudioStreamPlayer3D", true, false).is_empty()
	var ok_light: bool = root.find_children("*", "Light3D", true, false).is_empty()
	return ok_audio and ok_audio3d and ok_light
