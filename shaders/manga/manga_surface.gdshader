shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, fog_disabled;

#include "res://shaders/manga/manga_surface.gdshaderinc"

void vertex() {
	UV = UV * uv_scale + uv_offset;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	v_local = VERTEX * length(MODEL_MATRIX[0].xyz);
}
