## 三选一词条面板（自装 UI，不碰 hud.gd —— 审计 §4）。
## class_name PerkPicker
## 挂载节点类型: CanvasLayer，layer 6（Hud=2 / Title=3 / Settings=4 之上），
##               PerkPicker.ensure(level) 由 level.gd 接线（照 CutscenePlayer 模式）。
## 发放时机（PDF）：chapter_advanced 之后的的新章 + 开场过场结束（cutscene_ended）。
## pending_chapter 由 PerkState 在 chapter_advanced 写入；第 4 章通关走
## LEVEL_COMPLETE 不发 chapter_advanced，因此第四关打完不再弹。
## 暂停模式照 settings_panel：打开置 ui_modal=true 且 get_tree().paused=true，
## process_mode=ALWAYS；关闭时若仍在游玩恢复 CAPTURED。
## 输入：1/2/3（weapon_1..3 动作 —— 树暂停时 Player 收不到，零冲突）选一条，
##       ESC（pause）= 随机选一条；鼠标点按钮。键盘全在 _unhandled_input 吃掉
##       （GameManager 见 ui_modal 会让路，同设置面板的 ESC 分工）。
class_name PerkPicker
extends CanvasLayer

const PANEL_SIZE := Vector2(360.0, 200.0)
const BG_COLOR := Color(0.03, 0.04, 0.06, 0.88)
const PANEL_COLOR := Color(0.10, 0.11, 0.14, 0.97)
const BORDER_COLOR := Color(0.55, 0.62, 0.68, 1.0)
const AMBER := Color(0.93, 0.72, 0.30, 1.0)
const TEXT_COLOR := Color(0.88, 0.90, 0.84, 1.0)
const DIM_COLOR := Color(0.62, 0.66, 0.62, 1.0)

static func ensure(level: Node) -> Node:
	PerkState.ensure_wired()
	if level == null or not level.is_inside_tree():
		return null
	var found: Node = level.get_node_or_null(^"PerkPicker")
	if found != null:
		return found
	var picker: PerkPicker = PerkPicker.new()
	picker.name = "PerkPicker"
	level.add_child(picker)
	return picker

var _active: bool = false
var _choices: Array[String] = []
var _buttons: Array[Button] = []

func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build_ui()
	EventBus.cutscene_ended.connect(_on_cutscene_ended)

func _exit_tree() -> void:
	if EventBus.cutscene_ended.is_connected(_on_cutscene_ended):
		EventBus.cutscene_ended.disconnect(_on_cutscene_ended)
	if _active:
		_active = false
		# 场景在面板开着时被释放（换章/重开）：ui_modal 别钉死；
		# paused 由换章方负责复位（同 CutscenePlayer._exit_tree 约定）。
		GameManager.ui_modal = false

func is_active() -> bool:
	return _active

func choice_ids() -> Array[String]:
	return _choices

# ── 发放与选择 ──────────────────────────────────────────────────

func _on_cutscene_ended(_chapter: int, _skipped: bool) -> void:
	# 只在新章的过场结束后发一次；pending 由 chapter_advanced 写入。
	if PerkState.pending_chapter != GameManager.chapter_index():
		return
	PerkState.pending_chapter = -1
	# 修复（复核意见 1）：不能在信号内同步 offer —— CutscenePlayer._finish 在
	# emit 之后才复位 ui_modal/paused/鼠标（cutscene_player.gd:162-165），同步
	# 设置会被它覆盖成"不暂停+鼠标锁定+ESC 误入暂停菜单"。deferred 到帧末
	# 执行，落在 _finish 尾段之后，模态与暂停得以保留。
	call_deferred(&"offer")

## 弹三选一（过场回调与探针共用）。非游玩态或候选不足 3 条时静默跳过。
func offer() -> void:
	if _active or GameManager.state() != GameManager.GameState.PLAYING:
		return
	var eligible: Array[String] = PerkState.eligible_ids()
	if eligible.size() < 3:
		return
	eligible.shuffle()
	_choices = [eligible[0], eligible[1], eligible[2]]
	_active = true
	visible = true
	get_tree().paused = true
	GameManager.ui_modal = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh()
	EventBus.perk_offered.emit(_choices)

## 选择一个候选（键盘 / 鼠标 / 探针共用）。越界静默。
func select(index: int) -> void:
	if not _active or index < 0 or index >= _choices.size():
		return
	var id: String = _choices[index]
	_close()
	# 先关面板再发信号：take 广播 perk_taken，Player 立即重灌乘数。
	PerkState.take(id)

func _close() -> void:
	_active = false
	visible = false
	GameManager.ui_modal = false
	if GameManager.state() == GameManager.GameState.PLAYING:
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event.is_action_pressed(&"weapon_1"):
		select(0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"weapon_2"):
		select(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"weapon_3"):
		select(2)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"pause"):
		select(randi() % _choices.size())
		get_viewport().set_input_as_handled()

# ── UI 构建（照 SettingsPanel 的代码建 UI 手法：1px 硬边、无圆角、无发光）──

func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = BG_COLOR
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel := Panel.new()
	panel.size = PANEL_SIZE
	panel.position = (Vector2(480.0, 270.0) - PANEL_SIZE) * 0.5
	panel.add_theme_stylebox_override("panel", _box(PANEL_COLOR, BORDER_COLOR))
	add_child(panel)

	var title := _label(Vector2(16.0, 12.0), "SELECT UPGRADE", 13, AMBER)
	panel.add_child(title)
	var hint := _label(Vector2(16.0, PANEL_SIZE.y - 20.0),
		"1 / 2 / 3  CHOOSE   ESC  RANDOM", 9, DIM_COLOR)
	panel.add_child(hint)

	for i: int in 3:
		var b := Button.new()
		b.position = Vector2(16.0, 42.0 + i * 34.0)
		b.size = Vector2(PANEL_SIZE.x - 32.0, 28.0)
		b.add_theme_font_size_override("font_size", 10)
		b.add_theme_color_override("font_color", TEXT_COLOR)
		b.add_theme_stylebox_override("normal", _box(Color(0.16, 0.18, 0.22, 1.0), BORDER_COLOR))
		b.add_theme_stylebox_override("hover", _box(Color(0.24, 0.27, 0.32, 1.0), BORDER_COLOR))
		b.add_theme_stylebox_override("pressed", _box(Color(0.32, 0.36, 0.42, 1.0), BORDER_COLOR))
		b.pressed.connect(select.bind(i))
		panel.add_child(b)
		_buttons.append(b)

func _refresh() -> void:
	for i: int in _buttons.size():
		var e: Dictionary = PerkPool.entry(_choices[i])
		_buttons[i].text = "%d   %s   %s" % [
			i + 1, String(e.get("label", _choices[i])), String(e.get("desc", ""))]

func _label(pos: Vector2, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l

func _box(fill: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(0)
	return sb
