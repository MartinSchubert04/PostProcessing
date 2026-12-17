// Superficie entintada. La usan manga_surface (opacos) y manga_foliage (con recorte alfa).
// Todo se resuelve como UNA oscuridad 0..1 por píxel; la trama decide si ahí cae tinta o papel.
// La sombra completa va en EMISSION y light() suma solo el papel que la luz descubre:
// un píxel sin luz queda igual que uno en sombra.

#include "res://shaders/surface_inputs.gdshaderinc"
#include "res://shaders/ink/hatch.gdshaderinc"

group_uniforms dibujo;
uniform bool hatch_in_screen = false;     // true: personajes (anclada al objeto); false: escenario (mundo)
uniform float detail_blur : hint_range(0.0, 5.0) = 2.0;   // mips de más: borra el detalle fotográfico
uniform float value_black : hint_range(0.0, 1.0) = 0.05;  // valor medio del material que ya es negro
uniform float value_white : hint_range(0.0, 1.0) = 0.65;  // ... y el que ya es papel
uniform float detail_cut : hint_range(0.2, 4.0) = 1.1;    // pasos de luz respecto del promedio para marcar un detalle
uniform float detail_tone : hint_range(0.0, 1.0) = 0.22;  // cuánto oscurece o aclara ese detalle
uniform float normal_ink : hint_range(0.0, 2.0) = 0.7;

group_uniforms tono;
uniform float form_start : hint_range(0.05, 1.0) = 0.5;   // N·L donde empieza a aparecer la trama de forma
uniform float lit_weight : hint_range(0.0, 1.0) = 0.5;    // cuánto pesa el valor propio a plena luz
uniform float shadow_tone : hint_range(0.0, 1.0) = 0.74;  // oscuridad de la sombra sobre algo blanco
uniform float shadow_value : hint_range(0.0, 1.0) = 0.8;  // cuánto suma el valor propio en sombra
uniform float bounce : hint_range(0.0, 0.6) = 0.2;        // luz reflejada del lado opuesto a la luz
uniform float sky_bounce : hint_range(0.0, 0.6) = 0.16;   // sombra más abierta en lo que mira al cielo
uniform float black_at : hint_range(0.5, 1.1) = 0.97;     // desde acá, negro pleno (beta)
uniform float edge_rough : hint_range(0.0, 1.0) = 0.3;    // la trama come el borde de la sombra proyectada

group_uniforms metal;
uniform float metal_low : hint_range(0.0, 1.0) = 0.2;     // el metal se decide por corte: es o no es
uniform float metal_high : hint_range(0.0, 1.0) = 0.5;
uniform float streak : hint_range(0.0, 0.6) = 0.18;       // ondula los reflejos: cintas en hojas planas
uniform float streak_size : hint_range(0.1, 4.0) = 1.1;   // metros entre cintas
uniform float gloss : hint_range(0.0, 1.0) = 0.0;         // brillo en papel limpio para lo que no es metal

group_uniforms borde;
uniform float rim_px : hint_range(0.0, 5.0) = 0.0;        // línea blanca interior, en píxeles a 5 m
uniform float rim_inset : hint_range(0.0, 5.0) = 2.0;     // deja lugar a la línea de tinta del post, que cae adentro

group_uniforms aire;
uniform float air_begin = 10.0;
uniform float air_end = 46.0;
uniform float air_lift : hint_range(0.0, 1.0) = 0.0;      // 1: a lo lejos queda papel

varying vec3 v_world;
varying vec3 v_world_normal;
varying vec3 v_local;     // metros en el espacio del objeto
varying vec3 v_thresh;
varying vec4 v_tone;      // x sombra, y plena luz, z metal, w papel forzado
varying vec2 v_mix;       // x tinta en sombra, y cuánto queda después del aire

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

float ink_at(vec3 thresholds, float darkness) {
	float solid = smoothstep(black_at - 0.02, black_at + 0.02, darkness);
	return max(hatch_ink(thresholds, darkness), solid);
}

// Reflejo de un paisaje inventado (cielo, horizonte negro, piso) con bordes duros, como se entinta el cromo
float metal_bands(float y) {
	float aa = clamp(fwidth(y), 0.004, 0.06);
	float b = mix(0.62, 0.06, smoothstep(-0.50 - aa, -0.50 + aa, y));
	b = mix(b, 1.0, smoothstep(-0.12 - aa, -0.12 + aa, y));
	b = mix(b, mix(0.75, 0.2, smoothstep(0.04, 0.34, y)), smoothstep(0.04 - aa, 0.04 + aa, y));
	b = mix(b, 0.0, smoothstep(0.34 - aa, 0.34 + aa, y));
	return b + 0.7 * (smoothstep(0.56 - aa, 0.56 + aa, y) - smoothstep(0.62 - aa, 0.62 + aa, y));
}

