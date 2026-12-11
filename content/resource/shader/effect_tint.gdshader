shader_type canvas_item;

// ============================================================
//  攻击/受击特效染色（v8.x）
//  用途：按攻击者「激活流派」给序列帧特效换色；无流派时调用方不挂本材质，保留原黄色。
//  做法：以像素最大通道作明度，用 tint_color 重新着色 —— 黄/白像素取满明度，
//        暗部保留层次，因此原图是黄色也不会被 modulate 乘成黑色。
// ============================================================

uniform vec4 tint_color : source_color = vec4(1.0, 0.88, 0.30, 1.0);
uniform float tint_strength : hint_range(0.0, 1.0) = 1.0;
// 白色高光核心保留原色（避免中心糊成纯色块）
uniform bool preserve_white_core = true;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);

	// 明度取最大通道：黄(1,1,0) / 白(1,1,1) → 1.0，边缘暗部 → 低值
	float lum = max(tex.r, max(tex.g, tex.b));
	vec3 tinted = tint_color.rgb * lum;

	if (preserve_white_core) {
		float white = clamp((min(tex.r, min(tex.g, tex.b)) - 0.75) / 0.25, 0.0, 1.0);
		tinted = mix(tinted, tex.rgb, white);
	}

	COLOR = vec4(mix(tex.rgb, tinted, tint_strength), tex.a);
}
