## 章节开场分镜过场播放器（每章 5 格，35 秒，可跳过，无音频）。
## class_name: CutscenePlayer
## 挂载节点类型: CanvasLayer（CutscenePlayer.ensure(level) 由 level.gd 在
##               _load_chapter 之前调用，保证早于 chapter_started 入树）
## layer = 6：压过 Hud=2 / Title=3 / Settings=4。
## process_mode = ALWAYS：播放期间 get_tree().paused = true，只有 ALWAYS 能继续
## 计时并收 _input（引擎事实已实测，见 docs/pdf_gap_audit.md §5.4）。
## 输入全部在 _input 吃掉并 set_input_as_handled()：PAUSABLE 的 Player 收不到
## _unhandled_input，玩家不会在过场里误射/误跳/误开菜单。
## enabled_for_run 的时序说明：标题屏 _on_start 先 emit run_started 再
## change_scene_to_file（title_screen.gd:161-162），而本节点随 main.tscn 加载，
## 冷启动第一次 emit 时还没有任何实例在听。所以播放门走两条通道：
##   1) run_started 静态监听（ensure() 首次调用时挂上，挂上后本进程内所有一局都算数）
##   2) 实例挂在 root 直属关卡下（change_scene 进来的 Main；探针把 main.tscn
##      实例化成自己的子节点，走不到这条）—— 补上冷启动第一章的播放
## 探针直接实例化 main.tscn 时两条都不满足 → 不播、不暂停（验收 a）。
class_name CutscenePlayer
extends CanvasLayer

const DATA := preload("res://scripts/ui/cutscene_data.gd")

const PANEL_TIME: float = 6.5
const TYPE_CPS: float = 30.0
## 打字最迟完成时刻：保证字幕读完到翻格至少还剩 2.5 秒
const TYPE_MAX_LEAD: float = PANEL_TIME - 2.5
## 分镜图铺满全屏 1:1（480x270）—— 缩到 384x216 会走非整数倍重采样，
## 像素画直接糊掉。上下黑边改成压图的电影遮幅，字幕写在遮幅里不挡画面。
const IMG_POS := Vector2(0.0, 0.0)
const IMG_SIZE := Vector2(480.0, 270.0)
const TOP_BAR_H := 22.0
const BOTTOM_BAR_Y := 206.0
const SUB_POS := Vector2(24.0, 212.0)
const SUB_SIZE := Vector2(432.0, 30.0)
## 换格淡入时长（秒）。0.35 ≈ 21 帧，够读出"切镜"又不拖节奏。
const FADE_TIME := 0.35

static var enabled_for_run: bool = false
## 自动化截图用：DevBridge 读到 skipcut=1 时置 true，本进程内所有章节过场都不播。
static var force_skip: bool = false
static var _run_listener_installed: bool = false
static var _current: Node

var _active: bool = false
var _chapter: int = 0
var _index: int = 0
var _timer: float = 0.0
var _chars: float = 0.0
var _panel_text: String = ""
var _panels: Array[Dictionary] = []
var _chapter_title: String = ""
var _root: Control
var _pic: TextureRect
var _card: ColorRect
var _card_title: Label
var _sub: Label
var _chapter_tag: Label
var _dots: Array[ColorRect] = []

# ── 生命周期与静态入口 ──────────────────────────────────────────

static func ensure(level: Node) -> Node:
	_install_run_listener()
	if level == null or not level.is_inside_tree():
		return null
	var found: Node = level.get_node_or_null(^"CutscenePlayer")
	if found != null:
		return found
	var player: CutscenePlayer = CutscenePlayer.new()
	player.name = "CutscenePlayer"
	level.add_child(player)
	return player

## 连接挂在 EventBus（Autoload，永不释放）上的静态回调，
## 实例随场景释放后连接仍然有效 —— 这是"第二局起必然播"的兜底。
static func _install_run_listener() -> void:
	if _run_listener_installed:
		return
	_run_listener_installed = true
	EventBus.run_started.connect(_on_run_started)

static func _on_run_started() -> void:
	enabled_for_run = true

## 跳过当前正在播的过场（等价于按 ESC）。没有过场时是安全的空操作。
static func skip_all() -> void:
	if _current is CutscenePlayer and is_instance_valid(_current):
		(_current as CutscenePlayer)._finish(true)

## 当前正在播的过场实例（没有则 null）。章节转场层用它判断"过场是否还活着"，
## 决定黑幕要不要揭开、最后一格尾部要不要压黑。
static func current() -> CutscenePlayer:
	if _current is CutscenePlayer and is_instance_valid(_current):
		return _current as CutscenePlayer
	return null

func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build_ui()
	EventBus.chapter_started.connect(_on_chapter_started)

func _exit_tree() -> void:
	if EventBus.chapter_started.is_connected(_on_chapter_started):
		EventBus.chapter_started.disconnect(_on_chapter_started)
	if _current == self:
		_current = null
	if _active:
		_active = false
		# 场景在过场中被释放（换章/重开）时别把 ui_modal 钉死；
		# paused 由换章方（advance_chapter/restart_*）负责复位。
		GameManager.ui_modal = false

func is_active() -> bool:
	return _active

## 最后一格还剩多少秒。不在最后一格、或者根本没在播时返回 -1。
## 章节转场层据此在最后一格尾部把黑幕压回来，接住随后的淡入。
func last_panel_left() -> float:
	if not _active or _index + 1 < _panels.size():
		return -1.0
	return maxf(PANEL_TIME - _timer, 0.0)

func panel_index() -> int:
	return _index

# ── 播放控制 ────────────────────────────────────────────────────

