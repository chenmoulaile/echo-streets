## 章节转场层：淡出 → 黑场章节标题卡 → 重建场景 → 过场 → 淡入关卡。
## class_name: ChapterTransition
## 挂载节点类型: CanvasLayer（**直接挂在 SceneTree.root 下**，不是关卡的子节点）
## 为什么挂 root：换章靠 GameManager.reload_current_scene()，current_scene 会被整个
##   释放；转场层必须活过这次重建才能在过场结束后继续做淡入。
## layer = 9：压过 Hud=2 / Title=3 / Settings=4 / CutscenePlayer=6。
## process_mode = ALWAYS：转场期间 get_tree().paused = true，只有 ALWAYS 能继续走计时。
##
## 时序（每一段都是 _process 里的显式计时，不用 Tween —— Tween 的暂停模式跟着
## 节点走，跨场景重建时容易卡在半路）：
##   FADING_OUT  0.5s  世界冻结（paused）后黑幕从 0 拉到 1
##   CARD        2.2s  黑底标题卡（CHAPTER 0N / 标题 / 副标题 / 目标），任意键跳过
##   CUTSCENE          调 rebuild 回调重建场景 → 等新关卡的过场接管：
##                     过场开播时 0.35s 揭开黑幕；最后一格收尾 0.45s 压回黑幕
##   FADING_IN   0.6s  黑幕从当前不透明度淡到 0，随后自毁
##
## 为什么不让黑幕一路盖到过场结束：过场本身就是内容，盖住等于白播；
##   所以过场期间黑幕是透明的，只在最后一格尾部压黑，接住后面的淡入。
## headless（探针）下 begin() 直接返回 false：没有窗口就没有画面可淡，
##   调用方退回原来的同步重建，探针的时序断言不受影响。
class_name ChapterTransition
extends CanvasLayer

const FADE_OUT: float = 0.5
const CARD_TIME: float = 2.2
## 标题卡自身的淡入时长（秒）
const CARD_FADE: float = 0.25
## 过场开播后揭开黑幕的时长（秒）
const REVEAL_TIME: float = 0.35
## 过场最后一格尾部压黑幕的时长（秒），必须 < CutscenePlayer.PANEL_TIME
const TAIL_TIME: float = 0.45
const FADE_IN: float = 0.6
## 重建后等过场接管的宽限（秒）。超时仍没收到 cutscene_started 就认为本局不播过场
## （force_skip / 探针实例化关卡），直接淡入。
const CUTSCENE_GRACE: float = 0.3
## 标题卡出现后多久才接受跳过：防止上一波最后一枪的按键/点击直接把卡跳掉。
const SKIP_ARM: float = 0.15

const COL_TEXT := Color(0.95, 0.96, 0.92, 1.0)
const COL_DIM := Color(0.76, 0.78, 0.74, 1.0)
const COL_ACCENT := Color(0.93, 0.72, 0.30, 1.0)

enum Phase { IDLE, FADING_OUT, CARD, CUTSCENE, FADING_IN }

static var _current: ChapterTransition

var _phase: Phase = Phase.IDLE
var _timer: float = 0.0
var _rebuild: Callable
var _saw_cutscene: bool = false
var _reveal_left: float = 0.0
var _fade_from: float = 1.0
var _chapter_index: int = 0
var _chapter_total: int = 1
var _title_text: String = ""
var _sub_text: String = ""
var _objective_text: String = ""
var _black: ColorRect
var _card: Control
var _hint: Label

# ── 静态入口 ────────────────────────────────────────────────────

static func is_running() -> bool:
	return _current != null and is_instance_valid(_current) and _current._phase != Phase.IDLE

## 启动转场。返回 false 时调用方必须自己做同步重建（headless / 已在转场中）。
static func begin(tree: SceneTree, index: int, total: int, title: String, subtitle: String,
		objective: String, rebuild: Callable) -> bool:
	if tree == null or rebuild.is_null():
		return false
	if DisplayServer.get_name() == "headless":
		return false
	if is_running():
		return false
	var layer := ChapterTransition.new()
	layer.name = "ChapterTransition"
	layer._rebuild = rebuild
	layer._chapter_index = index
	layer._chapter_total = total
	layer._title_text = title
	layer._sub_text = subtitle
	layer._objective_text = objective
	_current = layer
	tree.root.add_child(layer)
	return true

# ── 生命周期 ────────────────────────────────────────────────────

func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	EventBus.cutscene_started.connect(_on_cutscene_started)
	EventBus.cutscene_ended.connect(_on_cutscene_ended)
	_phase = Phase.FADING_OUT
	_timer = 0.0

func _exit_tree() -> void:
	if EventBus.cutscene_started.is_connected(_on_cutscene_started):
		EventBus.cutscene_started.disconnect(_on_cutscene_started)
	if EventBus.cutscene_ended.is_connected(_on_cutscene_ended):
		EventBus.cutscene_ended.disconnect(_on_cutscene_ended)
	if _current == self:
		_current = null

# ── 计时推进 ────────────────────────────────────────────────────

