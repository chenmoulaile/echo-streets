## 节奏段横幅 CanvasLayer（自装 UI，不碰 hud.gd —— 审计 §4）。
## class_name SegmentBanner
## 挂载节点类型: CanvasLayer（SegmentBanner.ensure(level) 由 level.gd 接线），layer 2。
## wave_segment_changed 时上中 y=44 显示段名（字号 12 琥珀色，3 秒淡出）；
## PREP / HOLD 期间横幅下方常驻倒计时（如 0:18）+ 一行提示；
## supply_picked_up 时右下短暂显示 "+N"。样式照 Hud：1px 硬边、无框、无发光。
class_name SegmentBanner
extends CanvasLayer

const AMBER := Color(0.93, 0.72, 0.30, 1.0)
const TEXT := Color(0.90, 0.91, 0.87, 1.0)
const DIM := Color(0.58, 0.60, 0.56, 1.0)
const SEG_TIME := 3.0
const PREP_HINT := "FIND SUPPLIES   -   E TO OPEN"
const HOLD_HINT := "HOLD POSITION"

static func ensure(level: Node) -> Node:
	if level == null or not level.is_inside_tree():
		return null
	var found: Node = level.get_node_or_null(^"SegmentBanner")
	if found != null:
		return found
	var banner: SegmentBanner = SegmentBanner.new()
	banner.name = "SegmentBanner"
	level.add_child(banner)
	return banner

var _seg: Label
var _seg_left: float = 0.0
var _countdown: Label
var _hint: Label
var _pickup: Label
var _pickup_left: float = 0.0
var _timed_kind: int = -1

func _ready() -> void:
	layer = 2
	_seg = _label(Vector2(0.0, 44.0), "", 12, AMBER)
	_seg.size = Vector2(480.0, 14.0)
	_seg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_seg)
	_countdown = _label(Vector2(0.0, 60.0), "", 10, TEXT)
	_countdown.size = Vector2(480.0, 12.0)
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_countdown)
	_hint = _label(Vector2(0.0, 72.0), "", 8, DIM)
	_hint.size = Vector2(480.0, 10.0)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_hint)
	_pickup = _label(Vector2(392.0, 60.0), "", 10, AMBER)
	_pickup.size = Vector2(76.0, 12.0)
	_pickup.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_pickup)
	EventBus.wave_segment_changed.connect(_on_segment)
	EventBus.segment_countdown.connect(_on_countdown)
	EventBus.supply_picked_up.connect(_on_pickup)

func _exit_tree() -> void:
	var pairs := [
		[&"wave_segment_changed", _on_segment],
		[&"segment_countdown", _on_countdown],
		[&"supply_picked_up", _on_pickup],
	]
	for pair: Array in pairs:
		var sig: StringName = pair[0]
		if EventBus.is_connected(sig, pair[1]):
			EventBus.disconnect(sig, pair[1])

func _process(delta: float) -> void:
	if _seg_left > 0.0:
		_seg_left = maxf(_seg_left - delta, 0.0)
		if _seg_left <= 0.0:
			_seg.text = ""
	if _pickup_left > 0.0:
		_pickup_left = maxf(_pickup_left - delta, 0.0)
		if _pickup_left <= 0.0:
			_pickup.text = ""

func _on_segment(_wave_index: int, kind: int, label: String) -> void:
	_seg.text = label
	_seg_left = SEG_TIME
	_timed_kind = kind if (kind == WaveConfig.Kind.PREP or kind == WaveConfig.Kind.HOLD) else -1
	if _timed_kind < 0:
		_countdown.text = ""
		_hint.text = ""

func _on_countdown(seconds_left: float) -> void:
	if _timed_kind < 0:
		return
	var s: int = int(ceil(seconds_left))
	_countdown.text = "%d:%02d" % [s / 60, s % 60]
	_hint.text = PREP_HINT if _timed_kind == WaveConfig.Kind.PREP else HOLD_HINT

func _on_pickup(_kind: int, amount: int) -> void:
	_pickup.text = "+%d" % amount
	_pickup_left = 1.4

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