func _on_chapter_started(index: int, _total: int, title: String, _objective: String) -> void:
	if _active:
		return
	if force_skip:
		return
	if not enabled_for_run and not _is_real_scene_entry():
		return
	_panels = DATA.panels_for(index)
	if _panels.is_empty():
		return
	_chapter = index
	_chapter_title = title
	_active = true
	_current = self
	get_tree().paused = true
	GameManager.ui_modal = true
	EventBus.cutscene_started.emit(index)
	_show_panel(0)

func _process(delta: float) -> void:
	if not _active:
		return
	_timer += delta
	_tick_typewriter(delta)
	# 换格淡入：图片从黑里浮出来，配合黑边遮幅读成"切镜"
	var k: float = clampf(_timer / FADE_TIME, 0.0, 1.0)
	_pic.modulate.a = k
	_card.modulate.a = k
	if _timer >= PANEL_TIME:
		_advance()

func _input(event: InputEvent) -> void:
	if not _active:
		return
	# 先标记已处理再推进/收尾：_finish() 可能换章重建场景并释放本节点，
	# 之后 get_viewport() 拿到的是已失效的 viewport。
	if event.is_action_pressed(&"interact") \
			or event.is_action_pressed(&"jump") \
			or event.is_action_pressed(&"fire"):
		get_viewport().set_input_as_handled()
		_advance()
	elif event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		_finish(true)

func _advance() -> void:
	if _index + 1 >= _panels.size():
		_finish(false)
	else:
		_show_panel(_index + 1)

func _finish(skipped: bool) -> void:
	if not _active:
		return
	_active = false
	if _current == self:
		_current = null
	visible = false
	_pic.texture = null
	EventBus.cutscene_ended.emit(_chapter, skipped)
	GameManager.ui_modal = false
	if GameManager.state() == GameManager.GameState.PLAYING:
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _is_real_scene_entry() -> bool:
	var level: Node = get_parent()
	# 本节点挂在关卡（Main）下，判据是「关卡是 root 的直接子节点」。
	# 旧写法把「关卡 == root」当判据，永远 false —— 冷启动第一局的过场因此
	# 永远不播（复核探针诊断行 COLD-START entry=false 实证，WF-20261129 修复）。
	return level != null and level.get_parent() == get_tree().root

# ── UI 构建 ─────────────────────────────────────────────────────

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "CutsceneRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_pic = TextureRect.new()
	_pic.position = IMG_POS
	_pic.size = IMG_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_pic)

	# 贴图缺失兜底：深灰卡片 + 章节标题，不报错不卡死
	_card = ColorRect.new()
	_card.position = IMG_POS
	_card.size = IMG_SIZE
	_card.color = Color(0.16, 0.16, 0.17)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	_root.add_child(_card)
	_card_title = _label(Vector2(0.0, 96.0), "", 14, Color(0.92, 0.93, 0.89))
	_card_title.size = Vector2(IMG_SIZE.x, 22.0)
	_card_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_card_title)

	# 电影遮幅：上条放章节名 + 页码点，下条放字幕 + 操作提示。
	# 压在图上而不是把图缩小 —— 画面保持 480x270 满幅，像素不被重采样。
	for bar: Array in [[0.0, TOP_BAR_H], [BOTTOM_BAR_Y, 270.0 - BOTTOM_BAR_Y]]:
		var strip := ColorRect.new()
		strip.position = Vector2(0.0, float(bar[0]))
		strip.size = Vector2(480.0, float(bar[1]))
		strip.color = Color(0.0, 0.0, 0.0, 0.92)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(strip)

	var chapter := _label(Vector2(12.0, 5.0), "", 9, Color(0.93, 0.72, 0.30))
	chapter.name = "ChapterTag"
	chapter.size = Vector2(300.0, 12.0)
	_root.add_child(chapter)
	_chapter_tag = chapter

	_sub = _label(SUB_POS, "", 11, Color(0.95, 0.96, 0.92))
	_sub.size = SUB_SIZE
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_root.add_child(_sub)

	var hint := _label(Vector2(0.0, 256.0), "E / SPACE  NEXT   ESC  SKIP", 8, Color(0.72, 0.74, 0.70))
	hint.size = Vector2(468.0, 12.0)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(hint)

	for i: int in 5:
		var dot := ColorRect.new()
		dot.position = Vector2(396.0 + i * 13.0, 9.0)
		dot.size = Vector2(5.0, 5.0)
		dot.color = Color(0.56, 0.58, 0.54)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(dot)
		_dots.append(dot)

func _label(pos: Vector2, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.62))
	l.add_theme_constant_override("outline_size", 2)
	return l

# ── 单格呈现 ────────────────────────────────────────────────────

func _show_panel(i: int) -> void:
	_index = i
	_timer = 0.0
	_chars = 0.0
	var panel: Dictionary = _panels[i]
	_panel_text = String(panel.get("text", ""))
	var tex: Texture2D = null
	var path: String = String(panel.get("shot", ""))
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	visible = true
	_pic.texture = tex
	_pic.visible = tex != null
	_card.visible = tex == null
	_pic.modulate.a = 0.0
	_card.modulate.a = 0.0
	if tex == null:
		_card_title.text = _chapter_title
	if _chapter_tag != null:
		_chapter_tag.text = "CHAPTER %02d  %s" % [_chapter + 1, _chapter_title]
	_sub.text = ""
	for j: int in _dots.size():
		_dots[j].color = Color(0.93, 0.72, 0.30) if j <= i else Color(0.56, 0.58, 0.54)

func _tick_typewriter(delta: float) -> void:
	var total: float = float(_panel_text.length())
	if total <= 0.0:
		return
	var speed: float = TYPE_CPS
	if total / TYPE_CPS > TYPE_MAX_LEAD:
		speed = total / TYPE_MAX_LEAD
	_chars = minf(_chars + delta * speed, total)
	_sub.text = _panel_text.substr(0, int(_chars))
