shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// Golpe entintado: estallido de púas, líneas de velocidad y salpicadura. Cinco dibujos distintos, sin interpolar.
// Se dibuja después del post: los bordes se suavizan acá, con distancias. Colores por defecto: manga.

instance uniform float frame = 0.0; // 0..4, lo avanza arcane_burst.gd
instance uniform float seed = 0.0;
uniform vec3 ink_color : source_color = vec3(0.0);
uniform vec3 paper_color : source_color = vec3(1.0); // filo alrededor de la tinta, para que se lea sobre negro
uniform vec3 fill_color : source_color = vec3(1.0);  // de afuera hacia adentro: relleno, medio, núcleo
uniform vec3 mid_color : source_color = vec3(1.0);
uniform vec3 core_color : source_color = vec3(0.0);
uniform float contour : hint_range(0.5, 2.0) = 1.0;      // grosor del contorno
uniform float halo : hint_range(0.0, 0.04) = 0.012;
uniform float inner_lines : hint_range(0.0, 1.0) = 0.8;  // rayas dentro del relleno
uniform float splatter : hint_range(0.0, 1.5) = 1.0;

// Un valor por cuadro: golpe seco, estalla, máximo, se vacía, restos
const float TIP[5] = { 0.56, 0.90, 0.96, 0.93, 0.0 };
const float SHORT_TIP[5] = { 0.32, 0.48, 0.54, 0.50, 0.0 };
const float VALLEY[5] = { 0.17, 0.32, 0.38, 0.40, 0.0 };
const float CONTOUR[5] = { 0.50, 0.24, 0.18, 0.15, 0.0 };
const float CORE[5] = { 0.0, 0.42, 0.30, 0.0, 0.0 };
const float RAY_START[5] = { 0.30, 0.46, 0.52, 0.60, 0.70 };
const float RAY_WIDTH[5] = { 0.018, 0.030, 0.026, 0.018, 0.011 };
const float RAY_COUNT[5] = { 0.45, 0.85, 0.80, 0.60, 0.45 };
const float DROP_R[5] = { 0.42, 0.66, 0.78, 0.86, 0.90 };
const float DROP_SIZE[5] = { 0.026, 0.048, 0.046, 0.038, 0.026 };

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

vec2 polar(float cell, float n, float r) {
	float a = (cell / n - 0.5) * TAU;
	return vec2(cos(a), sin(a)) * r;
}

float cell_of(vec2 p, float n) {
	float x = abs(p.x) < 1e-5 ? 1e-5 : p.x; // atan(0, 0) no está definido
	return (atan(p.y, x) / TAU + 0.5) * n;
}

// Estrella irregular de lados rectos. Distancia al borde, > 0 adentro.
float star(vec2 p, float n, float key, float valley, float short_tip, float tip) {
	float a = cell_of(p, n);
	float id = min(floor(a), n - 1.0);
	float h = hash(id + key);
	float tip_at = id + 0.5 + (hash(id + key + 40.0) - 0.5) * 0.6;
	bool first = a < tip_at;
	float border = first ? id : id + 1.0;
	vec2 v = polar(border, n, valley * mix(0.8, 1.2, hash(mod(border, n) + key + 80.0)));
	vec2 e = polar(tip_at, n, mix(short_tip, tip, h * h)) - v;
	float side = (e.x * (p.y - v.y) - e.y * (p.x - v.x)) / length(e);
	return first ? side : -side;
}

// Raya radial que nace gruesa y se afina. x = tinta, y = con filo de papel.
vec2 ray(vec2 p, float n, float key, float from, float to, float width, float amount) {
	float a = cell_of(p, n);
	float id = min(floor(a), n - 1.0);
	float h = hash(id + key + 3.0);
	float start = from + 0.22 * hash(id + key + 11.0);
	float end = mix(start, to, mix(0.45, 1.0, h));
	float r = length(p);
	float t = (r - start) / (end - start);
	if (hash(id + key) > amount || t <= 0.0 || t >= 1.0) {
		return vec2(-1.0);
	}
	float center = id + 0.5 + (hash(id + key + 23.0) - 0.5) * 0.5;
	float lateral = r * abs(sin((a - center) / n * TAU));
	float profile = smoothstep(0.0, 0.18, t) * (1.0 - t);
	float d = width * mix(0.35, 1.0, h) * profile - lateral;
	return vec2(d, d + halo * min(profile * 4.0, 1.0));
}

