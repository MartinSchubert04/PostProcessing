// Superficie de cómic. La usan comic_surface (opacos) y comic_foliage (con recorte alfa).
// fragment() elige el color plano; light() lo pinta en tres tonos y le pasa la tinta por encima.
// ALBEDO queda en 1 y el color final sale entero por light(), para que la tinta no herede luz ni tono.

#include "res://shaders/comic/comic_air.gdshaderinc"
#include "res://shaders/surface_inputs.gdshaderinc"
#include "res://shaders/ink/hatch.gdshaderinc"

group_uniforms planos;
uniform float flat_size = 0.28;          // metros: detalle de la foto más chico que esto desaparece
uniform float value_low : hint_range(0.0, 1.0) = 0.255;  // valor (0..1, sRGB) que separa tono oscuro y medio
uniform float value_high : hint_range(0.0, 1.0) = 0.325; // ídem, medio y claro
uniform float tone_contrast : hint_range(0.0, 1.5) = 0.6; // distancia entre esos tres tonos
uniform float saturation : hint_range(0.0, 1.5) = 0.85;
uniform float palette_pull : hint_range(0.0, 1.0) = 0.85; // 0 = color propio, 1 = paleta
uniform float neutral_sat : hint_range(0.0, 0.6) = 0.16; // saturación bajo la que todo va a pal_neutral
uniform float contour_ink : hint_range(0.0, 1.0) = 0.5; // línea entre plano y plano
uniform float normal_amount : hint_range(0.0, 1.5) = 0.5;

group_uniforms paleta;
uniform vec3 pal_neutral : source_color = vec3(0.486, 0.549, 0.659);
uniform vec3 pal_red : source_color = vec3(0.784, 0.220, 0.184);
uniform vec3 pal_wood : source_color = vec3(0.761, 0.478, 0.282);
uniform vec3 pal_ochre : source_color = vec3(0.812, 0.651, 0.404);
uniform vec3 pal_green : source_color = vec3(0.498, 0.651, 0.306);
uniform vec3 pal_blue : source_color = vec3(0.247, 0.471, 0.627);
uniform vec3 pal_violet : source_color = vec3(0.478, 0.333, 0.565);
uniform vec3 paper_light : source_color = vec3(1.0, 0.949, 0.812); // hacia dónde aclaran los tonos altos

group_uniforms luz;
uniform float tone_high : hint_range(0.0, 1.0) = 0.38;    // N·L desde el que hay luz plena
uniform float tone_shadow : hint_range(-0.5, 0.5) = 0.02; // N·L bajo el que hay sombra
uniform float tone_edge : hint_range(0.002, 0.2) = 0.025; // ancho del borde entre tonos
uniform vec3 shadow_tint : source_color = vec3(0.68, 0.72, 0.91); // multiplica al color en sombra
uniform vec3 shadow_color : source_color = vec3(0.290, 0.298, 0.549);
uniform float shadow_flood : hint_range(0.0, 1.0) = 0.28; // cuánto manda shadow_color; levanta lo muy oscuro
uniform vec3 rim_color : source_color = vec3(0.561, 0.890, 0.839);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.0;
uniform float rim_width : hint_range(0.0, 1.0) = 0.33;

uniform float cloud_shadow : hint_range(0.0, 1.0) = 0.0;  // sombras de nube quietas: masas de trama sobre el piso

group_uniforms metal;
uniform float metal_amount : hint_range(0.0, 1.0) = 1.0;
uniform float metal_streak : hint_range(0.0, 1.0) = 0.16; // parte los planos grandes (hojas) en franjas diagonales

group_uniforms tinta;
uniform bool hatch_on_screen = false;    // personajes: trama en pantalla anclada al objeto
uniform float hatch_amount : hint_range(0.0, 1.5) = 0.8;
uniform float hatch_dark : hint_range(0.0, 1.0) = 0.62; // oscuridad de la trama en lo más profundo
uniform float cast_dark : hint_range(0.0, 1.0) = 0.42;  // ídem en sombras proyectadas
uniform float flat_dark : hint_range(0.0, 1.0) = 0.0;   // ídem en los planos oscuros de la paleta, aun a pleno sol
uniform float spot_black : hint_range(0.0, 1.5) = 0.86; // más bajo = más negro pleno
uniform vec2 hatch_fade = vec2(24.0, 40.0);             // metros

group_uniforms aire;
uniform vec4 air_steps = vec4(18.0, 27.0, 37.0, 50.0); // metros donde salta cada plano de aire
group_uniforms;

varying vec3 v_world;
varying vec3 v_world_normal;
varying vec3 v_object;
varying flat vec3 v_anchor;
varying vec3 v_flat;       // color plano
varying vec3 v_threshold;  // umbrales de trama
varying float v_contour;
varying float v_metal;
varying float v_dark;      // 1 en el tono oscuro de la paleta
varying float v_hatch;     // presencia de la trama según distancia

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
// Tono de la foto (0..1) que cae en cada tinta: rojo, madera, ocre, verde, azul, violeta
const float HUES[6] = { 0.986, 0.050, 0.100, 0.161, 0.583, 0.792 };
const vec3 TONE_DARK = vec3(0.50, 0.56, 0.62);

