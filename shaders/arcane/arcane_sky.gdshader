shader_type sky;
// Cielo pintado con dos ciudades en el horizonte: la de arriba dorada, la de abajo verde.

#include "res://shaders/arcane/arcane_air.gdshaderinc"

uniform sampler2D brush_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 top_color : source_color = vec3(0.045, 0.075, 0.17);
uniform vec3 mid_color : source_color = vec3(0.10, 0.27, 0.36);
uniform vec3 cloud_dark : source_color = vec3(0.13, 0.12, 0.26);
uniform vec3 cloud_lit : source_color = vec3(0.86, 0.40, 0.42);
uniform vec3 window_warm : source_color = vec3(1.0, 0.72, 0.32);
uniform vec3 window_cold : source_color = vec3(0.25, 0.95, 0.75);
global uniform float arcane_paint;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// x = cubre, y = altura relativa dentro del edificio, z = id
vec3 skyline(float az, float el, float cells, float base, float tall, float seed) {
	float x = az * cells;
	float id = floor(x);
	float f = fract(x) - 0.5;
	float h = base + tall * pow(hash(vec2(id, seed)), 2.2);
	float half_w = mix(0.28, 0.52, hash(vec2(id, seed + 3.0)));
	float kind = hash(vec2(id, seed + 7.0));
	float y = el / h;
	// Remates: aguja, escalonado o cúpula
	float w = half_w;
	if (kind > 0.66) {
		w *= y > 0.6 ? max(0.0, (1.0 - y) / 0.4) * 0.6 : 1.0;
	} else if (kind > 0.33) {
		w *= y > 0.85 ? 0.3 : (y > 0.6 ? 0.65 : 1.0);
	} else {
		w *= y > 0.75 ? sqrt(max(0.0, 1.0 - pow((y - 0.75) / 0.25, 2.0))) : 1.0;
	}
	float cover = step(abs(f), w) * step(y, 1.0);
	// Cordón bajo continuo, para que no queden huecos hasta el piso
	cover = max(cover, step(el, base * 0.55));
	return vec3(cover, clamp(y, 0.0, 1.0), id);
}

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

	// Tres planos de ciudad; cuanto más lejos, más del color del aire
	vec3 haze = air_color(az * TAU);
	if (el > -0.02 && el < 0.36) {
		for (int i = 0; i < 3; i++) {
			float fi = float(i);
			float cells = floor(mix(150.0, 64.0, fi * 0.5));
			vec3 s = skyline(az + fi * 0.13, max(el, 0.0), cells, 0.05 - fi * 0.008, 0.20 - fi * 0.05, 11.0 * fi + 2.0);
			if (s.x > 0.5) {
				vec3 b = mix(haze, top_color * 0.7, 0.35 + fi * 0.22);
				b *= 1.0 + jitter * 0.25;
				b = mix(b, haze, (1.0 - smoothstep(0.0, 0.06, el)) * 0.75); // niebla al pie
				vec2 g = vec2(az * cells * 9.0 + fi, el * 210.0);
				vec2 gf = abs(fract(g) - 0.5);
				float on = step(0.80, hash(floor(g) + fi * 31.0)) * step(gf.x, 0.24) * step(gf.y, 0.30);
				on *= step(0.012, el) * step(s.y, 0.94);
				vec3 win = mix(window_cold, window_warm, step(0.45, hash(vec2(s.z, fi))));
				col = mix(b, win * 1.35, on * (0.35 + 0.3 * fi));
			}
		}
	}
	COLOR = el < 0.0 ? haze : col;
}
