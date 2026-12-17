// Superficie pintada. La usan arcane_surface (opacos) y arcane_foliage (con recorte alfa).
// Cada pincelada toma UN color: se samplea la textura en el centro del trazo.

#include "res://shaders/arcane/arcane_air.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_strength = 0.0;
uniform sampler2D metallic_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 metallic_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float metallic_amount : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D emission_tex : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform bool emission_multiply = false;
uniform float emission_energy = 1.0;
uniform bool use_vertex_color = false;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);

group_uniforms pincel;
uniform sampler2D brush_tex : filter_linear_mipmap, repeat_enable; // ver tools/make_brush_strokes.py
uniform float brush_scale = 4.0;          // repeticiones por unidad de UV (o por metro si brush_world)
uniform bool brush_world = false;         // para mallas sin UV útil
uniform float detail_blur = 1.5;          // mips de más: borra el detalle fotográfico
uniform float value_jitter : hint_range(0.0, 1.0) = 0.22;
uniform float value_lift : hint_range(0.3, 1.0) = 1.0; // < 1 aclara texturas muy oscuras
uniform float saturation = 1.0;
uniform vec3 tint : source_color = vec3(1.0);
global uniform float arcane_paint;        // 0..1, desde Ajustes

group_uniforms luz;
uniform vec3 sky_tint : source_color = vec3(0.16, 0.30, 0.42);
uniform vec3 ground_tint : source_color = vec3(0.26, 0.10, 0.28);
uniform float ambient_energy = 1.0;
uniform vec3 terminator_tint : source_color = vec3(0.85, 0.22, 0.28);
uniform vec3 rim_left : source_color = vec3(0.15, 0.85, 0.85);
uniform vec3 rim_right : source_color = vec3(0.95, 0.25, 0.65);
uniform float rim_strength = 0.0;
uniform float fog_begin = 9.0;
uniform float fog_end = 42.0;

varying vec3 v_world;
varying vec3 v_world_normal;
varying float v_break;   // -0.5..0.5, rompe los bordes de luz con el trazo
varying float v_metal;
varying float v_dapple;  // manchas de sombra de nube

vec2 brush_coords(vec2 uv) {
	if (!brush_world) {
		return uv * brush_scale;
	}
	vec3 n = abs(v_world_normal);
	vec2 p = n.y > max(n.x, n.z) ? v_world.xz : (n.x > n.z ? v_world.zy : v_world.xy);
	return p * brush_scale;
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

const float MAX_OFFSET_UV = 64.0 / 1024.0; // MAX_OFFSET / SIZE del generador
const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

void fragment() {
	vec4 brush = texture(brush_tex, brush_coords(UV));
	vec2 to_center = (brush.rg * 2.0 - 1.0) * MAX_OFFSET_UV / brush_scale;
	vec2 uv = brush_world ? UV : UV + to_center * arcane_paint;
	float blur = exp2(detail_blur * arcane_paint);
	vec2 dx = dFdx(UV) * blur;
	vec2 dy = dFdy(UV) * blur;

	vec3 base = albedo_color.rgb * textureGrad(albedo_tex, uv, dx, dy).rgb;
	if (use_vertex_color) {
		base *= COLOR.rgb;
	}
	base = pow(max(base, vec3(0.0)), vec3(value_lift));
	base = max(mix(vec3(dot(base, LUMA)), base, saturation), vec3(0.0));

	base *= tint;

	// Cada trazo con su valor, y el tono corrido: los claros a cálido, los oscuros a frío
	v_break = (brush.b - 0.5) * arcane_paint;
	base *= 1.0 + v_break * value_jitter * 2.0 + (brush.a - 0.5) * 0.12 * arcane_paint;
	base *= mix(vec3(1.0), v_break > 0.0 ? vec3(1.10, 1.0, 0.90) : vec3(0.90, 0.98, 1.14), abs(v_break));
	ALBEDO = base;

	NORMAL_MAP = textureGrad(normal_tex, uv, dx, dy).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	v_metal = metallic_amount * dot(textureGrad(metallic_tex, uv, dx, dy), metallic_channel);

	// Ambiente por hemisferio, hecho acá porque Godot solo da un color plano
	vec3 n_world = v_world_normal * (FRONT_FACING ? 1.0 : -1.0);
	float up = n_world.y * 0.5 + 0.5 + v_break * 0.25;
	vec3 glow = base * mix(ground_tint, sky_tint, clamp(up, 0.0, 1.0)) * ambient_energy;

	// Contraluz de dos colores, con el borde comido por el trazo
	float fresnel = 1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float rim = smoothstep(0.58, 0.72, fresnel + v_break * 0.30) * rim_strength;
	vec3 rim_col = mix(rim_left, rim_right, smoothstep(-0.25, 0.25, NORMAL.x));
	glow += rim_col * rim * (0.35 + 0.65 * clamp(up, 0.0, 1.0)) * (0.25 + base);

	vec3 etex = texture(emission_tex, UV).rgb;
	glow += (emission_multiply ? emission_color * etex : emission_color + etex) * emission_energy;
	EMISSION = glow;

	// Manchas grandes de luz y sombra que cruzan el piso: dan composición a lo plano
	float cloud = value_noise(v_world.xz * 0.13 + TIME * 0.02) * 0.65 + value_noise(v_world.xz * 0.37) * 0.35;
	v_dapple = smoothstep(0.38, 0.56, cloud + v_break * 0.14);

	// Niebla del mismo color que el horizonte en esa dirección
	vec3 ray = (INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz;
	float fog = smoothstep(fog_begin, fog_end, length(VERTEX) * (1.0 + v_break * 0.10));
	FOG = vec4(air_color(atan(ray.x, -ray.z)), fog);
#ifdef ARCANE_FOLIAGE
	ALPHA = albedo_color.a * texture(albedo_tex, UV).a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
#endif
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float t = ndl * 0.5 + 0.5 + v_break * 0.22;
	float att = LIGHT_IS_DIRECTIONAL ? smoothstep(0.25, 0.75, ATTENUATION + v_break * 0.35) * mix(0.22, 1.0, v_dapple) : ATTENUATION;
	// Dos tonos con borde blando: mancha de luz y luz alta
	float lit = smoothstep(0.46, 0.64, t) * att;
	float high = smoothstep(0.78, 0.90, t) * att;
	vec3 lc = LIGHT_COLOR / PI;
	DIFFUSE_LIGHT += lc * (lit * 0.72 + high * 0.28) * (1.0 - v_metal * 0.5);
	// Borde saturado entre luz y sombra
	DIFFUSE_LIGHT += lc * terminator_tint * lit * (1.0 - lit) * 1.4;

	vec3 h = normalize(LIGHT + VIEW);
	float gloss = pow(max(dot(NORMAL, h), 0.0), mix(18.0, 42.0, v_metal));
	float spec = smoothstep(0.42, 0.60, gloss + v_break * 0.35) * att * step(0.0, ndl);
	SPECULAR_LIGHT += lc * spec * mix(0.03, 0.40, v_metal) * mix(vec3(1.0), ALBEDO * 2.0 + 0.15, v_metal);
}
