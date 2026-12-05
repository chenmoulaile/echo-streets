// =============================================================================
// pixelzombie_postprocess.gdshader
// =============================================================================
// shader_type : canvas_item（全屏后期处理）
//
// 适用节点
//   - 挂在铺满全屏的 ColorRect 上（anchors 全 0/1，mouse_filter = IGNORE），
//     位于绘制 3D 场景之上的 CanvasLayer，hint_screen_texture 才能读到 3D 画面。
//   - 项目用 stretch mode=viewport + integer，逻辑分辨率 480x270，
//     pixel_size 保持 1.0，像素颗粒由低分辨率 + 整数倍放大提供。
//
// 调色管线（自上而下）
//   1. 像素块对齐采样（硬边像素颗粒）+ 可选桶形曲率 / 水平色差
//   2. exposure 曝光 → saturation 饱和度 → split-tone 分离色调（暗部冷 / 亮部暖）
//   3. contrast 线性对比 + curve S 曲线 + lift 黑位 + brightness 亮度
//   4. **亮度量化**（不是逐通道量化）：只把亮度压成 palette_levels 级，
//      色度走 YCbCr 独立量化到 chroma_levels 级。
//      为什么必须这样：逐通道 floor() 会让 R/G/B 在平滑渐变上落在不同台阶，
//      天花/地面出现粉绿相间的彩虹色带（2026-12-05 截帧实证）。
//   5. 可选 4x4 Bayer 有序抖动（只作用在亮度台阶上）
//   6. CRT 硬扫描线 + 暗角
//
// uniform 说明与推荐值
//   pixel_size            像素块边长（屏幕像素）。本项目恒为 1.0。
//   palette_levels        亮度色阶数。推荐 24~32；12 会把明暗压成硬边色块。
//   chroma_levels         色度色阶数。推荐 8~12；0 = 不量化色度。
//   dither_strength       亮度抖动强度，1.0 = 刚好覆盖一个台阶。推荐 0.35。
//   exposure              曝光乘数。室内白墙章推荐 0.78~0.88。
//   saturation            饱和度。推荐 1.0~1.15。
//   contrast              线性对比（绕 0.5）。推荐 1.10~1.20。
//   curve                 S 曲线混合量（0~1）。推荐 0.25~0.45，压暗部提亮部。
//   brightness            亮度乘数。推荐 1.0。
//   lift                  黑位抬升。推荐 0.0（负值压暗部）。
//   shadow_tint           暗部色调（乘色）。默认偏冷。
//   highlight_tint        亮部色调（乘色）。默认偏暖。
//   enable_crt            CRT 总开关。
//   curvature             桶形曲率（0 关闭；>0.15 影响瞄准）。
//   chromatic_aberration  水平色差偏移（低分像素）。
//   scanline_strength     扫描线强度。推荐 0.04~0.06。
//   scanline_height       扫描线周期（低分像素行）。
//   vignette_strength     暗角强度。推荐 0.22~0.32。
// =============================================================================
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;

uniform float pixel_size : hint_range(1.0, 16.0) = 1.0;
uniform float palette_levels : hint_range(2.0, 64.0) = 24.0;
uniform float chroma_levels : hint_range(0.0, 32.0) = 16.0;
uniform float dither_strength : hint_range(0.0, 2.0) = 0.35;
uniform float exposure : hint_range(0.2, 2.0) = 1.0;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
uniform float contrast : hint_range(0.0, 2.0) = 1.1;
uniform float curve : hint_range(0.0, 1.0) = 0.3;
uniform float brightness : hint_range(0.0, 2.0) = 1.0;
uniform float lift : hint_range(-0.5, 0.5) = 0.0;
uniform vec3 shadow_tint : source_color = vec3(0.93, 0.99, 1.07);
uniform vec3 highlight_tint : source_color = vec3(1.05, 1.0, 0.94);
uniform bool enable_crt = true;
uniform float curvature : hint_range(0.0, 0.5) = 0.0;
uniform float chromatic_aberration : hint_range(0.0, 8.0) = 0.35;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.05;
uniform float scanline_height : hint_range(1.0, 8.0) = 1.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.26;

const vec3 LUMA = vec3(0.299, 0.587, 0.114);

// 2x2 Bayer 基元，返回 M2[x][y]/4，取值 {0, 0.25, 0.5, 0.75}
float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

