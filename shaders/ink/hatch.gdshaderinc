// Trama cruzada a plumín. La textura sale de tools/make_hatch.py.
//
// Un "umbral" es la oscuridad (0 luz .. 1 negro) desde la que un texel lleva tinta.
// x = primera dirección, y = cruzada, z = tercera (solo lo más oscuro).
// El umbral crece HATCH_SLOPE por paso (= hatch_pitch_px) al alejarse del eje del trazo: la línea engorda
// al oscurecer y, como esa pendiente es conocida, hatch_ink saca un borde de 1 px sin derivadas.

uniform sampler2D hatch_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float hatch_pitch_px : hint_range(3.0, 24.0) = 7.0; // separación entre líneas en pantalla
uniform float hatch_ground_scale : hint_range(0.4, 1.0) = 0.65; // el piso va más fino que hatch_pitch_px: se ve rasante y cerca
uniform float hatch_edge : hint_range(0.25, 3.0) = 1.0;     // ancho del borde en px: menos = tinta más dura
uniform float hatch_solid : hint_range(0.5, 2.0) = 2.0;     // oscuridad desde la que es negro pleno (> 1.15 = nunca)
uniform float hatch_graze : hint_range(8.0, 200.0) = 60.0;  // cuán rasante (largo/ancho del píxel) antes de aplanar la trama
uniform float hatch_far_tone : hint_range(0.0, 1.2) = 0.62; // ya aplanada: de acá para arriba negro, si no papel
uniform float hatch_boil : hint_range(0.0, 3.0) = 0.0;      // redibujado, en px. 0 = quieto
uniform float hatch_boil_fps : hint_range(1.0, 24.0) = 6.0;
global uniform float hatch_strength;                        // 0..1, desde Ajustes

// Repetidas en tools/make_hatch.py
const float HATCH_STEPS = 64.0;  // pasos por lado de la textura
const float HATCH_STRIPS = 32.0; // filas de trazos en el canal A, de 2 pasos de alto
const float HATCH_SLOPE = 1.7;
const float HATCH_RANGE = 1.25;

float _hatch_frame() {
	return mod(floor(TIME * hatch_boil_fps), 61.0) * 2.4;
}

uint _hatch_hash(uint h) {
	h = (h ^ (h >> 16u)) * 0x45d9f3bu;
	h = (h ^ (h >> 16u)) * 0x45d9f3bu;
	return h ^ (h >> 16u);
}

// Una familia de líneas con separación constante en pantalla aunque el piso se vea rasante.
// Las filas viven en el mundo a distancias potencia de 2: al alejarse, las impares se afinan hasta
// desaparecer y las pares quedan donde estaban, así que no hay fundidos grises ni saltos.
float _hatch_rows(vec2 p, vec2 dx, vec2 dy, float area, vec2 dir, float pitch, float first, uint salt) {
	vec2 nor = vec2(-dir.y, dir.x);
	float across = max(length(vec2(dot(dx, nor), dot(dy, nor))), 1e-6); // metros por px, cruzando la línea
	float along = max(area / across, 1e-6);                             // y a lo largo

	float level = log2(across * pitch);
	float f = fract(level);
	float cell = exp2(floor(level));
	float odd = exp2(1.0 - f) - 1.0; // peso de las filas impares, 1 a 0
	float x = dot(p, nor) / cell;
	float row = 2.0 * floor(x * 0.5 + 0.5);
	float vanish = 0.0;
	if (abs(x - row) > 1.0 - 0.5 * odd) {
		row = 2.0 * floor(x * 0.5) + 1.0;
		vanish = (1.0 - odd) * 0.9;
	}

	// La posición en metros identifica a la fila en todos los niveles. Por int: evita el -0.0
	uint h = _hatch_hash(floatBitsToUint(float(int(row)) * cell) ^ salt);
	vec4 rnd = vec4((uvec4(h) >> uvec4(0u, 8u, 16u, 24u)) & uvec4(255u)) / 255.0;

	// A lo largo cada fila cambia de escala en un lugar distinto, y lo tapa levantando la pluma
	float run = log2(along * pitch) + rnd.y;
	float g = fract(run);
	float lift = 1.0 - smoothstep(0.0, 0.07, min(g, 1.0 - g));
	float u = dot(p, dir) / (exp2(floor(run) - rnd.y) * 2.0) + rnd.z * HATCH_STEPS;

	float v = (x - row) * exp2(-f) + (rnd.x - 0.5) * 0.3;
	v += hatch_boil / pitch * 0.6 * sin(u * 0.5 + rnd.x * 6.3 + _hatch_frame());
	// Con el tope en 0.42 el hueco entre líneas se cierra de golpe antes de medir menos de 1 px (titilaría)
	float strip = floor(rnd.w * (HATCH_STRIPS - 0.01)) + 0.5 + clamp(v, -0.42, 0.42) * 0.5;
	// Lod fijo: la escala ya es constante, y con mips se mezclarían las tiras vecinas
	float t = textureLod(hatch_tex, vec2(u / HATCH_STEPS, strip / HATCH_STRIPS), 0.0).a * HATCH_RANGE;
	return first + min(0.15 * rnd.x + t + vanish + lift, 0.9);
}

