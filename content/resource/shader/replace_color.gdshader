shader_type canvas_item;

// ---- 颜色替换 ----
// 默认值与 Config.gd  SPRITESHEET_TARGET / SPRITESHEET_TEAM_COLORS 保持一致
// 全部运行时调用点都会显式 set_shader_parameter 覆盖，此处仅作编辑器预览兜底
uniform vec3 target_color_1 : source_color = vec3(0.1216, 0.2196, 0.9373);
uniform vec3 target_color_2 : source_color = vec3(1.0, 0.7490, 0.6863);
// ★ 魂火状态标记像素：spritesheet 里人工涂的 #e7281c（源色）。
//   技能可用时显示色由调用方设为魂火橙，并在橙色与黑色之间做呼吸闪烁；不可用时设成纯黑。
uniform vec3 target_color_3 : source_color = vec3(0.9059, 0.1569, 0.1098); // #e7281c
uniform vec3 assign_color_3 : source_color = vec3(0.9059, 0.1569, 0.1098);
uniform bool soulfire_pulse = false;
uniform float soulfire_pulse_speed : hint_range(0.1, 8.0) = 2.0; // 周期约 3.1 秒，慢速呼吸
// ★ v8.x：魂火呼吸的 HDR 提亮增益。只在呼吸的顶端把颜色推亮到越过 bloom 阈值，
//   中段保持原魂火橙不变 —— 配合 post_bloom.gdshader 的「亮度 0.66 + 饱和度 0.45」双阈值：
//   白色墓碑/石墙/白砖饱和度≈0 不会误触，只有被推亮的魂火橙（sat≈0.64）才泛光。
//   增益不能太大：gain 太大（例如 1.4）会把红/绿通道一起顶到 1，颜色变成近白 (1,1,0.64)，
//   bloom 跟着变成白光 —— 所以取 0.35，峰值 ≈ (1.0, 0.66, 0.36)，仍然是鲜亮的魂火橙。
uniform float soulfire_hdr_gain : hint_range(0.0, 2.0) = 0.35;
uniform vec3 assign_color_1 : source_color = vec3(0.0549, 0.2235, 0.6549); // 我方主色 #0e39a7
uniform vec3 assign_color_2 : source_color = vec3(0.9137, 0.8118, 0.8196); // 我方副色 #e9cfd1（高亮偏白）
uniform float tolerance : hint_range(0.0, 0.5) = 0.05;

// ---- 受击效果 ----
uniform vec2 hit_offset_amount = vec2(0.0);
uniform float hit_duration = 0.15;
uniform float hit_elapsed = 0.0;
uniform vec3 hit_flash_color = vec3(1.0, 1.0, 1.0);
uniform bool hit_enable_flash = false;

// ---- 描边 ----
uniform bool  outline_enabled = false;
uniform vec3  outline_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float outline_width : hint_range(0.0, 8.0) = 1.0;
uniform int   outline_direction = 0;   // 0=外 1=内 2=双向
// ★ 像素对齐描边：用于小像素图标。采样吸附到整数像素中心、4 邻域（不含对角），
//   描边严格 1 texel 且与纹理像素 1:1，避免连续 UV + 对角采样造成参差/凹角填白。
//   默认 false，其他调用点（大精灵）行为完全不变。
uniform bool  outline_pixel_snap = false;


void vertex() {
	if (hit_duration > 0.0 && hit_elapsed < hit_duration) {
		float progress = hit_elapsed / hit_duration;
		float offset_scale = sin(progress * 3.14159);
		VERTEX += hit_offset_amount * offset_scale;
	}
}


