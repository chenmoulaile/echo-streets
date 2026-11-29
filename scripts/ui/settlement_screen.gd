## 通关结算屏（M2）：demo 打完四章后的汇总面板。
## class_name: SettlementScreen
## 挂载节点类型: CanvasLayer（ensure(level) 由 level.gd 调用，自装不碰 hud.gd）
## layer = 5：压过 Hud=2 / Title=3 / Settings=4，让位 CutscenePlayer=6。
## 契约：hud.gd 的状态文字 "DEMO CLEARED   -   R TO RESTART" 保持原样
## （wf_boss_roster 探针断言口径）；本屏是中央汇总面板，不接管输入 ——
## R 重开仍由 level.gd 的 _unhandled_input 走 restart_demo()。
## 数据源：run_started 记起点（static 跨场景），kill_count() 与 chapter_total()
## 在 LEVEL_COMPLETE 时刻读取。换章/重开时面板随场景释放或隐藏。
class_name SettlementScreen
extends CanvasLayer

## 本局开始时刻（static：run_started 在切场景前发出，实例可能还没建）
static var run_start_ms: int = -1

var _panel: Control
var _kills_label: Label
var _time_label: Label
var _prompt: Label
var _blink: float = 0.0

static func ensure(level: Node) -> Node:
	if level == null or not level.is_inside_tree():
		return null
	var found: Node = level.get_node_or_null(^"SettlementScreen")
	if found != null:
		return found
	var screen: SettlementScreen = SettlementScreen.new()
	screen.name = "SettlementScreen"
	level.add_child(screen)
	return screen

func _ready() -> void:
	layer = 5
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	# 计时起点不能靠 run_started 信号 —— 它在切场景前发出，本实例还不存在
	# （与过场播放器同一个冷启动时序坑）。第一章主场景首载即为本局起点，
	# 换章/重开时 chapter_index != 0 或 DEOAD 重开都会重新走到这里按序号判别。
	if GameManager.chapter_index() == 0:
		run_start_ms = Time.get_ticks_msec()
	EventBus.game_state_changed.connect(_on_game_state)

func _exit_tree() -> void:
	if EventBus.game_state_changed.is_connected(_on_game_state):
		EventBus.game_state_changed.disconnect(_on_game_state)

func _build_ui() -> void:
	_panel = Control.new()
	_panel.name = "SettlementPanel"
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(dim)

	var title := _label(Vector2(0.0, 92.0), "DEMO  CLEARED", 26, Color(0.34, 0.84, 0.90))
	title.size = Vector2(480.0, 34.0)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel.add_child(title)

	var rule := ColorRect.new()
	rule.color = Color(0.34, 0.84, 0.90, 0.6)
	rule.position = Vector2(140.0, 130.0)
	rule.size = Vector2(200.0, 2.0)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(rule)

	_kills_label = _label(Vector2(0.0, 142.0), "KILLS  0", 11, Color(0.88, 0.90, 0.84))
	_kills_label.size = Vector2(480.0, 16.0)
	_kills_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel.add_child(_kills_label)

	_time_label = _label(Vector2(0.0, 160.0), "TIME  0:00", 11, Color(0.88, 0.90, 0.84))
	_time_label.size = Vector2(480.0, 16.0)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel.add_child(_time_label)

	var chapters := _label(Vector2(0.0, 178.0),
		"CHAPTERS  %d / %d" % [GameManager.chapter_total(), GameManager.chapter_total()],
		10, Color(0.55, 0.60, 0.60))
	chapters.size = Vector2(480.0, 14.0)
	chapters.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel.add_child(chapters)

	_prompt = _label(Vector2(0.0, 210.0), "R  -  RESTART DEMO", 12, Color(0.34, 0.84, 0.90))
	_prompt.size = Vector2(480.0, 16.0)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel.add_child(_prompt)

func _label(pos: Vector2, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.7))
	l.add_theme_constant_override("outline_size", 2)
	return l

func _on_game_state(new_state: int) -> void:
	if new_state == int(GameManager.GameState.LEVEL_COMPLETE):
		_fill_stats()
		visible = true
	elif new_state == int(GameManager.GameState.PLAYING):
		visible = false

func _fill_stats() -> void:
	_kills_label.text = "KILLS  %d" % GameManager.kill_count()
	var ms: int = 0
	if run_start_ms >= 0:
		ms = Time.get_ticks_msec() - run_start_ms
	var minutes: int = ms / 60000
	var seconds: int = (ms % 60000) / 1000
	_time_label.text = "TIME  %d:%02d" % [minutes, seconds]

func _process(delta: float) -> void:
	if not visible:
		return
	_blink += delta
	_prompt.modulate.a = 0.45 + 0.55 * absf(sin(_blink * 2.2))