vec2 plane_coords(vec3 p, vec3 normal) {
	vec3 n = abs(normal);
	return n.y > max(n.x, n.z) ? p.xz : (n.x > n.z ? p.zy : p.xy);
}

float hue_of(vec3 c, float top, float chroma) {
	float h = top == c.r ? (c.g - c.b) / chroma : (top == c.g ? (c.b - c.r) / chroma + 2.0 : (c.r - c.g) / chroma + 4.0);
	return fract(h / 6.0);
}

void fragment() {
	vec2 uv = world_mapping ? plane_coords(v_world, v_world_normal) : UV;

	// Lod fijo en metros: las manchas no cambian de forma al acercarse
	float footprint = max(length(dFdx(uv)), length(dFdy(uv)));
	footprint = max(max(footprint, flat_size * (world_mapping ? 1.0 : uv_per_meter)), 1e-6);
	vec2 size = vec2(textureSize(albedo_tex, 0));
	float lod = max(log2(footprint * max(size.x, size.y)), 0.0);
	// Texel suavizado: sin esto el borde de cada mancha sale en rombos
	vec2 texel = max(size / exp2(floor(lod)), vec2(1.0));
	vec2 p = uv * texel + 0.5;
	vec2 f = fract(p);
	p = (floor(p) + f * f * f * (f * (f * 6.0 - 15.0) + 10.0) - 0.5) / texel;

	vec3 base = albedo_color.rgb * textureLod(albedo_tex, p, lod).rgb;
	if (use_vertex_color) {
		base *= COLOR.rgb;
	}
	base = clamp(base, vec3(0.0), vec3(1.0));

	// Tinta de la paleta por tono de color
	vec3 c = pow(base, vec3(1.0 / 2.2));
	float top = max(c.r, max(c.g, c.b));
	float chroma = top - min(c.r, min(c.g, c.b)) + 1e-4;
	float sat = chroma / (top + 1e-4);
	float hue = hue_of(c, top, chroma);
	vec3 pal[6] = { pal_red, pal_wood, pal_ochre, pal_green, pal_blue, pal_violet };
	float d1 = 9.0;
	float d2 = 9.0;
	vec3 c1 = vec3(0.0);
	vec3 c2 = vec3(0.0);
	for (int i = 0; i < 6; i++) {
		float d = abs(fract(hue - HUES[i] + 0.5) - 0.5);
		if (d < d1) {
			d2 = d1;
			c2 = c1;
			d1 = d;
			c1 = pal[i];
		} else if (d < d2) {
			d2 = d;
			c2 = pal[i];
		}
	}
	float hue_w = clamp(fwidth(hue) * 1.5, 0.001, 0.03);
	float sat_w = clamp(fwidth(sat), 0.004, 0.05);
	float colored = smoothstep(neutral_sat - sat_w, neutral_sat + sat_w, sat);
	vec3 ink_flat = mix(c1, c2, 0.5 * (1.0 - smoothstep(0.0, hue_w, d2 - d1)));
	ink_flat = mix(pal_neutral, ink_flat, colored);

	// Tres valores con borde limpio
	float value = pow(dot(base, LUMA), 1.0 / 2.2);
	float value_w = clamp(fwidth(value), 0.002, 0.05);
	float mid = smoothstep(value_low - value_w, value_low + value_w, value);
	float high = smoothstep(value_high - value_w, value_high + value_w, value);
	vec3 flat_color = ink_flat * mix(mix(vec3(1.0), TONE_DARK, tone_contrast), vec3(1.0), mid);
	flat_color = mix(flat_color, mix(ink_flat, paper_light, 0.38 * tone_contrast), high);
	vec3 own = pow(c / max(top, 1e-3), vec3(2.2)) * mix(mix(0.12, 0.35, mid), 0.70, high);
	flat_color = mix(own, flat_color, palette_pull);
	v_flat = max(mix(vec3(dot(flat_color, LUMA)), flat_color, saturation), vec3(0.0));
	v_dark = 1.0 - mid;

	// Línea entre planos, solo donde la foto de verdad cambia
	float edge = min(abs(value - value_low), abs(value - value_high)) / value_w;
	edge = min(edge, mix(9.0, (d2 - d1) / hue_w, step(0.5, colored)));
	float dist = length(VERTEX);
	v_contour = (1.0 - smoothstep(0.4, 1.1, edge)) * smoothstep(0.0012, 0.005, fwidth(value) + fwidth(sat) * 0.3);
	v_contour *= contour_ink * (1.0 - smoothstep(8.0, 20.0, dist));

	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	// La normal también pierde el detalle chico, si no los tonos salen picados
	vec2 grad = vec2(max(footprint * 0.5, 1e-6), 0.0);
	NORMAL_MAP = textureGrad(normal_tex, uv, grad, grad.yx).rgb;
	NORMAL_MAP_DEPTH = normal_strength * normal_amount;
	float metallic = metallic_amount * dot(textureGrad(metallic_tex, uv, grad, grad.yx), metallic_channel);
	v_metal = smoothstep(0.40, 0.60, metallic) * metal_amount;

#ifdef LOOK_FOLIAGE
	bool on_screen = true; // las hojas apuntan a cualquier lado: en mundo la trama sale despedazada
#else
	bool on_screen = hatch_on_screen;
#endif
	if (on_screen) {
		v_threshold = hatch_thresholds_screen(FRAGCOORD.xy, hatch_anchor(v_anchor, VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE));
	} else {
		v_threshold = hatch_thresholds_world(v_world, v_world_normal);
	}
	v_hatch = hatch_amount * (1.0 - smoothstep(hatch_fade.x, hatch_fade.y, dist));

	vec3 etex = texture(emission_tex, UV).rgb;
	EMISSION = (emission_multiply ? emission_color * etex : emission_color + etex) * emission_energy;

	// Aire en planos: cada capa de distancia es un papel, no un degradé
	float far = dist + 0.8 * sin(v_world.x * 0.35 + v_world.z * 0.21);
	vec4 layers = smoothstep(air_steps - 0.15, air_steps + 0.15, vec4(far));
	FOG = vec4(AIR_COLOR, dot(layers, vec4(0.10, 0.15, 0.25, 0.50))); // en lineal, sumar parejo lava todo en la primera capa
#ifdef LOOK_FOLIAGE
	ALPHA = albedo_color.a * texture(albedo_tex, UV).a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
#endif
}

