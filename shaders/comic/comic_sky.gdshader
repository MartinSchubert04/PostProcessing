shader_type sky;
// Cielo de cómic: franjas planas unidas con puntos, nubes recortadas en tinta y sol. Sin escenografía.
// Todo en grados y quieto: nada depende de TIME.

#include "res://shaders/comic/comic_air.gdshaderinc"

group_uniforms franjas;
uniform vec3 band_0 : source_color = vec3(0.984, 0.941, 0.769);
uniform vec3 band_1 : source_color = vec3(0.953, 0.875, 0.627);
uniform vec3 band_2 : source_color = vec3(0.749, 0.878, 0.800);
uniform vec3 band_3 : source_color = vec3(0.486, 0.769, 0.800);
uniform vec3 band_4 : source_color = vec3(0.243, 0.576, 0.722);
uniform vec4 band_edges = vec4(7.0, 14.0, 24.0, 38.0);
uniform float dots_height : hint_range(0.0, 10.0) = 4.5; // grados de puntos bajo cada borde; 0 = corte limpio

group_uniforms nubes;
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.984, 0.922);
uniform vec3 cloud_shade : source_color = vec3(0.741, 0.804, 0.871);
uniform float cloud_ink : hint_range(0.0, 1.0) = 0.85;
uniform float cloud_amount : hint_range(0.0, 1.0) = 0.7;

group_uniforms sol;
uniform vec3 sun_color : source_color = vec3(1.0, 0.973, 0.860);
uniform float sun_size : hint_range(0.0, 15.0) = 5.0;

float hash(float n) {
	return fract(sin(n * 12.9898 + 4.137) * 43758.5453);
}

// Racimo de círculos con base plana. x = distancia al borde, y = ídem corrida hacia la luz (da la sombra)
vec2 cloud(vec2 p, float id, float size) {
	vec2 d = vec2(1e3);
	p.x *= 0.62; // elipses anchas: nube de paisaje, no de dibujito
	for (int i = 0; i < 6; i++) {
		float t = (float(i) - 2.5) / 2.5;
		float r = size * mix(0.36, 0.17, t * t) * mix(0.60, 1.30, hash(id * 7.0 + float(i)));
		vec2 center = vec2(t * size * 0.72, r * 0.40);
		vec2 q = p - center;
		d = min(d, vec2(length(q), length(q + vec2(0.10, 0.17) * size)) - r);
	}
	float bottom = 0.12 * sin(p.x * 1.3 + id) - p.y;
	return vec2(max(d.x, bottom), d.y);
}

void sky() {
	float az = degrees(atan(EYEDIR.x + 1e-6, -EYEDIR.z));
	float el = degrees(asin(clamp(EYEDIR.y, -1.0, 1.0)));
	float aa = max(fwidth(el), 0.02);

	// Puntos pegados al cielo: 410 por vuelta, así cierran sin costura
	vec2 grid = vec2(az + el, az - el) * 410.0 / 360.0;
	float spot = length(fract(grid) - 0.5);

	float wave = el + 1.1 * sin(radians(az * 3.0)) + 0.6 * sin(radians(az * 7.0 + 40.0));
	vec3 bands[4] = { band_1, band_2, band_3, band_4 };
	vec3 col = band_0;
	for (int i = 0; i < 4; i++) {
		float grow = clamp((wave - band_edges[i] + dots_height) / max(dots_height, 0.01), 0.0, 1.0);
		float fill = smoothstep(-aa, aa, wave - band_edges[i]);
		float dots = smoothstep(-aa, aa, grow * 0.72 - spot) * step(0.001, grow);
		col = mix(col, bands[i], max(fill, dots));
	}

	float to_sun = degrees(acos(clamp(dot(EYEDIR, LIGHT0_DIRECTION), -1.0, 1.0)));
	if (LIGHT0_ENABLED) {
		float halo = smoothstep(-aa, aa, (1.0 - (to_sun - sun_size) / 6.0) * 0.5 - spot) * step(to_sun, sun_size + 6.0);
		col = mix(col, sun_color, max(halo * 0.7, (1.0 - smoothstep(-aa, aa, to_sun - sun_size))));
	}

	if (el > 5.0 && el < 48.0) {
		for (int i = 0; i < 2; i++) {
			float layer = float(i);
			float cells = 9.0 - layer * 2.0;
			float x = (az / 360.0 + 0.5) * cells + layer * 0.37;
			float id = mod(floor(x), cells) + layer * 31.0;
			if (hash(id + 3.0) > cloud_amount) {
				continue;
			}
			float size = mix(6.0, 9.5, hash(id + 9.0)) * (1.0 + layer * 0.35);
			float base = mix(10.0, 15.0, hash(id + 17.0)) + layer * 11.0;
			vec2 p = vec2((fract(x) - 0.5) * 360.0 / cells - (hash(id + 23.0) - 0.5) * 8.0, el - base);
			vec2 d = cloud(p, id, size);
			// Sombra del lado bajo, con una orla de puntos
			float inner = -d.y;
			float shade = max(smoothstep(-aa, aa, inner - 1.1), smoothstep(-aa, aa, clamp(inner / 1.1, 0.0, 1.0) * 0.6 - spot));
			col = mix(col, mix(cloud_lit, cloud_shade, shade), (1.0 - smoothstep(-aa, aa, d.x)));
			// Pluma: más gruesa en la base que arriba
			float pen = mix(0.20, 0.08, clamp(p.y / size * 3.0, 0.0, 1.0));
			col = mix(col, INK_COLOR, (1.0 - smoothstep(-aa, aa, abs(d.x) - pen)) * cloud_ink);
		}
	}

	// El aire del piso lejano sube en puntos hasta la primera franja: en el horizonte ya es AIR_COLOR pleno
	float rise = 1.0 - clamp(el / max(min(dots_height, 3.0), 0.01), 0.0, 1.0);
	float ground = smoothstep(-aa, aa, rise * 0.82 - spot) * step(0.001, rise);
	COLOR = el < 0.0 ? AIR_COLOR : mix(col, AIR_COLOR, ground);
}
