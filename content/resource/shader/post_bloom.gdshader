shader_type canvas_item;
render_mode unshaded;

// ============================================================
//  post_bloom.gdshader —— 战场屏幕后处理：阈值 bloom（v8.x）
// ============================================================
//  为什么不用 WorldEnvironment 的 glow：
//    本项目渲染器是 gl_compatibility，glow 只支持 Forward+/Mobile，
//    所以 bloom 用 canvas_item 后处理手写：读屏幕纹理，按阈值提取发光像素，
//    邻域采样做模糊，再叠回原图。
//
//  挂载位置：Battlefield.tscn 的 PostEffect(CanvasLayer, layer=1) / Bloom(ColorRect)
//    layer=1 → 只吃到世界层（layer 0：地图/单位/攻击特效），
//    HUD(5)、Info(6)、弹窗(128) 都在它上面，不会被 bloom 糊掉。
//    光标层与伤害跳字层已抬到 layer=2，同样保持锐利。
//
//  阈值口径（重要）：
//    这是 8bit 帧缓冲，没有真正的 HDR（>1 会被钳到 1）。
//    只靠亮度阈值会把地图上的白色墓碑/石墙/白砖也一起点亮（它们亮度≈1.0），
//    所以这里用**亮度 + 饱和度 双阈值**：
//      · lum >= threshold 且 sat >= min_saturation 才算「发光像素」
//      · 白色/灰色物体 sat≈0，直接出局
//      · 单位副色（#e9cfd1）亮度≈0.834 且 sat≈0.11，同样出局
//      · 只有被 replace_color.gdshader 的 soulfire_hdr_gain 推亮的魂火橙才命中
//
//  采样方式（v8.x 修正）：
//    魂火标记在 spritesheet 里只有 1 个像素，用「黄金角螺旋采样」时绝大多数采样点
//    落不到这 1 个像素上 → 光晕变成稀疏散点、时有时无。
//    所以改成**逻辑像素网格卷积**：按 1 个逻辑像素为步长遍历半径内的每个像素，
//    1px 的标记必然被采样点命中，光晕是连续平滑的锥形衰减。
//    半径 radius 单位是逻辑像素（400x240 视口下的像素），默认 4 → 约 49 次采样。
//
//  颜色口径（v8.x）：
//    光晕颜色 = 命中像素色 × tint × intensity，tint 设成更深的橙 (1.0, 0.62, 0.30) 压住绿/蓝通道。
//    合成方式不是直接相加，而是：
//      1) 按 glow 的最大通道整体归一（保持色相，不逐通道钳）→ 能量再大也只是橙色变亮，不会变白；
//      2) screen 混合 base + glow*(1-base) → 魂火标记本体这种已经很亮的底图只吃到少量叠加，
//         不会变成白点；四周的暗背景则完整吃到橙色光晕。
// ============================================================

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;

// 总开关：关掉时原样输出，方便对比/排查
uniform bool enabled = true;

// 亮度阈值：低于它不参与 bloom（魂火峰值亮度≈0.713，故取 0.66 只让呼吸顶端命中）
uniform float threshold : hint_range(0.0, 1.0) = 0.66;
// 饱和度阈值：低于它的像素（白/灰物体）不参与 bloom，即使亮度拉满
uniform float min_saturation : hint_range(0.0, 1.0) = 0.45;
// 饱和度软化带
uniform float sat_softness : hint_range(0.001, 0.5) = 0.12;
// 阈值软化带：threshold → threshold+softness 之间平滑过渡，避免硬边
uniform float softness : hint_range(0.001, 0.5) = 0.05;
// 泛光强度（半径缩小后能量更集中，强度相应调低以保持同样的亮度观感）
uniform float intensity : hint_range(0.0, 32.0) = 10.0;
// 泛光半径：单位是**逻辑像素**（400x240 视口下的像素），不是屏幕比例也不是帧缓冲像素
uniform int radius : hint_range(1, 12) = 4;
// 1 个逻辑像素在 UV 空间的大小（由 PostBloomGlow 脚本按视口尺寸写入，默认 400x240）
uniform vec2 pixel_step = vec2(0.0025, 0.0041666667);
// 泛光染色：乘到命中像素色上，用来把光晕压向魂火橙（避免三通道一起顶满发白）
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);

const int MAX_RADIUS = 12;
const vec3 LUM = vec3(0.2126, 0.7152, 0.0722);


void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 base = texture(screen_texture, uv).rgb;
	vec3 bloom = vec3(0.0);

	// 注意：Godot 的 shader 里 fragment 内不能用 return，这里用 if 包住整段
	if (enabled && intensity > 0.0 && radius > 0) {
		int r = clamp(radius, 1, MAX_RADIUS);
		int r2 = r * r;
		float fr = float(r);
		float soft = max(softness, 0.001);
		float sat_soft = max(sat_softness, 0.001);

		vec3 acc = vec3(0.0);
		float total_w = 0.0;
		for (int gy = -r; gy <= r; gy++) {
			for (int gx = -r; gx <= r; gx++) {
				int d2 = gx * gx + gy * gy;
				if (d2 > r2) {
					continue;
				}
				vec3 s = texture(screen_texture, uv + vec2(float(gx), float(gy)) * pixel_step).rgb;
				float lum = dot(s, LUM);
				// 饱和度 = (max-min)/max：白/灰物体 ≈0，魂火橙 ≈0.64
				float mx = max(s.r, max(s.g, s.b));
				float mn = min(s.r, min(s.g, s.b));
				float sat = (mx > 0.0001) ? (mx - mn) / mx : 0.0;
				// 双阈值：够亮 且 够艳，才算发光像素（白色墓碑/石墙/白砖靠 sat 出局）
				float w = smoothstep(threshold, threshold + soft, lum)
					* smoothstep(min_saturation, min_saturation + sat_soft, sat);
				// 锥形衰减：越靠外权重越低 → 光晕向外自然淡出
				float falloff = 1.0 - sqrt(float(d2)) / fr;
				acc += s * w * falloff;
				total_w += falloff;
			}
		}
		// 归一用「全部采样点的衰减权重和」，不是命中数：命中数归一会变成硬圆盘；
		// 总权重归一是标准卷积，光晕随距离连续衰减。
		bloom = acc / max(total_w, 0.0001);
	}

	// 光晕合成：先算发光量，再按「最大通道」整体归一（保持色相，不逐通道钳 → 不会把橙色顶成白色），
	// 最后用 screen 混合叠回底图：底图越亮叠加越少，所以魂火标记本体不会被糊成白点，
	// 而四周的暗背景能完整吃到橙色光晕。
	vec3 glow = bloom * tint * intensity;
	float gmax = max(glow.r, max(glow.g, glow.b));
	glow = glow / max(gmax, 1.0);
	COLOR = vec4(base + glow * (1.0 - base), 1.0);
}