// 0 = la dirección se ve horizontal en pantalla, 1 = vertical
float _hatch_steepness(vec2 dir, vec2 dx, vec2 dy) {
	vec2 s = vec2(dir.x * dy.y - dir.y * dy.x, dir.y * dx.x - dir.x * dx.y);
	return s.y * s.y / max(dot(s, s), 1e-20);
}

// Pegada al mundo, con tamaño constante en pantalla. Llamar en fragment() (usa derivadas). 3 muestras.
vec3 hatch_thresholds_world(vec3 world_pos, vec3 world_normal) {
	// Derivadas en 3D antes de proyectar: no se rompen donde cambia el plano
	vec3 wx = dFdx(world_pos);
	vec3 wy = dFdy(world_pos);
	vec3 n = abs(world_normal);
	vec2 p, dx, dy, turn; // turn: cada plano se raya en otra dirección
	float pitch = hatch_pitch_px;
	float second = 0.43;
	float third = 0.67;
	if (n.y > max(n.x, n.z)) {
		p = world_pos.xz; dx = wx.xz; dy = wy.xz; turn = vec2(0.9397, 0.3420);
		// El piso se cruza antes: con una sola dirección la sombra proyectada parece una escalera
		pitch *= hatch_ground_scale;
		second = 0.30;
		third = 0.52;
	} else if (n.x > n.z) {
		p = world_pos.zy; dx = wx.zy; dy = wy.zy; turn = vec2(1.0, 0.0);
	} else {
		p = world_pos.xy; dx = wx.xy; dy = wy.xy; turn = vec2(0.9563, -0.2924);
	}
	float area = max(abs(dx.x * dy.y - dx.y * dy.x), 1e-12);
	mat2 rot = mat2(turn, vec2(-turn.y, turn.x));
	float stretch = (dot(dx, dx) + dot(dy, dy)) / area;
	vec2 dir_a = rot * vec2(0.6157, 0.7880);
	vec2 dir_b = rot * vec2(-0.6018, 0.7986);
	// En planos rasantes entra primero la dirección que se ve más acostada: las que van
	// al punto de fuga, solas, parecen líneas de velocidad
	float swap = smoothstep(2.01, 2.3, stretch)
			* smoothstep(-0.25, 0.25, _hatch_steepness(dir_a, dx, dy) - _hatch_steepness(dir_b, dx, dy));
	vec3 t = vec3(
			_hatch_rows(p, dx, dy, area, dir_a, pitch, mix(0.17, second, swap), 0x1b873593u),
			_hatch_rows(p, dx, dy, area, dir_b, pitch, mix(second, 0.17, swap), 0x7ed55d16u),
			_hatch_rows(p, dx, dy, area, rot * vec2(0.9976, 0.0698), pitch, third, 0x3c6ef372u));
	// Contra el horizonte las filas cambian de nivel a cada píxel: pasar a mancha plana, sin gris
	return mix(t, vec3(hatch_far_tone), smoothstep(hatch_graze * 0.5, hatch_graze, stretch));
}

// Posición en píxeles del origen del objeto: ancla para que la trama lo siga.
vec2 hatch_anchor(vec3 node_position_world, mat4 view, mat4 projection, vec2 viewport_size) {
	vec4 clip = projection * view * vec4(node_position_world, 1.0);
	vec2 ndc = clip.xy / max(clip.w, 0.001);
	return vec2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5) * viewport_size;
}

// En pantalla, anclada al objeto: dirección pareja aunque la malla se deforme (personajes). 1 muestra.
vec3 hatch_thresholds_screen(vec2 frag_px, vec2 anchor_px) {
	vec2 p = (frag_px - anchor_px) / hatch_pitch_px;
	p += hatch_boil / hatch_pitch_px * sin(p.yx * vec2(0.45, 0.6) + _hatch_frame() * vec2(1.0, 1.7));
	return textureLod(hatch_tex, p / HATCH_STEPS, 0.0).rgb * HATCH_RANGE;
}

// 0 = papel, 1 = tinta. Sin derivadas: se puede llamar en light().
float hatch_ink(vec3 thresholds, float darkness) {
	float d = darkness * mix(0.6, 1.15, hatch_strength);
	float aa = min(0.5 * HATCH_SLOPE / hatch_pitch_px * hatch_edge, 0.15);
	vec3 ink = smoothstep(thresholds - aa, thresholds + aa, vec3(d));
	return max(max(ink.x, max(ink.y, ink.z)), smoothstep(hatch_solid - 0.02, hatch_solid + 0.02, d));
}