void fragment() {
	float blur = exp2(detail_blur);
	vec2 dx = dFdx(UV) * blur;
	vec2 dy = dFdy(UV) * blur;

	// Valor: el promedio de la textura da un tono plano y el detalle se reduce a más claro / igual / más oscuro
	vec3 tint = albedo_color.rgb * (use_vertex_color ? COLOR.rgb : vec3(1.0));
	float here = dot(tint * textureGrad(albedo_tex, UV, dx, dy).rgb, LUMA);
	vec4 average = textureLod(albedo_tex, UV, 16.0);
	float mean = dot(tint * average.rgb, LUMA);
#ifdef LOOK_FOLIAGE
	mean /= max(average.a, 0.1); // lo transparente suele ser negro y baja el promedio
#endif
	float value = smoothstep(value_black, value_white, pow(max(mean, 0.0), 0.4545));
	float stops = log2((here + 0.004) / (mean + 0.004));
	float detail = sign(stops) * smoothstep(detail_cut, detail_cut * 1.5, abs(stops)) * detail_tone;
	float base = clamp(1.0 - value - detail, 0.0, 1.0);

	// El borde se mide con la normal de la malla, antes del normal map
	float facing = abs(dot(normalize(NORMAL), VIEW));
	float edge_px = facing / max(fwidth(facing), 0.0001);

	vec3 n = normalize(NORMAL);
	if (normal_strength > 0.0) {
		vec3 nm;
		nm.xy = (textureGrad(normal_tex, UV, dx, dy).xy * 2.0 - 1.0) * normal_strength * normal_ink;
		nm.z = sqrt(max(1.0 - dot(nm.xy, nm.xy), 0.05));
		n = normalize(TANGENT * nm.x + BINORMAL * nm.y + n * nm.z);
		NORMAL = n;
	}
	vec3 n_world = (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz;

	float metal = metallic_amount * dot(textureGrad(metallic_tex, UV, dx, dy), metallic_channel);
	metal = smoothstep(metal_low, metal_high, metal);
	vec3 mirror = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.0)).xyz;
	float along = dot(v_local, vec3(0.62, 0.66, 0.42)) * TAU / streak_size;
	float bands = metal_bands(mirror.y + streak * sin(along + 1.3 * sin(along * 0.43)));
	bands = clamp(bands - detail, 0.0, 1.0);

	float shade = shadow_tone + (1.0 - shadow_tone) * base * shadow_value;
	shade -= sky_bounce * smoothstep(-0.2, 0.9, n_world.y);
	v_tone.x = mix(shade, 0.50 + 0.50 * bands, metal);
	v_tone.y = min(mix(base * lit_weight, bands, metal), v_tone.x);
	v_tone.z = metal;

	vec3 etex = texture(emission_tex, UV).rgb;
	vec3 glow = (emission_multiply ? emission_color * etex : emission_color + etex) * emission_energy;
	// Línea blanca: más gruesa arriba, se pierde abajo y afina de lejos junto con la de tinta
	float rim = rim_px * smoothstep(-0.7, 0.5, n_world.y);
	float rim_end = (rim + rim_inset) * clamp(pow(5.0 / length(VERTEX), 0.7), 0.3, 1.5);
	rim = rim > 0.05 ? 1.0 - smoothstep(rim_end, rim_end + 1.0, edge_px) : 0.0;
	v_tone.w = max(rim, smoothstep(0.15, 0.35, dot(glow, LUMA)));

	if (hatch_in_screen) {
		vec2 anchor = hatch_anchor(NODE_POSITION_WORLD, VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE);
		v_thresh = hatch_thresholds_screen(FRAGCOORD.xy, anchor);
	} else {
		v_thresh = hatch_thresholds_world(v_world, v_world_normal);
	}

	// Perspectiva de tinta: lejos hay menos trama, hasta papel
	v_mix.y = 1.0 - air_lift * smoothstep(air_begin, air_end, length(VERTEX));
	v_mix.x = ink_at(v_thresh, v_tone.x * v_mix.y) * (1.0 - v_tone.w);

	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	EMISSION = vec3(1.0 - v_mix.x);
#ifdef LOOK_FOLIAGE
	ALPHA = albedo_color.a * texture(albedo_tex, UV).a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
#endif
}

void light() {
	// Solo la direccional principal dibuja; su color y energía no importan
	if (LIGHT_IS_DIRECTIONAL) {
		float ndl = dot(NORMAL, LIGHT);
		float att = smoothstep(0.3, 0.7, ATTENUATION + (v_thresh.x - 0.45) * edge_rough);
		float lit = smoothstep(0.0, form_start, ndl) * att;
		float shade = v_tone.x - bounce * smoothstep(0.0, 0.9, -ndl) * (1.0 - v_tone.z * 0.5);
		float dark = mix(shade, min(v_tone.y, shade), lit);

		float spec = pow(max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0), mix(24.0, 60.0, v_tone.z));
		dark *= 1.0 - smoothstep(0.50, 0.56, spec) * att * max(gloss, v_tone.z);

		float ink = ink_at(v_thresh, max(dark, 0.0) * v_mix.y) * (1.0 - v_tone.w);
		DIFFUSE_LIGHT += vec3(max(v_mix.x - ink, 0.0));
	}
}
