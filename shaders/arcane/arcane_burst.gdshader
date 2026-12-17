shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// Chispazo de golpe "dibujado a mano": un dibujo distinto por cuadro, sin interpolar.

instance uniform float frame = 0.0;  // 0..5, lo avanza arcane_burst.gd
instance uniform float seed = 0.0;
uniform vec3 core_color : source_color = vec3(1.0, 0.96, 0.82);
uniform vec3 mid_color : source_color = vec3(1.0, 0.55, 0.16);
uniform vec3 edge_color : source_color = vec3(0.92, 0.12, 0.42);

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float k = frame / 5.0;
	float r = length(p);
	float a = (atan(p.y, p.x) / TAU + 0.5) * 17.0;
	float id = floor(a);
	float f = abs(fract(a) - 0.5) * 2.0;
	float h = hash(id + seed * 13.0 + frame * 5.0);
	// Cada púa: ancha en el centro y en punta afuera; el centro se vacía al final
	float reach = mix(0.35, 1.0, h * h) * mix(0.55, 1.0, min(k * 3.0, 1.0));
	float hollow = smoothstep(0.25, 1.0, k) * 0.85 * reach;
	float spike = (1.0 - r / reach) - f * 0.55;
	float shape = step(0.0, spike) * step(hollow, r);
	// Gotas sueltas que salen disparadas
	float drop_r = mix(0.35, 0.98, k) * (0.7 + 0.3 * hash(id + seed));
	float drop = step(length(vec2((r - drop_r) * 7.0, f * 1.3)), 0.55 * (1.0 - k * 0.6)) * step(0.45, hash(id * 3.0 + seed));
	ALBEDO = (spike > 0.42 && k < 0.7 ? core_color * 2.2 : (spike > 0.16 ? mid_color * 1.6 : edge_color * 1.2));
	ALPHA = max(shape, drop) * step(k, 0.999);
}
