// Línea de tinta por profundidad + normales, para shaders de post en quad. 9 lecturas de textura.
// Declara depth_texture y normal_texture porque Godot no deja pasarlas como parámetro.
// Necesita Forward+ (normales) y cámara en perspectiva.
//
// Silueta: gruesa, cae adentro del objeto de adelante. Interior (pliegues y aristas): más fina, por normales.
// Grosor: presión de plumín, afina con la distancia y llega a 0 en line_fade.y.

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_texture : hint_normal_roughness_texture, filter_linear, repeat_disable;

group_uniforms linea;
uniform float line_depth_m : hint_range(0.01, 0.5) = 0.08;       // salto mínimo en metros para entintar
uniform float line_depth_rel : hint_range(0.0, 0.1) = 0.02;      // ídem, relativo a la distancia (manda de lejos)
uniform float line_normal : hint_range(0.1, 1.4) = 0.55;         // quiebre de normal; más alto = menos línea interior
uniform float line_inner : hint_range(0.0, 1.0) = 0.5;           // grosor interior respecto de la silueta; 0 la apaga
uniform float line_ref_m = 5.0;                                  // a esta distancia el grosor es width_px
uniform float line_falloff : hint_range(0.0, 1.5) = 0.7;         // cuánto afina con la distancia
uniform vec2 line_fade = vec2(14.0, 38.0);                       // metros: empieza a afinarse a 0 / desaparece
uniform vec2 line_inner_fade = vec2(8.0, 18.0);
uniform float pen_pressure : hint_range(0.0, 1.0) = 0.5;         // irregularidad del trazo
uniform float pen_nib : hint_range(0.0, 0.6) = 0.2;              // punta chata a 45°: engrosa según la dirección
uniform float pen_boil : hint_range(0.0, 1.0) = 0.0;             // temblor a 8 fps; 0 = quieto
group_uniforms;

float scene_depth(vec2 uv, mat4 inv_proj) { // metros hasta la cámara
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, texture(depth_texture, uv).r, 1.0);
	return -v.z / max(v.w, 1e-6); // el cielo da el plano lejano, nunca infinito
}

// La textura guarda la normal estirada (best-fit); Godot ya la normaliza al leer con texture().
// El cielo queda sin normal: puede venir NaN, y la comparación lo descarta.
vec3 _line_normal(vec2 uv) {
	vec3 n = texture(normal_texture, uv).xyz * 2.0 - 1.0;
	return dot(n, n) > 0.5 ? n : vec3(0.0, 0.0, 1.0);
}

float _pen_pressure(vec3 p, float time) { // ~0.35..1.5, suave
	float a = sin(p.x * 1.0 + p.y * 1.7 - p.z * 0.6 + 1.3 * sin(p.y * 0.9 + p.z * 1.1));
	float b = sin(p.x * 2.9 - p.y * 2.1 + p.z * 2.6 + 0.7);
	float shake = sin(dot(p, vec3(4.1, 3.3, 3.7)) + floor(time * 8.0) * 2.4);
	return max(1.0 + pen_pressure * (a * 0.65 + b * 0.35) + pen_boil * shake * 0.35, 0.2);
}

// Una dirección de la cruz. o_px: desplazamiento. x = tinta, y = 1 si hay un salto de profundidad.
// 1/z es lineal en pantalla para cualquier plano: near + far - 2 * centro da 0 exacto en el piso,
// por rasante que se vea. Con gather cada texel se compara con su espejo y el borde sale con antialias.
vec2 _line_pair(vec2 cell, vec2 o_px, vec2 inv_size, vec2 to_w, float wc, float th) {
	vec2 base = floor(o_px);
	vec2 f = o_px - base;
	vec4 w1 = textureGather(depth_texture, (cell + base + 1.0) * inv_size) * to_w.x + to_w.y;
	vec4 w0 = textureGather(depth_texture, (cell - base) * inv_size).zwxy * to_w.x + to_w.y;
	vec4 d1 = w1 / wc - 1.0; // > 0 más cerca, < 0 más lejos
	vec4 d0 = w0 / wc - 1.0;
	vec4 weight = vec4((1.0 - f.x) * f.y, f.x * f.y, f.x * (1.0 - f.y), (1.0 - f.x) * (1.0 - f.y));
	// El tope de 0.2 evita que otro objeto más cercano del lado opuesto corte la línea
	vec4 drop1 = -d1 - clamp(d0, 0.0, 0.2);
	vec4 drop0 = -d0 - clamp(d1, 0.0, 0.2);
	float ink = max(dot(weight, smoothstep(th, th * 1.6, drop1)), dot(weight, smoothstep(th, th * 1.6, drop0)));
	float jump = dot(weight, step(th, abs(d1 + d0)));
	return vec2(ink, jump);
}

