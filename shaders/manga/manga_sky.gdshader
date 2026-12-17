shader_type sky;
// Cielo grabado: papel en el horizonte, líneas que engordan hacia arriba y nubes de contorno.
// Sin TIME a propósito: quieto, y el radiance se calcula una sola vez.

uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform float line_count : hint_range(40.0, 300.0) = 130.0;  // líneas del horizonte al cenit
uniform float top_tone : hint_range(0.0, 1.0) = 0.80;        // grosor arriba: 1 = negro
uniform float tone_begin : hint_range(0.0, 1.0) = 0.05;      // altura donde aparecen las líneas
uniform float tone_end : hint_range(0.0, 1.5) = 0.58;
uniform float line_wave : hint_range(0.0, 6.0) = 2.2;        // la mano: cuánto ondulan
uniform float cloud_scale = 0.36;
uniform float cloud_level : hint_range(0.0, 1.0) = 0.58;     // más alto, menos nubes
uniform float contour_px : hint_range(0.0, 6.0) = 2.3;
uniform float cloud_shade : hint_range(0.0, 1.0) = 0.65;
uniform vec2 sun_side = vec2(-0.75, 0.66);                   // de dónde viene la luz, en el plano

float engraved(float lines, float tone) { // 1 = tinta
	float aa = clamp(fwidth(lines) * 1.5, 0.02, 0.8);
	float d = abs(fract(lines) - 0.5) * 2.0;
	return (1.0 - smoothstep(tone - aa, tone + aa, d)) * smoothstep(0.02, 0.12, tone);
}

void sky() {
	COLOR = vec3(1.0);
	if (!AT_CUBEMAP_PASS) {
		float e = asin(clamp(EYEDIR.y, -1.0, 1.0)) / (PI * 0.5);
		// Capa de nubes plana, vista en perspectiva
		vec2 p = EYEDIR.xz / (max(EYEDIR.y, 0.0) + 0.22) * cloud_scale;
		float n = textureLod(cloud_tex, p, 0.0).r;
		float lit = textureLod(cloud_tex, p + sun_side * 0.012, 0.0).r;

		float lines = e * line_count + (n - 0.5) * line_wave;
		float ink = engraved(lines, smoothstep(tone_begin, tone_end, e) * top_tone);

		float body = smoothstep(cloud_level, cloud_level + max(fwidth(n), 0.002), n);
		float under = smoothstep(0.0, 0.06, lit - n); // del lado opuesto a la luz
		float slanted = (e + dot(EYEDIR.xz, vec2(0.35, 0.22))) * line_count;
		float cloud = engraved(slanted, under * cloud_shade * smoothstep(0.02, 0.14, e));
		ink = mix(ink, cloud, body);

		float away = abs(n - cloud_level) / max(fwidth(n), 0.0005);
		// Hacia el horizonte los trazos adelgazan hasta desaparecer, no se ponen grises
		float near = smoothstep(0.02, 0.14, e);
		float width = contour_px * mix(0.5, 1.4, under) * near;
		ink = max(ink, (1.0 - smoothstep(width * 0.5, width * 0.5 + 1.0, away)) * smoothstep(0.1, 0.5, width));
		COLOR = vec3(1.0 - ink);
	}
}
