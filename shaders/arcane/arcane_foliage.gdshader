shader_type spatial;
render_mode cull_disabled, ambient_light_disabled;

#define ARCANE_FOLIAGE
#include "res://shaders/arcane/arcane_surface.gdshaderinc"

// Mismo viento que el material original de los árboles (assets/mesh_libs/tree.tres)
uniform sampler2D noise_txt : repeat_enable;
uniform float wind_speed = 0.15;
uniform float wind_strength = 0.0;

void vertex() {
	UV = UV * uv_scale + uv_offset;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float noise = (texture(noise_txt, vec2(world.x - TIME * wind_speed)).r - 0.5) * wind_strength;
	VERTEX.xy += noise * length(VERTEX.y) * length(VERTEX.xz);
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
