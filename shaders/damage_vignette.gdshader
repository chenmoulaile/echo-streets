// =============================================================================
// damage_vignette.gdshader
// =============================================================================
// shader_type : canvas_item（全屏 HUD 层）
//
// 适用节点
//   - 铺满全屏的 ColorRect（material / material_override），由 HudWidgets 创建。
//   - 必须在 HUD CanvasLayer 内、且在所有读数之下（先 add_child）。
//
// 为什么不用整屏红色 alpha 闪烁（旧做法）
//   整屏红会把画面压成一层粉雾，准星周围的丧尸全部看不清 —— 玩家被咬的瞬间
//   恰恰最需要视野。改为只压四角：中心留空，边缘按距离吃进红色。
//
// uniform 说明与推荐值
//   intensity   暗角强度 0~1。0 = 完全透明（节点应同时 visible=false）。
//               受击峰值 0.75，低血常驻 0.28~0.42 呼吸。
//   tint        血色。推荐 (0.42, 0.03, 0.03) —— 0.62 在白石地面上叠出来是粉雾
//               （2026-12-05 截帧实证），压深才读成血。
//   inner       开始变红的归一化半径。推荐 0.30（中心 30% 恒定透明）。
//   steps       alpha 量化级数。推荐 10 —— 硬边台阶才像像素风，渐变会发糊。
// =============================================================================
shader_type canvas_item;
render_mode unshaded;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.42, 0.03, 0.03, 1.0);
uniform float inner : hint_range(0.0, 1.0) = 0.30;
uniform float steps : hint_range(2.0, 32.0) = 10.0;

void fragment() {
	vec2 c = UV - vec2(0.5);
	// 归一化到"角 = 1.0"，横向更重：宽屏下左右两侧先红，上下后红
	float d = sqrt(c.x * c.x * 2.0 + c.y * c.y * 1.2) / 1.0;
	float k = smoothstep(inner, 0.98, d);
	float a = clamp(k * intensity, 0.0, 1.0);
	a = floor(a * steps + 0.5) / steps;
	COLOR = vec4(tint.rgb, a);
}
