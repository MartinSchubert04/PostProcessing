shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
// Post del modo Arcane: Kuwahara orientado + línea de borde + lienzo.
// Corre antes de la lluvia (render_priority -128), igual que post_processing.gdshader.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D brush_tex : filter_linear_mipmap, repeat_enable;
uniform float stroke_px : hint_range(0.5, 3.0) = 1.25; // separación entre muestras
uniform vec3 ink_color : source_color = vec3(0.07, 0.04, 0.12);
uniform float ink_strength : hint_range(0.0, 1.0) = 0.55;
uniform float canvas_strength : hint_range(0.0, 0.3) = 0.07;
uniform float vignette : hint_range(0.0, 1.0) = 0.42;
global uniform float arcane_paint;

const int R = 3; // muestras por lado de cada cuadrante: 4 * (R+1)^2 = 64

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float linear_depth(vec2 uv, mat4 inv_proj) {
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, texture(depth_texture, uv).r, 1.0);
	return -v.z / v.w;
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	vec2 uv = SCREEN_UV;
	vec3 color = texture(screen_texture, uv).rgb;

	if (arcane_paint > 0.01) {
		// Gradiente local: los cuadrantes se giran para seguir el borde, como una pincelada
		vec2 d = px * 1.5;
		float l = luma(texture(screen_texture, uv - vec2(d.x, 0.0)).rgb);
		float r = luma(texture(screen_texture, uv + vec2(d.x, 0.0)).rgb);
		float u = luma(texture(screen_texture, uv - vec2(0.0, d.y)).rgb);
		float b = luma(texture(screen_texture, uv + vec2(0.0, d.y)).rgb);
		vec2 grad = vec2(r - l, b - u);
		vec2 along = length(grad) > 0.004 ? normalize(vec2(-grad.y, grad.x)) : vec2(0.8, 0.6);
		float step_px = stroke_px * mix(0.6, 1.0, arcane_paint);
		vec2 ax = along * px * step_px * 1.5;              // más largo a lo largo del borde
		vec2 ay = vec2(-along.y, along.x) * px * step_px * 0.8;

		float best = 1e9;
		vec3 painted = color;
		for (int q = 0; q < 4; q++) {
			vec2 s = vec2(q % 2 == 0 ? -1.0 : 1.0, q < 2 ? -1.0 : 1.0);
			vec3 mean = vec3(0.0);
			vec3 sq = vec3(0.0);
			for (int j = 0; j <= R; j++) {
				for (int i = 0; i <= R; i++) {
					vec2 o = vec2(float(i), float(j)) * s;
					// el cielo y el glow son HDR: acotar para que no manden en la varianza
					vec3 c = min(textureLod(screen_texture, uv + ax * o.x + ay * o.y, 0.0).rgb, vec3(4.0));
					mean += c;
					sq += c * c;
				}
			}
			mean /= float((R + 1) * (R + 1));
			vec3 v = abs(sq / float((R + 1) * (R + 1)) - mean * mean);
			float variance = v.r + v.g + v.b;
			if (variance < best) {
				best = variance;
				painted = mean;
			}
		}
		color = mix(color, painted, smoothstep(0.0, 0.35, arcane_paint));
	}

	// Línea de borde por profundidad: solo siluetas y solo cerca
	float z = linear_depth(uv, INV_PROJECTION_MATRIX);
	float zl = linear_depth(uv - vec2(px.x * 1.5, 0.0), INV_PROJECTION_MATRIX);
	float zr = linear_depth(uv + vec2(px.x * 1.5, 0.0), INV_PROJECTION_MATRIX);
	float zu = linear_depth(uv - vec2(0.0, px.y * 1.5), INV_PROJECTION_MATRIX);
	float zd = linear_depth(uv + vec2(0.0, px.y * 1.5), INV_PROJECTION_MATRIX);
	// Segunda derivada: un plano en perspectiva da 0, una silueta no
	float curve = max(abs(zl + zr - 2.0 * z), abs(zu + zd - 2.0 * z));
	float ink = smoothstep(0.05, 0.14, curve / max(min(z, min(min(zl, zr), min(zu, zd))), 0.1));
	vec4 canvas = texture(brush_tex, uv * VIEWPORT_SIZE / 900.0);
	ink *= (1.0 - smoothstep(12.0, 34.0, min(z, min(zl, zr)))) * ink_strength * (0.45 + 0.75 * canvas.a);
	color = mix(color, ink_color * (0.3 + luma(color)), ink);

	// Lienzo quieto en pantalla, muy sutil, y viñeta fría
	color *= 1.0 + (canvas.a - 0.55) * canvas_strength * 2.0 * arcane_paint;
	vec2 q = uv - 0.5;
	float vig = smoothstep(0.25, 0.85, length(q * vec2(1.1, 1.0)) * 1.15);
	color *= mix(vec3(1.0), vec3(0.28, 0.30, 0.45), vig * vignette * 1.6);
	ALBEDO = color;
}
