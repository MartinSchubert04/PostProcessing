// Entradas comunes de superficie. LookManager las copia del material original de cada malla.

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

// Escala, para que un patrón mida lo mismo en todos los modelos
uniform float uv_per_meter = 1.0;      // unidades de UV (ya con uv_scale) por metro
uniform bool world_mapping = false;    // true: la malla no tiene UV útil, mapear por posición

#ifdef LOOK_FOLIAGE
// Mismo viento que el material original de los árboles (assets/mesh_libs/tree.tres)
uniform sampler2D noise_txt : repeat_enable;
uniform float wind_speed = 0.15;
uniform float wind_strength = 0.0;

vec3 apply_wind(vec3 vertex, mat4 model, float time) {
	vec3 world = (model * vec4(vertex, 1.0)).xyz;
	float noise = (texture(noise_txt, vec2(world.x - time * wind_speed)).r - 0.5) * wind_strength;
	vertex.xy += noise * length(vertex.y) * length(vertex.xz);
	return vertex;
}
#endif