void light() {
	vec3 lc = LIGHT_COLOR / PI;
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		// Luces puntuales (golpes, antorchas): una mancha plana, sin trama
		DIFFUSE_LIGHT += v_flat * lc * smoothstep(0.12, 0.18, ndl * ATTENUATION) * min(ATTENUATION, 1.0);
	} else {
		float att = smoothstep(0.40, 0.60, ATTENUATION);
		float cloud = sin(v_world.x * 0.21 + 1.3 * sin(v_world.z * 0.13)) + sin(v_world.z * 0.27 + 1.1 * sin(v_world.x * 0.17) + 2.0);
		att *= 1.0 - cloud_shadow * smoothstep(1.00, 1.03, cloud + 0.06 * sin(v_world.x * 2.3 + v_world.z * 1.7));
		float lit = smoothstep(tone_shadow - tone_edge, tone_shadow + tone_edge, ndl) * att;
		float high = smoothstep(tone_high - tone_edge, tone_high + tone_edge, ndl) * att;

		vec3 bright = v_flat * lc;
		vec3 shade = mix(v_flat * shadow_tint, shadow_color, shadow_flood);
		vec3 color = mix(mix(shade, mix(shade, bright, 0.62), lit), bright, high);

		// Metal como se colorea una espada: cielo claro arriba, banda oscura en el horizonte, rebote abajo
		vec3 mirror = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		float y = mirror.y + sin(dot(v_object, vec3(4.0, 5.0, 4.0))) * metal_streak;
		float sky = smoothstep(0.23, 0.26, y);
		float core = smoothstep(0.02, 0.05, y) * (1.0 - sky);
		vec3 metal = mix(color * 0.62, mix(color, paper_light, 0.30 * mix(0.4, 1.0, lit)), sky);
		metal = mix(metal, color * 0.36, core);
		vec3 halfway = LIGHT + VIEW;
		float glint = smoothstep(0.955, 0.962, dot(NORMAL, halfway / max(length(halfway), 1e-3))) * lit * v_metal;
		color = mix(color, metal, v_metal);
		color = mix(color, paper_light, glint);

		// Contraluz plano, solo del lado opuesto al sol
		float facing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float away = smoothstep(-0.05, 0.25, dot(NORMAL.xy, -LIGHT.xy / max(length(LIGHT.xy), 1e-3)));
		float rim = smoothstep(1.0 - rim_width - 0.02, 1.0 - rim_width + 0.02, facing) * away * rim_strength;
		color = mix(color, rim_color, rim);

		// Tinta: empieza en el medio tono, cruza en la sombra y cierra en negro en lo más hondo
		float darkness = mix(0.12, hatch_dark, clamp((0.45 - ndl) / 1.25, 0.0, 1.0)) * step(ndl, 0.45);
		darkness = max(max(darkness, (1.0 - att) * cast_dark), v_dark * flat_dark) * v_hatch;
		float ink = hatch_ink(v_threshold, darkness * (1.0 - glint));
		ink = max(ink, smoothstep(spot_black - 0.02, spot_black + 0.02, -ndl + v_dark * 0.12) * min(v_hatch, 1.0));
		ink = max(ink * (1.0 - rim), v_contour);
		DIFFUSE_LIGHT += mix(color, INK_COLOR, ink * 0.94);
	}
}