void fragment() {
	vec2 tex_size = vec2(textureSize(TEXTURE, 0));
	vec2 texel_size = 1.0 / tex_size;
	// 像素对齐模式下把采样 UV 吸到像素中心，避免落在像素边界被 Nearest 抖动采样。
	vec2 sample_uv = outline_pixel_snap ? (floor(UV * tex_size) + 0.5) * texel_size : UV;
	vec4 tex_color = texture(TEXTURE, sample_uv);
	vec3 pixel_color = tex_color.rgb;
	vec3 final_color = pixel_color;
	float final_alpha = tex_color.a;

	// 魂火标记呼吸：在黑色与 assign_color_3 之间平滑往复，不突变、不刺眼。
	vec3 marker_color = assign_color_3;
	if (soulfire_pulse) {
		float pulse = 0.5 + 0.5 * sin(TIME * soulfire_pulse_speed);
		marker_color = mix(vec3(0.0), assign_color_3, pulse);
		// ★ v8.x：只在呼吸顶端做提亮（pow(pulse,4) 让中段几乎不受影响）。
		//   峰值 ≈ assign_color_3 × 1.35 ≈ (1.0, 0.66, 0.36) → 亮度 0.71、饱和度 0.64，
		//   正好越过 post_bloom 的「亮度 0.66 + 饱和度 0.45」双阈值，且保持橙色不发白。
		marker_color *= 1.0 + soulfire_hdr_gain * pow(pulse, 4.0);
	}

	// ---- 颜色替换（半透明边缘也替换；黑色不命中源色容差，天然保留）----
	if (final_alpha > 0.05) {
		if (distance(pixel_color, target_color_1) < tolerance) {
			final_color = assign_color_1;
		} else if (distance(pixel_color, target_color_2) < tolerance) {
			final_color = assign_color_2;
		} else if (distance(pixel_color, target_color_3) < tolerance) {
			final_color = marker_color;
		}
	}

	// ---- 描边 ----
	if (outline_enabled && outline_width > 0.0) {
		int w = int(ceil(outline_width));
		bool is_opaque = final_alpha > 0.5;

		if (outline_pixel_snap) {
			// 像素对齐：整数像素坐标 + 4 邻域（上下左右），采样点恒在像素中心
			ivec2 ip = ivec2(floor(UV * tex_size));
			int tw = int(tex_size.x);
			int th = int(tex_size.y);
			// 外描边：透明像素若 4 邻域命中本体，画描边色
			if (!is_opaque && (outline_direction == 0 || outline_direction == 2)) {
				bool near = false;
				for (int i = 1; i <= w && !near; i++) {
					if (ip.x + i < tw && texture(TEXTURE, (vec2(ip + ivec2(i, 0)) + 0.5) * texel_size).a > 0.5) near = true;
					if (!near && ip.x - i >= 0 && texture(TEXTURE, (vec2(ip + ivec2(-i, 0)) + 0.5) * texel_size).a > 0.5) near = true;
					if (!near && ip.y + i < th && texture(TEXTURE, (vec2(ip + ivec2(0, i)) + 0.5) * texel_size).a > 0.5) near = true;
					if (!near && ip.y - i >= 0 && texture(TEXTURE, (vec2(ip + ivec2(0, -i)) + 0.5) * texel_size).a > 0.5) near = true;
				}
				if (near) { final_color = outline_color; final_alpha = 1.0; }
			}
			// 内描边：本体像素若 4 邻域含透明，画描边色
			if (is_opaque && (outline_direction == 1 || outline_direction == 2)) {
				bool near_t = false;
				for (int i = 1; i <= w && !near_t; i++) {
					if (ip.x + i >= tw) near_t = true;
					else if (texture(TEXTURE, (vec2(ip + ivec2(i, 0)) + 0.5) * texel_size).a <= 0.5) near_t = true;
					if (!near_t && ip.x - i < 0) near_t = true;
					else if (!near_t && texture(TEXTURE, (vec2(ip + ivec2(-i, 0)) + 0.5) * texel_size).a <= 0.5) near_t = true;
					if (!near_t && ip.y + i >= th) near_t = true;
					else if (!near_t && texture(TEXTURE, (vec2(ip + ivec2(0, i)) + 0.5) * texel_size).a <= 0.5) near_t = true;
					if (!near_t && ip.y - i < 0) near_t = true;
					else if (!near_t && texture(TEXTURE, (vec2(ip + ivec2(0, -i)) + 0.5) * texel_size).a <= 0.5) near_t = true;
				}
				if (near_t) final_color = outline_color;
			}
		} else {
			// 原连续 UV + 8 邻域描边（大精灵保持原行为，不改动）
			if (!is_opaque && (outline_direction == 0 || outline_direction == 2)) {
				bool near_opaque = false;
				for (int i = 1; i <= w; i++) {
					for (int j = 0; j < 8; j++) {
						vec2 d;
						if      (j == 0) d = vec2( 1.0,  0.0);
						else if (j == 1) d = vec2(-1.0,  0.0);
						else if (j == 2) d = vec2( 0.0,  1.0);
						else if (j == 3) d = vec2( 0.0, -1.0);
						else if (j == 4) d = vec2( 0.7071,  0.7071);
						else if (j == 5) d = vec2(-0.7071,  0.7071);
						else if (j == 6) d = vec2( 0.7071, -0.7071);
						else             d = vec2(-0.7071, -0.7071);
						vec2 check_uv = UV + d * float(i) * texel_size;
						if (texture(TEXTURE, check_uv).a > 0.5) { near_opaque = true; break; }
					}
					if (near_opaque) break;
				}
				if (near_opaque) { final_color = outline_color; final_alpha = 1.0; }
			}
			if (is_opaque && (outline_direction == 1 || outline_direction == 2)) {
				bool near_transparent = false;
				for (int i = 1; i <= w; i++) {
					for (int j = 0; j < 8; j++) {
						vec2 d;
						if      (j == 0) d = vec2( 1.0,  0.0);
						else if (j == 1) d = vec2(-1.0,  0.0);
						else if (j == 2) d = vec2( 0.0,  1.0);
						else if (j == 3) d = vec2( 0.0, -1.0);
						else if (j == 4) d = vec2( 0.7071,  0.7071);
						else if (j == 5) d = vec2(-0.7071,  0.7071);
						else if (j == 6) d = vec2( 0.7071, -0.7071);
						else             d = vec2(-0.7071, -0.7071);
						vec2 check_uv = UV + d * float(i) * texel_size;
						if (texture(TEXTURE, check_uv).a <= 0.5) { near_transparent = true; break; }
					}
					if (near_transparent) break;
				}
				if (near_transparent) final_color = outline_color;
			}
		}
	}

	// ---- 受击闪光（最后做，覆盖前面所有）----
	if (hit_enable_flash && hit_elapsed < hit_duration) {
		final_color = hit_flash_color;
	}

	COLOR.rgb = final_color;
	COLOR.a = final_alpha;
}