// Gota con la cola hacia el centro
float drop(vec2 p, float n, float key, float at, float size) {
	float id = min(floor(cell_of(p, n)), n - 1.0);
	if (size <= 0.0 || hash(id + key) > 0.62) {
		return -1.0;
	}
	float h = hash(id + key + 7.0);
	vec2 dir = polar(id + 0.5 + (hash(id + key + 31.0) - 0.5) * 0.4, n, 1.0);
	vec2 q = vec2(dot(p, dir) - min(at * mix(0.72, 1.15, h), 0.92), p.x * dir.y - p.y * dir.x);
	q.x *= q.x < 0.0 ? 0.33 : 1.0;
	return size * mix(0.35, 1.0, hash(id + key + 13.0)) - length(q);
}

vec4 over(vec4 below, vec3 color, float a) { // premultiplicado
	return vec4(color * a, a) + below * (1.0 - a);
}

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float px = max(length(vec2(dFdx(p.x), dFdy(p.x))), 1e-4); // un píxel, en unidades de p
	int f = clamp(int(frame + 0.5), 0, 4);
	float key = floor(seed * 7.0) + float(f) * 131.0;

	vec2 r = ray(p, 37.0, key, RAY_START[f], 0.99, RAY_WIDTH[f], RAY_COUNT[f]);
	float gota = max(drop(p, 13.0, key + 200.0, DROP_R[f], DROP_SIZE[f] * splatter),
			drop(p, 23.0, key + 300.0, DROP_R[f] * 1.05, DROP_SIZE[f] * 0.45 * splatter));
	vec4 c = vec4(0.0);
	c = over(c, paper_color, clamp(max(r.y, gota + halo) / px + 0.5, 0.0, 1.0));
	c = over(c, ink_color, clamp(max(r.x, gota) / px + 0.5, 0.0, 1.0));

	if (f < 4) {
		// El relleno es la misma estrella achicada y corrida: contorno grueso en las puntas y desparejo
		float k = 1.0 + CONTOUR[f] * contour;
		vec2 off = vec2(0.012, -0.018) * contour;
		float body = star(p, 17.0, key, VALLEY[f], SHORT_TIP[f], TIP[f]);
		float fill = star((p + off) * k, 17.0, key, VALLEY[f], SHORT_TIP[f], TIP[f]) / k;
		float mid = star((p + off) * k * 1.42, 17.0, key, VALLEY[f], SHORT_TIP[f], TIP[f]) / (k * 1.42);
		float hole = f == 3 ? star(p, 13.0, key + 57.0, 0.36, 0.42, 0.80) : -1.0;
		float keep = 1.0 - clamp(hole / px + 0.5, 0.0, 1.0);
		float cover = clamp(fill / px + 0.5, 0.0, 1.0);
		vec4 s = vec4(0.0);
		// El filo se estira en las puntas: cortarlo antes del borde del quad
		float rim = min(body + halo, TIP[f] + 0.02 - length(p));
		s = over(s, paper_color, clamp(rim / px + 0.5, 0.0, 1.0));
		s = over(s, ink_color, clamp(body / px + 0.5, 0.0, 1.0));
		s = over(s, fill_color, cover);
		s = over(s, mid_color, clamp(mid / px + 0.5, 0.0, 1.0));
		if (CORE[f] > 0.0) {
			vec2 strokes = ray(p, 41.0, key + 400.0, CORE[f] * 0.62, TIP[f], 0.016, inner_lines);
			s = over(s, ink_color, clamp(strokes.x / px + 0.5, 0.0, 1.0) * cover);
			float core = star(p - off, 11.0, key + 500.0, CORE[f] * 0.42, CORE[f] * 0.65, CORE[f] * 1.25);
			s = over(s, core_color, clamp(core / px + 0.5, 0.0, 1.0));
		}
		c = s * keep + c * (1.0 - s.a * keep);
	}
	ALBEDO = c.rgb / max(c.a, 1e-4);
	ALPHA = c.a;
}
