shader_type sky;
// Cielo pintado: atardecer y nubes a pinceladas. Sin escenografía, eso es cosa del mundo elegido.

#include "res://shaders/arcane/arcane_air.gdshaderinc"

uniform sampler2D brush_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 top_color : source_color = vec3(0.045, 0.075, 0.17);
uniform vec3 mid_color : source_color = vec3(0.10, 0.27, 0.36);
uniform vec3 cloud_dark : source_color = vec3(0.13, 0.12, 0.26);
uniform vec3 cloud_lit : source_color = vec3(0.86, 0.40, 0.42);
global uniform float arcane_paint;

void sky() {
	float az = atan(EYEDIR.x, -EYEDIR.z) / TAU;
	float el = asin(clamp(EYEDIR.y, -1.0, 1.0)) / (PI * 0.5);
	vec2 uv = vec2(az, el * 0.25);

	vec4 brush = textureLod(brush_tex, uv * vec2(6.0, 8.0), 0.0);
	vec2 c = uv + (brush.rg * 2.0 - 1.0) * 0.0625 / vec2(6.0, 8.0) * arcane_paint;
	float jitter = (brush.b - 0.5) * arcane_paint;
	float e = max(c.y * 4.0 + jitter * 0.05, 0.0);

	float sun = sunset_amount(c.x * TAU);

	vec3 col = mix(HORIZON_COLOR, mid_color, smoothstep(0.0, 0.22, e));
	col = mix(col, top_color, smoothstep(0.16, 0.75, e));
	col = mix(col, SUNSET_COLOR, sun * (1.0 - smoothstep(0.0, 0.30, e)) * 0.85);

	// Nubes en bandas, iluminadas por abajo
	float n = textureLod(cloud_tex, c * vec2(2.0, 5.0), 0.0).r;
	float n_below = textureLod(cloud_tex, (c - vec2(0.0, 0.006)) * vec2(2.0, 5.0), 0.0).r;
	float cloud = smoothstep(0.50, 0.66, n + jitter * 0.10) * smoothstep(0.02, 0.14, e);
	float under = clamp((n - n_below) * 9.0 + 0.35 + jitter * 0.3, 0.0, 1.0);
	vec3 cloud_col = mix(cloud_dark, mix(mid_color * 1.5, cloud_lit, sun * 0.8 + 0.2), under * (1.0 - smoothstep(0.15, 0.6, e)));
	col = mix(col, cloud_col, cloud * 0.85);

	// El horizonte arranca del color del aire, igual que la niebla de las superficies
	vec3 haze = air_color(az * TAU);
	col = mix(haze, col, smoothstep(0.0, 0.10, e));
	COLOR = el < 0.0 ? haze : col;
}
