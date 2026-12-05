## HUD 状态文字部件：左上进度块（细杆/章节号/波次/击杀）、上中威胁读数、
## 中线状态文字、章节横幅、教程提示。从 hud.gd 拆出（PDF 红线单文件 ≤300，
## hud.gd 要减到 ≤270）。
## class_name: HudStatus
## 挂载节点类型: Control（由 Hud._build_ui() 创建，挂在 HudRoot 下）
## 交互约定：Hud 保留全部 EventBus 接线，本类只收命令不连信号；
##          tick(delta) 由 Hud._process 每帧调用，横幅/教程的淡入淡出在这里走。
## 排版口径（用户 m11566：高级、简洁）：四角分区，互不重叠；每块只留一条主线
## + 一条辅助线；分块靠留白分离，不画分隔框 —— 480x270 上加框就是凿洞。
class_name HudStatus
extends Control

const LOGICAL_W := 480.0
## 章节横幅停留时长。低于 1.5 秒读不完副标题，高于 4 秒会压住第一波的视野。
const BANNER_TIME := 3.2
## 教程提示的淡出时长（秒）。教程是"读一眼就走"的信息，不是常驻 HUD。
const TUTORIAL_FADE := 0.45

const COL_TEXT := Color(0.95, 0.96, 0.92, 1.0)
const COL_DIM := Color(0.76, 0.78, 0.74, 1.0)
const COL_ACCENT := Color(0.93, 0.72, 0.30, 1.0)
const COL_DANGER := Color(0.91, 0.30, 0.22, 1.0)

var _accent_rule: ColorRect
var _chapter_tag: Label
var _wave_text: Label
var _kill_text: Label
var _threat_text: Label
var _state_text: Label
var _chapter_title: Label
var _chapter_sub: Label
var _tutorial_text: Label
var _banner_left: float = 0.0
var _tutorial_left: float = 0.0

func _init() -> void:
	name = "HudStatus"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()

func tick(delta: float) -> void:
	if _banner_left > 0.0:
		_banner_left = maxf(_banner_left - delta, 0.0)
		# 前 0.25 秒淡入、最后 0.6 秒淡出，中间保持满不透明 —— 硬切会读成掉帧
		var a: float = clampf((BANNER_TIME - _banner_left) / 0.25, 0.0, 1.0)
		if _banner_left < 0.6:
			a = _banner_left / 0.6
		_chapter_title.modulate.a = a
		_chapter_sub.modulate.a = a
	if _tutorial_left > 0.0:
		_tutorial_left = maxf(_tutorial_left - delta, 0.0)
		_tutorial_text.modulate.a = clampf(_tutorial_left / TUTORIAL_FADE, 0.0, 1.0)

# ── 公开命令（Hud 的信号回调转发到这里）─────────────────────────

## 章节开场横幅：标题与目标由横幅"宣布"，左上常驻块只放编号（show_chapter 顺带更新）。
## 波次序号由调用方在换章时用 set_wave(1) 复位。
func show_chapter(index: int, total: int, title: String, objective: String) -> void:
	_chapter_tag.text = "CH %02d / %02d" % [index + 1, total]
	_chapter_title.text = title
	_chapter_sub.text = objective
	_banner_left = BANNER_TIME

func set_wave(n: int) -> void:
	_wave_text.text = "WAVE %d" % n

func set_kills(n: int) -> void:
	_kill_text.text = "KILLS %d" % n

## 威胁读数 = 压力词 + 存活数，一行两段。合并成一行而不是两个标签：
## 它们永远同时变化，拆成两行会让上中区变成一块方阵。
func set_threat(word: String, alive: int) -> void:
	_threat_text.text = "%s   %d" % [word, alive]
	var col: Color = COL_DIM
	if word == "CRITICAL" or word == "HIGH":
		col = COL_DANGER
	elif word == "ALERT":
		col = COL_ACCENT
	_threat_text.add_theme_color_override("font_color", col)

func set_state_text(text: String) -> void:
	_state_text.text = text

## 教程提示：一次性显示一条，N 秒后淡出。同一条重复推送不重播，避免刷屏。
func show_tutorial(text: String) -> void:
	if text.is_empty():
		return
	if _tutorial_text.text == text and _tutorial_left > 0.0:
		return
	_tutorial_text.text = text
	_tutorial_text.modulate.a = 1.0
	_tutorial_left = Tutorial.HOLD_TIME

## ChapterFlow 探针靠 hud.get("_chapter_title") 断言横幅标题，必须保留这条访问路径。
func title_label() -> Label:
	return _chapter_title

# ── 构建 ────────────────────────────────────────────────────────

func _build() -> void:
	# 左上进度块：左侧 2x22 的琥珀色细杆把三行文字捆成一组，
	# 比给文字加框省空间，也比纯文字更容易在杂乱场景里被认出来。
	_accent_rule = ColorRect.new()
	_accent_rule.position = Vector2(12.0, 9.0)
	_accent_rule.size = Vector2(2.0, 26.0)
	_accent_rule.color = COL_ACCENT
	_accent_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_accent_rule)

	_chapter_tag = _label(Vector2(20.0, 6.0), "CH 01", 9, COL_ACCENT)
	add_child(_chapter_tag)
	_wave_text = _label(Vector2(20.0, 17.0), "WAVE 1", 12, COL_TEXT)
	add_child(_wave_text)
	_kill_text = _label(Vector2(20.0, 31.0), "KILLS 0", 9, COL_DIM)
	add_child(_kill_text)

	# 上中威胁读数：压在章节横幅之上 8px，横幅出现时两者不重叠
	_threat_text = _label(Vector2(0.0, 6.0), "CALM", 9, COL_DIM)
	_threat_text.size = Vector2(LOGICAL_W, 12.0)
	_threat_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_threat_text)

	# 死亡 / 暂停提示压在画面中线偏上，避开准星
	_state_text = _label(Vector2(0.0, 112.0), "", 18, COL_TEXT)
	_state_text.size = Vector2(LOGICAL_W, 26.0)
	_state_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_state_text)

	# 章节横幅：标题 + 目标，只在开场 3.2 秒存在
	_chapter_title = _label(Vector2(0.0, 44.0), "", 15, COL_TEXT)
	_chapter_title.size = Vector2(LOGICAL_W, 19.0)
	_chapter_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chapter_title.modulate.a = 0.0
	add_child(_chapter_title)
	_chapter_sub = _label(Vector2(0.0, 62.0), "", 9, COL_DIM)
	_chapter_sub.size = Vector2(LOGICAL_W, 13.0)
	_chapter_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chapter_sub.modulate.a = 0.0
	add_child(_chapter_sub)

	# 教程提示压在血条上方：左下角是玩家视线余光区，不挡视野也不和准星抢位置
	_tutorial_text = _label(Vector2(12.0, 222.0), "", 9, COL_TEXT)
	_tutorial_text.size = Vector2(320.0, 13.0)
	_tutorial_text.modulate.a = 0.0
	add_child(_tutorial_text)

func _label(pos: Vector2, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	# 1px 描边而不是偏移投影：投影会让每个字向右下长黑边，480x270 上读成"脏"。
	# 描边必须 1px 且接近不透明：2px + 半透明会把 9~12 号字的笔画整个吃掉，
	# 白字在亮场景上读成灰糊（2026-12-05 截帧取证）。
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	l.add_theme_constant_override("outline_size", 1)
	return l