float _ink_outline(vec2 uv, vec2 viewport_size, mat4 inv_proj, float width_px, float time, mat4 inv_view, float world_pen) {
	float raw = texture(depth_texture, uv).r;
	if (raw <= 0.0) {
		return 0.0; // cielo: la línea la pone el objeto
	}
	vec2 to_w = vec2(inv_proj[2][3], inv_proj[3][3]); // profundidad cruda -> 1/z
	float wc = max(raw * to_w.x + to_w.y, 1e-6);
	float z = 1.0 / wc;
	float fade = 1.0 - smoothstep(line_fade.x, line_fade.y, z);
	if (fade <= 0.0) {
		return 0.0;
	}

	vec3 p;
	if (world_pen > 0.5) {
		vec4 view_pos = inv_proj * vec4(uv * 2.0 - 1.0, raw, 1.0);
		p = (inv_view * vec4(view_pos.xyz * z, 1.0)).xyz * 5.0;
	} else {
		p = vec3(uv * viewport_size / 38.0, 0.0);
	}
	float width = width_px * min(pow(max(line_ref_m * wc, 1e-6), line_falloff), 1.5);
	width = max(width, min(width_px, 1.0)) * _pen_pressure(p, time) * fade;

	// Cruz en diagonal; 1.15 compensa que en bordes rectos la diagonal rinde menos
	float th = max(line_depth_m * wc, line_depth_rel);
	float a = width * 1.15 * 0.7071;
	vec2 cell = floor(uv * viewport_size);
	vec2 inv_size = 1.0 / viewport_size;
	vec2 s1 = _line_pair(cell, vec2(a, a) * (1.0 + pen_nib), inv_size, to_w, wc, th);
	vec2 s2 = _line_pair(cell, vec2(a, -a) * (1.0 - pen_nib), inv_size, to_w, wc, th);
	float ink = max(s1.x, s2.x);

	float inner_width = width * line_inner * (1.0 - smoothstep(line_inner_fade.x, line_inner_fade.y, z));
	if (inner_width > 0.05) {
		vec2 o = vec2(max(inner_width * 0.5, 0.5) * 1.15 * 0.7071) * inv_size;
		vec3 n1 = _line_normal(uv + o) - _line_normal(uv - o);
		o.y = -o.y;
		vec3 n2 = _line_normal(uv + o) - _line_normal(uv - o);
		// Donde hay un salto de profundidad ya dibuja la silueta, y del lado de adelante
		vec2 bend = sqrt(vec2(dot(n1, n1), dot(n2, n2))) * (1.0 - vec2(s1.y, s2.y));
		float crease = smoothstep(line_normal, line_normal + 0.45, max(bend.x, bend.y));
		ink = max(ink, crease * min(inner_width, 1.0));
	}
	return clamp(ink, 0.0, 1.0);
}

// 0 = sin línea, 1 = tinta. width_px: grosor de la silueta a line_ref_m de la cámara.
float ink_outline(vec2 uv, vec2 viewport_size, mat4 inv_proj, float width_px, float time) {
	return _ink_outline(uv, viewport_size, inv_proj, width_px, time, mat4(1.0), 0.0);
}

// Igual, con la presión del plumín pegada al mundo: no patina sobre los objetos al mover la cámara.
// Pasarle INV_VIEW_MATRIX.
float ink_outline_world(vec2 uv, vec2 viewport_size, mat4 inv_proj, mat4 inv_view, float width_px, float time) {
	return _ink_outline(uv, viewport_size, inv_proj, width_px, time, inv_view, 1.0);
}
