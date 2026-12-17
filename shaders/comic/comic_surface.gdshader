shader_type spatial;
render_mode cull_disabled, ambient_light_disabled;

#include "res://shaders/comic/comic_surface.gdshaderinc"

void vertex() {
	UV = UV * uv_scale + uv_offset;
	v_object = VERTEX * length(MODEL_MATRIX[1].xyz);
	v_anchor = MODEL_MATRIX[3].xyz;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
