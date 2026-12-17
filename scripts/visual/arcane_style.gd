class_name ArcaneStyle
extends Node
## Look Arcane encendible en runtime. No edita ningún recurso del look original:
## guarda lo que reemplaza (materiales, environment, luz, post) y lo devuelve al apagarse.

const SURFACE := preload("res://shaders/arcane/arcane_surface.gdshader")
const FOLIAGE := preload("res://shaders/arcane/arcane_foliage.gdshader")
const BRUSH := preload("res://assets/textures/arcane/brush_strokes.png")
const BURST := preload("res://scenes/arcane_burst.tscn")
const RAIN_TINT := Color(0.55, 0.85, 0.9, 0.55)
const RAIN_AMOUNT := 0.35
const STAGE_TINT := Color(0.80, 0.86, 1.0)
const BURST_COOLDOWN := 0.15

@export var environment: Environment
@export_group("Escena original")
@export var world_environment: WorldEnvironment
@export var sun: DirectionalLight3D
@export var original_post: MeshInstance3D
@export var rain: GPUParticles3D
@export var player: CharacterBody3D
@export var characters: Array[Node3D]

@onready var _look: Node3D = $Look
@onready var _motes: GPUParticles3D = $Look/Motes

## Cuánto se nota la pincelada, 0..1. En 0 el post no corre el filtro.
var paint := 0.7:
	set(value):
		paint = clampf(value, 0.0, 1.0)
		RenderingServer.global_shader_parameter_set("arcane_paint", paint)

## Personajes a 12 fps (los ataques siguen a tasa completa).
var on_twos := true:
	set(value):
		on_twos = value
		_update_twos()

var enabled := false:
	set(value):
		if enabled == value:
			return
		enabled = value
		if enabled:
			_apply()
		else:
			_restore()
		_update_twos()

var _undo: Array[Callable] = []
var _materials := {}        # material original + escala de pincel -> ShaderMaterial
var _grid_libraries := {}   # MeshLibrary original -> copia pintada
var _twos: Array[TwosModifier] = []
var _last_burst := -1.0

func _ready() -> void:
	_look.visible = false
	set_process(false)
	player.connect("hit", _on_player_hit)

func _process(_delta: float) -> void:
	_motes.global_position = player.global_position + Vector3.UP * 2.0

### Encender y apagar ############################################

func _apply() -> void:
	_swap(world_environment, "environment", environment)
	_swap(sun, "visible", false)
	_swap(original_post, "visible", false)
	_swap(rain, "material_override", _rain_material())
	_swap(rain, "amount_ratio", RAIN_AMOUNT)

	for node in get_parent().find_children("*", "GeometryInstance3D", true, false):
		if is_ancestor_of(node) or node == original_post:
			continue
		if node is MeshInstance3D:
			_paint_mesh(node)
		elif node is CSGPrimitive3D:
			_swap(node, "material", _convert(node.material, 0.0, 6.0, false))

	for grid: GridMap in get_parent().find_children("*", "GridMap", true, false):
		if not _grid_libraries.has(grid.mesh_library):
			_grid_libraries[grid.mesh_library] = _paint_library(grid.mesh_library, grid.global_basis.get_scale().x)
		_swap(grid, "mesh_library", _grid_libraries[grid.mesh_library])

	_look.visible = true
	set_process(true)

func _restore() -> void:
	for undo in _undo:
		undo.call()
	_undo.clear()
	_look.visible = false
	set_process(false)

## Cambia una propiedad y anota cómo volver. El nodo puede morir en el medio (enemigos).
func _swap(object: Object, property: StringName, value: Variant) -> void:
	var previous: Variant = object.get(property)
	var ref: WeakRef = weakref(object)
	_undo.append(func() -> void:
		var target: Object = ref.get_ref()
		if target:
			target.set(property, previous))
	object.set(property, value)

### Materiales ############################################

func _paint_mesh(node: MeshInstance3D) -> void:
	if node.mesh == null:
		return
	var is_character := characters.any(func(c: Node3D) -> bool: return is_instance_valid(c) and c.is_ancestor_of(node))
	var scale := node.global_basis.get_scale().x
	var tile := 1.1 if is_character else _tile_for(node.mesh.get_aabb().get_longest_axis_size() * scale)
	for i in node.mesh.get_surface_count():
		var painted := _convert(node.get_active_material(i), _uv_density(node.mesh, i, scale), tile, is_character)
		_swap(node, "surface_material_override/%d" % i, painted)

func _paint_library(library: MeshLibrary, scale: float) -> MeshLibrary:
	var copy: MeshLibrary = library.duplicate()
	for id in copy.get_item_list():
		var mesh: Mesh = copy.get_item_mesh(id)
		if mesh == null:
			continue
		var painted: Mesh = mesh.duplicate()
		var size := mesh.get_aabb().get_longest_axis_size() * scale
		for i in mesh.get_surface_count():
			painted.surface_set_material(i, _convert(mesh.surface_get_material(i), _uv_density(mesh, i, scale), _tile_for(size), false))
		copy.set_item_mesh(id, painted)
	return copy

## Metros que cubre la textura de pincel: trazos más grandes en lo más grande.
func _tile_for(size: float) -> float:
	return clampf(size * 0.5, 1.2, 7.0)

