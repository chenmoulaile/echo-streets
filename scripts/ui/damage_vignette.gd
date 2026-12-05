## 受击 / 低血暗角：只压画面四角，中心留空。
## class_name: DamageVignette
## 挂载节点类型: ColorRect（由 HudWidgets 创建，铺满全屏，位于所有读数之下）
##
## 为什么不用整屏红闪（旧做法）：整屏红把画面压成一层粉雾，准星周围的丧尸全部
##   看不清 —— 被咬的瞬间恰恰最需要视野。改为边缘吃红，中心 30% 恒定透明。
##
## 强度口径：受击余辉（0.75 峰值，1.8/s 衰减）与低血呼吸（0.28~0.42）取大值。
##   低血常驻呼吸让"快死了"不依赖玩家去盯血条。
class_name DamageVignette
extends ColorRect

const SHADER := preload("res://shaders/damage_vignette.gdshader")
const HIT_PEAK := 0.75
const HIT_DECAY := 1.8
const LOW_THRESHOLD := 0.35
const LOW_BASE := 0.28
const LOW_SWING := 0.14
const PULSE_RATE := 1.6

var _mat: ShaderMaterial
var _hit: float = 0.0
var _ratio: float = 1.0
var _pulse: float = 0.0

func _ready() -> void:
	name = "DamageVignette"
	# 同 HudWidgets：只设锚点会留下负 offset，尺寸恒 0 → 暗角不渲染。
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 血色只认 shader 的 tint uniform（fragment 直接输出 tint.rgb，不读 ColorRect.color）。
	# 0.62 在白石地面上叠出来是粉雾（2026-12-05 截帧实证），0.42 才读成血。
	color = Color(0.42, 0.03, 0.03, 1.0)
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter(&"tint", color)
	material = _mat
	visible = false

## 受击：立刻打到峰值再衰减。重复受击覆盖而不是叠加 —— 叠加会在群殴里糊成全红。
func flash() -> void:
	_hit = 1.0

func set_health_ratio(ratio: float) -> void:
	_ratio = ratio

func current_intensity() -> float:
	return float(_mat.get_shader_parameter(&"intensity")) if _mat != null else 0.0

func _process(delta: float) -> void:
	if _hit > 0.0:
		_hit = maxf(_hit - delta * HIT_DECAY, 0.0)
	var low: float = 0.0
	if _ratio < LOW_THRESHOLD:
		_pulse = fmod(_pulse + delta * PULSE_RATE, 1.0)
		low = (LOW_BASE + LOW_SWING * sin(_pulse * TAU)) * (1.0 - _ratio / LOW_THRESHOLD)
	var intensity: float = maxf(_hit * HIT_PEAK, low)
	visible = intensity > 0.01
	if _mat != null:
		_mat.set_shader_parameter(&"intensity", intensity)
