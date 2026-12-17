shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
// Post del modo Cómic: línea de tinta + impresión (registro corrido, puntos a lo lejos, papel).
// Corre antes de la lluvia (render_priority -128), igual que arcane_post.gdshader.

#include "res://shaders/comic/comic_air.gdshaderinc"
#include "res://shaders/ink/outline.gdshaderinc"

group_uniforms impresion;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform float line_px : hint_range(0.0, 6.0) = 2.6;
uniform float line_opacity : hint_range(0.0, 1.0) = 0.96;
uniform float far_line : hint_range(0.0, 1.0) = 0.35;          // valor de la línea lejana respecto del aire
uniform float registration_px : hint_range(0.0, 3.0) = 1.0;      // cuánto se corre la plancha cian
uniform float registration_amount : hint_range(0.0, 1.0) = 0.5;
uniform float dots_amount : hint_range(0.0, 0.5) = 0.14;         // Ben-Day en los medios tonos lejanos
uniform float dots_pitch_px : hint_range(3.0, 16.0) = 6.0;
uniform vec2 dots_range = vec2(24.0, 38.0);                      // metros: donde la trama se va, entran los puntos
uniform float grain : hint_range(0.0, 0.2) = 0.035;
uniform vec3 paper_tint : source_color = vec3(1.0, 0.993, 0.976);

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float luma(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 color = clamp(texture(screen_texture, SCREEN_UV).rgb, vec3(0.0), vec3(1.0));
	float light = luma(color);

	// Una plancha corrida, solo entre color y color: si tocara la tinta ensuciaría toda la trama
	vec3 moved = clamp(texture(screen_texture, SCREEN_UV + registration_px / VIEWPORT_SIZE).rgb, vec3(0.0), vec3(1.0));
	float clean = smoothstep(0.03, 0.10, min(light, luma(moved)));
	color.r = mix(color.r, moved.r, registration_amount * clean);

	float z = scene_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	float tone = sqrt(light);
	float mids = smoothstep(0.25, 0.40, tone) * (1.0 - smoothstep(0.75, 0.90, tone));
	mids *= smoothstep(dots_range.x, dots_range.y, z) * step(z, 500.0);
	vec2 grid = mat2(vec2(0.9659, 0.2588), vec2(-0.2588, 0.9659)) * FRAGCOORD.xy / dots_pitch_px;
	float dot_mask = 1.0 - smoothstep(0.24, 0.40, length(fract(grid) - 0.5));
	color *= 1.0 - dots_amount * mids * dot_mask;

	float ink = ink_outline_world(SCREEN_UV, VIEWPORT_SIZE, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, line_px, TIME);
	// De lejos la línea toma el color del aire, como una línea de color en imprenta
	vec3 line_color = mix(INK_COLOR, AIR_COLOR * far_line, smoothstep(18.0, 45.0, z));
	color = mix(color, line_color, ink * line_opacity);

	// Papel: fibra quieta en pantalla, más visible en el blanco que en la tinta
	float fiber = hash(floor(FRAGCOORD.xy * 0.5)) * 0.6 + hash(floor(FRAGCOORD.xy * vec2(0.12, 0.5))) * 0.4 - 0.5;
	ALBEDO = color * paper_tint * (1.0 + fiber * grain);
}