// 4x4 Bayer 递推：M4 = 4*M2[低两位] + M2[高两位]，归一到 0..1
float bayer4(vec2 p) {
	p = mod(floor(p), 4.0);
	return bayer2(p) + bayer2(floor(p * 0.5)) * 0.25;
}

// 桶形曲率：边缘向外扩张采样坐标 -> 画面向内收缩，留出 CRT 黑边
vec2 apply_curvature(vec2 uv, float amount) {
	vec2 c = uv * 2.0 - 1.0;
	c *= 1.0 + amount * dot(c, c) * 0.5;
	return c * 0.5 + 0.5;
}

// 主体逻辑放在辅助函数里：Godot 4 禁止在 fragment() 内使用 return。
vec4 shade_post(vec2 frag_pixel, vec2 screen_pixel) {
	vec2 block_index = floor(frag_pixel / pixel_size);
	vec2 block_center = (block_index + 0.5) * pixel_size;
	vec2 block_uv = block_center * screen_pixel;

	vec2 uv = block_uv;
	if (enable_crt && curvature > 0.0) {
		uv = apply_curvature(uv, curvature);
		if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
			return vec4(0.0, 0.0, 0.0, 1.0);
		}
	}

	// 色差：R/B 通道沿水平方向反向偏移，偏移量以低分像素计
	vec3 col;
	if (enable_crt && chromatic_aberration > 0.0) {
		vec2 ca = vec2(chromatic_aberration * pixel_size * screen_pixel.x, 0.0);
		col.r = texture(screen_texture, clamp(uv + ca, vec2(0.0), vec2(1.0))).r;
		col.g = texture(screen_texture, uv).g;
		col.b = texture(screen_texture, clamp(uv - ca, vec2(0.0), vec2(1.0))).b;
	} else {
		col = texture(screen_texture, uv).rgb;
	}

	// 曝光 + 饱和度
	col *= exposure;
	float luma = dot(col, LUMA);
	col = mix(vec3(luma), col, saturation);

	// 分离色调：暗部偏冷、亮部偏暖，把"平白"的大堂拉开冷暖层次
	float tone_mix = smoothstep(0.08, 0.85, luma);
	col *= mix(shadow_tint, highlight_tint, tone_mix);

	// 明暗：线性对比 + S 曲线 + 黑位 + 亮度
	col = (col - 0.5) * contrast + 0.5 + lift;
	col = clamp(col, 0.0, 1.0);
	vec3 s_curve = col * col * (3.0 - 2.0 * col);
	col = mix(col, s_curve, curve);
	col *= brightness;

	// 亮度量化（色相不变）+ 色度独立量化（YCbCr）
	float dither = (bayer4(block_index) - 0.5) * dither_strength;
	float l2 = clamp(dot(col, LUMA), 0.0, 1.0);
	float lq = floor(l2 * palette_levels + dither + 0.5) / palette_levels;
	col *= lq / max(l2, 0.0001);
	if (chroma_levels > 0.5) {
		// 色度量化**必须也抖动**：暗色（暗红血迹、暗绿军装）的色度幅度本来就小于
		// 一个台阶，直接取整会被压成纯灰 —— 2026-12-05 血雾渲染成黑块的根因。
		// 抖动后暗色变成"红/灰像素交替"，平均色正确，也正好是像素风的抖动质感。
		float cd = (bayer4(block_index + vec2(2.0, 1.0)) - 0.5);
		float y = dot(col, LUMA);
		float cb = (col.b - y) * 0.564;
		float cr = (col.r - y) * 0.713;
		cb = floor(cb * chroma_levels + cd + 0.5) / chroma_levels;
		cr = floor(cr * chroma_levels + cd + 0.5) / chroma_levels;
		col = vec3(y + 1.403 * cr, y - 0.344 * cb - 0.714 * cr, y + 1.773 * cb);
	}

	// 硬扫描线：按低分像素行交替压暗，与像素块严格对齐
	if (enable_crt && scanline_strength > 0.0) {
		float row = floor(frag_pixel.y / (pixel_size * max(scanline_height, 1.0)));
		col *= 1.0 - scanline_strength * mod(row, 2.0);
	}

	// 暗角
	if (vignette_strength > 0.0) {
		vec2 vc = block_uv - 0.5;
		float vig = 1.0 - dot(vc, vc) * vignette_strength * 1.6;
		col *= clamp(vig, 0.0, 1.0);
	}

	return vec4(clamp(col, 0.0, 1.0), 1.0);
}

void fragment() {
	COLOR = shade_post(FRAGCOORD.xy, SCREEN_PIXEL_SIZE);
}
