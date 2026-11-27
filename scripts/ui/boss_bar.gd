## BOSS 血条 CanvasLayer（自装 UI，不碰 hud.gd —— 审计 §4：新 UI 一律自装）。
## class_name BossBar
## 挂载节点类型: CanvasLayer（BossBar.ensure(level) 由 level.gd 接线），layer 2。
## 平时隐藏；boss_spawned 显示：上中 y=84 标题（字号 9 琥珀色）、y=98 血条 220×5、
## 右侧 3 个阶段刻度。画法照 HudWidgets 的 HealthBar：1px 硬边、无圆角、无框、
## 不发光。进新阶段显示 def.hints[phase-1] 3 秒；连续 6 次非弱点命中显示装甲提示
## （每个 BOSS 一次）；boss_died 显示 "ECHO DOWN" 2 秒后隐藏。
class_name BossBar
extends CanvasLayer

const BAR_SIZE := Vector2(220.0, 5.0)
const BAR_POS := Vector2(130.0, 98.0)  ## (480-220)/2，上中
const AMBER := Color(0.93, 0.72, 0.30, 1.0)
const TRACK := Color(0.03, 0.03, 0.04, 0.78)
const FILL := Color(0.91, 0.30, 0.22, 0.95)
const TICK_ON := Color(0.93, 0.72, 0.30, 1.0)
const TICK_OFF := Color(0.35, 0.36, 0.34, 1.0)
const HINT_TIME := 3.0
const ARMOR_HINT := "ARMORED - AIM FOR THE VISOR"
const DOWN_TEXT := "ECHO DOWN"

static func ensure(level: Node) -> Node:
	if level == null or not level.is_inside_tree():
		return null
	var found: Node = level.get_node_or_null(^"BossBar")
	if found != null:
		return found
	var bar: BossBar = BossBar.new()
	bar.name = "BossBar"
	level.add_child(bar)
	return bar

## 血条本体。内部类不能读外部脚本常量，自带一份颜色。
class BarFill extends Control:
	var ratio: float = 1.0
	var phase: int = 1

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), TRACK)
		var w: float = maxf(size.x * clampf(ratio, 0.0, 1.0) - 2.0, 0.0)
		draw_rect(Rect2(1.0, 1.0, w, size.y - 2.0), FILL)
		for i: int in 3:
			var x: float = size.x + 6.0 + float(i) * 6.0
			draw_rect(Rect2(x, 0.0, 3.0, size.y), TICK_ON if i < phase else TICK_OFF)

var _title: Label
var _fill: BarFill
var _hint: Label
var _hint_left: float = 0.0
var _boss: Node
var _armor_hits: int = 0
var _armor_shown: bool = false

func _ready() -> void:
	layer = 2
	visible = false
	_title = _label(Vector2(0.0, 84.0), "", 9, AMBER)
	_title.size = Vector2(480.0, 12.0)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_title)
	_fill = BarFill.new()
	_fill.position = BAR_POS
	_fill.size = BAR_SIZE
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fill)
	_hint = _label(Vector2(0.0, 106.0), "", 8, Color(0.90, 0.91, 0.87, 1.0))
	_hint.size = Vector2(480.0, 12.0)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_hint)
	EventBus.boss_spawned.connect(_on_spawned)
	EventBus.boss_health_changed.connect(_on_health)
	EventBus.boss_phase_changed.connect(_on_phase)
	EventBus.boss_died.connect(_on_died)
	EventBus.zombie_hit.connect(_on_zombie_hit)

func _exit_tree() -> void:
	var pairs := [
		[&"boss_spawned", _on_spawned],
		[&"boss_health_changed", _on_health],
		[&"boss_phase_changed", _on_phase],
		[&"boss_died", _on_died],
		[&"zombie_hit", _on_zombie_hit],
	]
	for pair: Array in pairs:
		var sig: StringName = pair[0]
		if EventBus.is_connected(sig, pair[1]):
			EventBus.disconnect(sig, pair[1])

func _process(delta: float) -> void:
	if _hint_left > 0.0:
		_hint_left = maxf(_hint_left - delta, 0.0)
		if _hint_left <= 0.0:
			_hint.text = ""

func _on_spawned(boss: Node, title: String, _max_health: float) -> void:
	_boss = boss
	_armor_hits = 0
	_armor_shown = false
	_title.text = title
	_fill.ratio = 1.0
	_fill.phase = 1
	_fill.queue_redraw()
	_hint.text = ""
	_hint_left = 0.0
	visible = true

func _on_health(current: float, max_value: float) -> void:
	_fill.ratio = clampf(current / maxf(max_value, 0.001), 0.0, 1.0)
	_fill.queue_redraw()

func _on_phase(boss: Node, phase: int) -> void:
	if boss != _boss:
		return
	_fill.phase = phase
	_fill.queue_redraw()
	var d: Dictionary = boss.get("def") if boss != null else {}
	var hints: Array = d.get("hints", [])
	if hints.size() >= phase:
		_show_hint(String(hints[phase - 1]), HINT_TIME)

func _on_zombie_hit(target: Node, _damage: float, is_weakspot: bool) -> void:
	if target != _boss or _armor_shown:
		return
	if is_weakspot:
		_armor_hits = 0
		return
	_armor_hits += 1
	if _armor_hits >= 6:
		_armor_shown = true
		_show_hint(ARMOR_HINT, HINT_TIME)

func _on_died(boss: Node, _killer: Node) -> void:
	if boss != _boss:
		return
	_show_hint(DOWN_TEXT, 2.0)
	get_tree().create_timer(2.0).timeout.connect(_hide_now)

func _hide_now() -> void:
	if is_inside_tree():
		visible = false

func _show_hint(text: String, duration: float) -> void:
	_hint.text = text
	_hint_left = duration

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