## Unidades de UV por metro, para que el trazo mida lo mismo en todos los modelos.
func _uv_density(mesh: Mesh, surface: int, scale: float) -> float:
	var arrays := mesh.surface_get_arrays(surface)
	if arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_INDEX] == null:
		return 0.0
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var triangles := index.size() / 3
	var stride := maxi(1, triangles / 400)
	var area := 0.0
	var uv_area := 0.0
	for t in range(0, triangles, stride):
		var a := index[t * 3]
		var b := index[t * 3 + 1]
		var c := index[t * 3 + 2]
		area += (verts[b] - verts[a]).cross(verts[c] - verts[a]).length()
		uv_area += absf((uvs[b] - uvs[a]).cross(uvs[c] - uvs[a]))
	if area <= 0.0 or uv_area <= 0.0:
		return 0.0
	return sqrt(uv_area / area) / scale

func _convert(source: Material, uv_density: float, tile: float, is_character: bool) -> ShaderMaterial:
	var by_world := uv_density <= 0.0
	var tiling: Vector3 = source.uv1_scale if source is BaseMaterial3D else Vector3.ONE
	var brush_scale := 1.0 / tile if by_world else 1.0 / (uv_density * tiling.x * tile)
	var key := [source, snappedf(brush_scale, 0.001), is_character]
	if _materials.has(key):
		return _materials[key]

	var out := ShaderMaterial.new()
	out.shader = SURFACE
	out.set_shader_parameter("brush_tex", BRUSH)
	out.set_shader_parameter("brush_scale", brush_scale)
	out.set_shader_parameter("brush_world", by_world)
	if is_character:
		out.set_shader_parameter("rim_strength", 1.0)
		out.set_shader_parameter("value_lift", 0.8)
		out.set_shader_parameter("detail_blur", 0.8)
	else:
		# El escenario, más frío y apagado que los personajes, para que se despeguen
		out.set_shader_parameter("tint", STAGE_TINT)
		out.set_shader_parameter("saturation", 0.62)
	if source is BaseMaterial3D:
		_copy_standard(source, out)
	elif source is ShaderMaterial:
		_copy_leaves(source, out)
	_materials[key] = out
	return out

func _copy_standard(source: BaseMaterial3D, out: ShaderMaterial) -> void:
	if source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		out.shader = FOLIAGE
	out.set_shader_parameter("albedo_color", source.albedo_color)
	out.set_shader_parameter("albedo_tex", source.albedo_texture)
	out.set_shader_parameter("use_vertex_color", source.vertex_color_use_as_albedo)
	out.set_shader_parameter("uv_scale", Vector2(source.uv1_scale.x, source.uv1_scale.y))
	out.set_shader_parameter("uv_offset", Vector2(source.uv1_offset.x, source.uv1_offset.y))
	if source.normal_enabled and source.normal_texture:
		out.set_shader_parameter("normal_tex", source.normal_texture)
		out.set_shader_parameter("normal_strength", source.normal_scale * 0.7)
	out.set_shader_parameter("metallic_amount", source.metallic)
	out.set_shader_parameter("metallic_tex", source.metallic_texture)
	var channel := Vector4.ZERO
	if source.metallic_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE:
		channel = Vector4(0.333, 0.333, 0.333, 0.0)
	else:
		channel[source.metallic_texture_channel] = 1.0
	out.set_shader_parameter("metallic_channel", channel)
	if source.emission_enabled:
		out.set_shader_parameter("emission_color", source.emission)
		out.set_shader_parameter("emission_tex", source.emission_texture)
		out.set_shader_parameter("emission_energy", source.emission_energy_multiplier)
		out.set_shader_parameter("emission_multiply",
				source.emission_texture != null and source.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY)

## Único ShaderMaterial de la escena: las hojas con viento de tree.tres.
func _copy_leaves(source: ShaderMaterial, out: ShaderMaterial) -> void:
	out.shader = FOLIAGE
	out.set_shader_parameter("albedo_color", source.get_shader_parameter("albedo"))
	out.set_shader_parameter("albedo_tex", source.get_shader_parameter("texture_albedo"))
	for wind in ["noise_txt", "wind_speed", "wind_strength"]:
		out.set_shader_parameter(wind, source.get_shader_parameter(wind))

func _rain_material() -> Material:
	var material: StandardMaterial3D = rain.draw_pass_1.surface_get_material(0).duplicate()
	material.albedo_color = RAIN_TINT
	return material

### Animación en twos ############################################

func _update_twos() -> void:
	var active := enabled and on_twos
	if active and _twos.is_empty():
		for character in characters:
			if not is_instance_valid(character):
				continue
			for skeleton: Skeleton3D in character.find_children("*", "Skeleton3D", true, false):
				var modifier := TwosModifier.new()
				modifier.name = "TwosModifier"
				modifier.state_machine = character.get_node("StateMachine")
				skeleton.add_child(modifier)
				_twos.append(modifier)
	elif not active:
		for modifier in _twos:
			if is_instance_valid(modifier):
				modifier.queue_free()
		_twos.clear()

### Golpes ############################################

func _on_player_hit() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not enabled or now - _last_burst < BURST_COOLDOWN:
		return
	_last_burst = now
	var at: Vector3 = player.global_position + player.armature.global_basis.z * 1.5
	var best := INF
	for enemy: Node3D in player.enemies_in_range:
		if is_instance_valid(enemy):
			var distance := player.global_position.distance_to(enemy.global_position)
			if distance < best:
				best = distance
				at = enemy.global_position
	at += Vector3.UP * 1.1
	var to_camera: Vector3 = get_viewport().get_camera_3d().global_position - at
	var burst: Node3D = BURST.instantiate()
	add_child(burst)
	burst.global_position = at + to_camera.limit_length(0.6)
