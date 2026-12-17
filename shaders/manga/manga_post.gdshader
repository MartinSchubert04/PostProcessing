shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
// Post del modo manga: línea de tinta, corte blanco entre planos, sangrado y papel.
// La imagen sale de acá siempre como mezcla de una tinta y un papel: nunca hay color.

#include "res://shaders/ink/outline.gdshaderinc"

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform vec3 paper_color : source_color = vec3(0.955);
uniform vec3 ink_color : source_color = vec3(0.035);
uniform float line_px : hint_range(0.5, 6.0) = 2.2;
uniform float line_strength : hint_range(0.0, 1.0) = 1.0;
uniform float gap_px : hint_range(0.0, 8.0) = 3.0;       // corte blanco alrededor de lo que está adelante
uniform float gap_depth : hint_range(0.1, 5.0) = 1.2;    // metros de salto para que haya corte
uniform float gap_range = 14.0;                          // solo alrededor de cosas más cercanas que esto
uniform float bleed : hint_range(0.0, 1.0) = 0.35;       // la tinta se corre un poco hacia el papel
uniform float cut_low : hint_range(0.0, 1.0) = 0.30;     // de acá para abajo, tinta plena
uniform float cut_high : hint_range(0.0, 1.0) = 0.85;    // de acá para arriba, papel limpio
uniform float fiber : hint_range(0.0, 0.2) = 0.03;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float luma(vec3 c) { // perceptual, 0..1
	return pow(clamp(dot(c, vec3(0.2126, 0.7152, 0.0722)), 0.0, 1.0), 0.4545);
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	vec2 uv = SCREEN_UV;

	// Fibra quieta en pantalla: dos direcciones de hebra
	vec2 p = FRAGCOORD.xy;
	float grain = value_noise(p * vec2(0.09, 0.6)) * 0.5 + value_noise(p.yx * vec2(0.07, 0.5) + 37.0) * 0.5 - 0.5;

	float tone = luma(texture(screen_texture, uv).rgb);
	float around = 0.25 * (luma(texture(screen_texture, uv + px * vec2(0.9, 0.4)).rgb)
			+ luma(texture(screen_texture, uv + px * vec2(-0.4, 0.9)).rgb)
			+ luma(texture(screen_texture, uv + px * vec2(-0.9, -0.4)).rgb)
			+ luma(texture(screen_texture, uv + px * vec2(0.4, -0.9)).rgb));
	tone = mix(tone, min(tone, around), bleed);
	float paper = smoothstep(cut_low, cut_high, tone + grain * 0.08);

	// Corte blanco: lo de atrás no toca a lo de adelante, así se lee negro sobre negro
	float z = scene_depth(uv, INV_PROJECTION_MATRIX);
	vec2 g = px * gap_px * 0.7071;
	float front = min(min(scene_depth(uv + g, INV_PROJECTION_MATRIX), scene_depth(uv - g, INV_PROJECTION_MATRIX)),
			min(scene_depth(uv + vec2(g.x, -g.y), INV_PROJECTION_MATRIX), scene_depth(uv + vec2(-g.x, g.y), INV_PROJECTION_MATRIX)));
	float gap = step(0.01, gap_px) * smoothstep(gap_depth, gap_depth * 1.3, z - front);
	gap *= 1.0 - smoothstep(gap_range * 0.8, gap_range, front);
	paper = max(paper, gap);

	float line = ink_outline_world(uv, VIEWPORT_SIZE, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, line_px, TIME);
	paper *= 1.0 - clamp(line, 0.0, 1.0) * line_strength;

	ALBEDO = mix(ink_color, paper_color * (1.0 + grain * fiber * 2.0), pow(paper, 2.2));
}