func _process(delta: float) -> void:
	match _phase:
		Phase.FADING_OUT:
			_timer += delta
			_black.color.a = clampf(_timer / FADE_OUT, 0.0, 1.0)
			if _timer >= FADE_OUT:
				_phase = Phase.CARD
				_timer = 0.0
				_card.visible = true
				_card.modulate.a = 0.0
		Phase.CARD:
			_timer += delta
			_card.modulate.a = clampf(_timer / CARD_FADE, 0.0, 1.0)
			# 提示语呼吸：告诉玩家这屏可以跳过
			_hint.modulate.a = 0.45 + 0.55 * absf(sin(_timer * 2.4))
			if _timer >= CARD_TIME:
				_rebuild_and_wait()
		Phase.CUTSCENE:
			_tick_cutscene(delta)
		Phase.FADING_IN:
			_timer += delta
			_black.color.a = lerpf(_fade_from, 0.0, clampf(_timer / FADE_IN, 0.0, 1.0))
			if _timer >= FADE_IN:
				_finish()
		_:
			pass

func _tick_cutscene(delta: float) -> void:
	_timer += delta
	if not _saw_cutscene:
		# 还没等到过场接管：宽限期内保持黑场，超时视为本局不播过场
		if _timer >= CUTSCENE_GRACE:
			_begin_fade_in()
		return
	if _reveal_left > 0.0:
		_reveal_left = maxf(_reveal_left - delta, 0.0)
		_black.color.a = _reveal_left / REVEAL_TIME
		return
	var cut: CutscenePlayer = CutscenePlayer.current()
	if cut == null or not cut.is_active():
		return
	var left: float = cut.last_panel_left()
	if left >= 0.0 and left <= TAIL_TIME:
		_black.color.a = clampf(1.0 - left / TAIL_TIME, 0.0, 1.0)

# ── 过场信号 ────────────────────────────────────────────────────

func _on_cutscene_started(_index: int) -> void:
	if _phase != Phase.CUTSCENE:
		return
	_saw_cutscene = true
	_reveal_left = REVEAL_TIME

func _on_cutscene_ended(_index: int, _skipped: bool) -> void:
	if _phase != Phase.CUTSCENE:
		return
	_begin_fade_in()

# ── 阶段切换 ────────────────────────────────────────────────────

func _rebuild_and_wait() -> void:
	_card.visible = false
	_phase = Phase.CUTSCENE
	_timer = 0.0
	_saw_cutscene = false
	_reveal_left = 0.0
	_black.color.a = 1.0
	_rebuild.call()

func _begin_fade_in() -> void:
	if _phase == Phase.FADING_IN or _phase == Phase.IDLE:
		return
	_phase = Phase.FADING_IN
	_timer = 0.0
	_fade_from = _black.color.a
	# 过场没播（或被跳过）时没人负责解暂停 / 还输入，这里补上。
	# 过场刚结束的话它自己已经做完了，这里的判据不会重复改状态。
	var cut: CutscenePlayer = CutscenePlayer.current()
	if (cut == null or not cut.is_active()) and get_tree().paused:
		get_tree().paused = false
	if cut == null or not cut.is_active():
		GameManager.ui_modal = false
	if GameManager.state() == GameManager.GameState.PLAYING:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _finish() -> void:
	_phase = Phase.IDLE
	if _current == self:
		_current = null
	queue_free()

# ── 输入（标题卡跳过）───────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if _phase != Phase.CARD or _timer < SKIP_ARM:
		return
	var hit: bool = false
	if event is InputEventKey:
		var k := event as InputEventKey
		hit = k.pressed and not k.echo
	elif event is InputEventMouseButton:
		hit = (event as InputEventMouseButton).pressed
	elif event is InputEventJoypadButton:
		hit = (event as InputEventJoypadButton).pressed
	if hit:
		# 先标记已处理再重建：_rebuild_and_wait() 会重载场景并释放本节点，
		# 之后 get_viewport() 拿到的是已失效的 viewport（实机 console 报
		# `Condition "!is_inside_tree()" is true`）。
		get_viewport().set_input_as_handled()
		_rebuild_and_wait()

# ── UI ──────────────────────────────────────────────────────────

func _build_ui() -> void:
	_black = ColorRect.new()
	_black.name = "Black"
	_black.color = Color(0.0, 0.0, 0.0, 0.0)
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_black)

	_card = Control.new()
	_card.name = "Card"
	_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	_black.add_child(_card)

	var tag := _label(Vector2(0.0, 92.0), "CHAPTER %02d / %02d" % [_chapter_index + 1, _chapter_total],
		9, COL_ACCENT)
	_card.add_child(tag)

	var rule := ColorRect.new()
	rule.color = COL_ACCENT
	rule.position = Vector2(210.0, 108.0)
	rule.size = Vector2(60.0, 1.0)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(rule)

	_card.add_child(_label(Vector2(0.0, 114.0), _title_text, 20, COL_TEXT))
	_card.add_child(_label(Vector2(0.0, 143.0), _sub_text, 9, COL_DIM))
	if not _objective_text.is_empty():
		_card.add_child(_label(Vector2(0.0, 161.0), "OBJECTIVE   " + _objective_text, 9, COL_ACCENT))

	_hint = _label(Vector2(0.0, 248.0), "PRESS ANY KEY TO CONTINUE", 8, COL_DIM)
	_card.add_child(_hint)

func _label(pos: Vector2, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = Vector2(480.0, float(font_size) + 8.0)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	# 1px 近不透明描边：黑底上其实用不上，但标题卡会压在最后一格的画面上（淡入阶段）
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	l.add_theme_constant_override("outline_size", 1)
	return l
