class_name LookManager
extends Node
## Cambia en runtime el look, el personaje y el mundo. No edita ningún recurso original:
## anota lo que reemplaza y lo devuelve al volver a "original".

const ORIGINAL := &"original"
const LOOKS := {
	&"arcane": "res://scenes/looks/arcane.tscn",
	&"comic": "res://scenes/looks/comic.tscn",
	&"manga": "res://scenes/looks/manga.tscn",
}
const CHARACTERS := {&"knight": "res://scenes/skins/knight_free.tscn"}
const WORLDS := {&"ruins": "res://scenes/worlds/ruins.tscn"}
const BURST_COOLDOWN := 0.15

@export var world_environment: WorldEnvironment
@export var sun: DirectionalLight3D
@export var original_post: MeshInstance3D
@export var rain: GPUParticles3D
@export var player: CharacterBody3D
@export var characters: Array[Node3D]
@export var original_world: Array[Node]
@export var original_meshes: Array[MeshInstance3D]  # mallas del personaje original

var look := ORIGINAL
var character := ORIGINAL
var world := ORIGINAL
## Personajes a 12 fps (los ataques siguen a tasa completa).
var on_twos := true

var _look: Look                             # null en el look original
var _look_cache := {}                       # id -> Look
var _world: Node
var _skin: RetargetModifier3D
var _undo: Array[Callable] = []
var _materials := {}                        # [look, material, escala, personaje] -> ShaderMaterial
var _swapped := {}                          # [look, MeshLibrary o MultiMesh] -> copia convertida
var _densities := {}                        # [malla, superficie] -> UV por metro
var _twos: Array[TwosModifier] = []
var _last_burst := -1.0

func _ready() -> void:
	set_process(false)
	player.connect("hit", _on_player_hit)

func _exit_tree() -> void:
	# Lo que está fuera del árbol no se libera solo
	for node in original_world:
		if is_instance_valid(node) and not node.is_inside_tree():
			node.queue_free()
	for cached: Look in _look_cache.values():
		if not cached.is_inside_tree():
			cached.queue_free()

func _process(_delta: float) -> void:
	_look.follow_player.global_position = player.global_position + Vector3.UP * 2.0

func set_all(new_look: StringName, new_character: StringName, new_world: StringName, twos: bool) -> void:
	var changed := new_look != look or new_character != character or new_world != world
	if changed:
		# El look convierte los materiales de lo que haya en escena: se saca, se cambia y se vuelve a poner
		_restore_look()
		_set_world(new_world)
		_set_character(new_character)
		look = new_look
		if look != ORIGINAL:
			_apply_look()
	if changed or twos != on_twos:
		on_twos = twos
		_update_twos()

func get_look(id: StringName) -> Look:
	if not _look_cache.has(id):
		_look_cache[id] = load(LOOKS[id]).instantiate()
	return _look_cache[id]

func set_strength(value: float) -> void:
	if _look and _look.strength_uniform:
		RenderingServer.global_shader_parameter_set(_look.strength_uniform, clampf(value, 0.0, 1.0))

### Look ############################################

func _apply_look() -> void:
	_look = get_look(look)
	add_child(_look)
	_swap(world_environment, "environment", _look.environment)
	_swap(sun, "visible", false)
	_swap(original_post, "visible", false)
	_swap(rain, "material_override", _rain_material())
	_swap(rain, "amount_ratio", _look.rain_amount)

	for node in get_parent().find_children("*", "GeometryInstance3D", true, false):
		if is_ancestor_of(node) or node == original_post:
			continue
		if node is MeshInstance3D:
			_convert_instance(node)
		elif node is MultiMeshInstance3D:
			_swap(node, "multimesh", _convert_multimesh(node.multimesh, node.global_basis.get_scale().x))
		elif node is CSGPrimitive3D:
			_swap(node, "material", _convert(node.material, 0.0, 6.0, false))
	for grid: GridMap in get_parent().find_children("*", "GridMap", true, false):
		_swap(grid, "mesh_library", _convert_library(grid.mesh_library, grid.global_basis.get_scale().x))

	set_process(_look.follow_player != null)

func _restore_look() -> void:
	if _look == null:
		return
	for undo in _undo:
		undo.call()
	_undo.clear()
	set_process(false)
	remove_child(_look)
	_look = null

## Cambia una propiedad y anota cómo volver. El nodo puede morir en el medio (enemigos).
func _swap(object: Object, property: StringName, value: Variant) -> void:
	var previous: Variant = object.get(property)
	var ref: WeakRef = weakref(object)
	_undo.append(func() -> void:
		var target: Object = ref.get_ref()
		if target:
			target.set(property, previous))
	object.set(property, value)

### Mundo y personaje ############################################

func _set_world(id: StringName) -> void:
	if id == world:
		return
	world = id
	if _world:
		get_parent().remove_child(_world)
		_world.queue_free()
		_world = null
	for node in original_world:
		if id == ORIGINAL:
			get_parent().add_child(node)
		elif node.is_inside_tree():
			get_parent().remove_child(node)
	if id != ORIGINAL:
		_world = load(WORLDS[id]).instantiate()
		get_parent().add_child(_world)

## La skin es otro esqueleto que copia la pose del jugador: la AnimationTree, el IK y la espada no se enteran.
func _set_character(id: StringName) -> void:
	if id == character:
		return
	character = id
	if _skin:
		_skin.queue_free()
		_skin = null
	for mesh in original_meshes:
		mesh.visible = id == ORIGINAL
	if id == ORIGINAL:
		return
	var scene: Node = load(CHARACTERS[id]).instantiate()
	var skeleton: Skeleton3D = scene if scene is Skeleton3D else scene.find_children("*", "Skeleton3D", true, false)[0]
	if skeleton != scene:
		skeleton.get_parent().remove_child(skeleton)
		skeleton.owner = null
		scene.free()
	_skin = RetargetModifier3D.new()
	_skin.name = "Skin"
	_skin.profile = SkeletonProfileHumanoid.new()
	_skin.add_child(skeleton)
	player.skel.add_child(_skin)

### Materiales ############################################

func _convert_instance(node: MeshInstance3D) -> void:
	if node.mesh == null:
		return
	var is_character := characters.any(func(c: Node3D) -> bool: return is_instance_valid(c) and c.is_ancestor_of(node))
	var scale := node.global_basis.get_scale().x
	var tile := 1.1 if is_character else _tile_for(node.mesh, scale)
	for i in node.mesh.get_surface_count():
		var converted := _convert(node.get_active_material(i), _uv_density(node.mesh, i) / scale, tile, is_character)
		_swap(node, "surface_material_override/%d" % i, converted)

func _convert_library(library: MeshLibrary, scale: float) -> MeshLibrary:
	var key := [look, library]
	if not _swapped.has(key):
		var copy: MeshLibrary = library.duplicate()
		for id in copy.get_item_list():
			if copy.get_item_mesh(id):
				copy.set_item_mesh(id, _convert_mesh(copy.get_item_mesh(id), scale))
		_swapped[key] = copy
	return _swapped[key]

func _convert_multimesh(multimesh: MultiMesh, scale: float) -> MultiMesh:
	var key := [look, multimesh]
	if not _swapped.has(key):
		var copy: MultiMesh = multimesh.duplicate()
		copy.mesh = _convert_mesh(multimesh.mesh, scale)
		_swapped[key] = copy
	return _swapped[key]

func _convert_mesh(mesh: Mesh, scale: float) -> Mesh:
	var copy: Mesh = mesh.duplicate()
	for i in mesh.get_surface_count():
		copy.surface_set_material(i, _convert(mesh.surface_get_material(i), _uv_density(mesh, i) / scale, _tile_for(mesh, scale), false))
	return copy

## Metros que cubre la textura de pincel: trazos más grandes en lo más grande.
func _tile_for(mesh: Mesh, scale: float) -> float:
	return clampf(mesh.get_aabb().get_longest_axis_size() * scale * 0.5, 1.2, 7.0)

## Unidades de UV por metro, para que un patrón mida lo mismo en todos los modelos. 0 = sin UV útil.
func _uv_density(mesh: Mesh, surface: int) -> float:
	var key := [mesh, surface]
	if not _densities.has(key):
		_densities[key] = _measure_uv_density(mesh.surface_get_arrays(surface))
	return _densities[key]

func _measure_uv_density(arrays: Array) -> float:
	if arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_INDEX] == null:
		return 0.0
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var triangles := index.size() / 3
	var area := 0.0
	var uv_area := 0.0
	for t in range(0, triangles, maxi(1, triangles / 400)): # con una muestra alcanza
		var a := index[t * 3]
		var b := index[t * 3 + 1]
		var c := index[t * 3 + 2]
		area += (verts[b] - verts[a]).cross(verts[c] - verts[a]).length()
		uv_area += absf((uvs[b] - uvs[a]).cross(uvs[c] - uvs[a]))
	return sqrt(uv_area / area) if area > 0.0 else 0.0

func _convert(source: Material, uv_density: float, tile: float, is_character: bool) -> ShaderMaterial:
	var by_world := uv_density <= 0.0
	var tiling: Vector3 = source.uv1_scale if source is BaseMaterial3D else Vector3.ONE
	var uv_per_meter := 1.0 if by_world else uv_density * tiling.x
	var brush_scale := 1.0 / (uv_per_meter * tile)
	var key := [look, source, snappedf(brush_scale, 0.001), is_character]
	if _materials.has(key):
		return _materials[key]

	var out := ShaderMaterial.new()
	out.shader = _look.surface
	out.set_shader_parameter("uv_per_meter", uv_per_meter)
	out.set_shader_parameter("world_mapping", by_world)
	out.set_shader_parameter("brush_scale", brush_scale)
	if source is BaseMaterial3D:
		_copy_standard(source, out)
	elif source is ShaderMaterial:
		_copy_leaves(source, out)
	for params: Dictionary in [_look.material_params, _look.character_params if is_character else _look.stage_params]:
		for param in params:
			out.set_shader_parameter(param, params[param])
	_materials[key] = out
	return out

func _copy_standard(source: BaseMaterial3D, out: ShaderMaterial) -> void:
	if source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		out.shader = _look.foliage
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
	out.shader = _look.foliage
	out.set_shader_parameter("albedo_color", source.get_shader_parameter("albedo"))
	out.set_shader_parameter("albedo_tex", source.get_shader_parameter("texture_albedo"))
	for wind in ["noise_txt", "wind_speed", "wind_strength"]:
		out.set_shader_parameter(wind, source.get_shader_parameter(wind))

func _rain_material() -> Material:
	var material: StandardMaterial3D = rain.draw_pass_1.surface_get_material(0).duplicate()
	material.albedo_color = _look.rain_tint
	return material

### Animación en twos ############################################

func _update_twos() -> void:
	for modifier in _twos:
		if is_instance_valid(modifier):
			modifier.get_parent().remove_child(modifier)
			modifier.queue_free()
	_twos.clear()
	if look == ORIGINAL or not on_twos:
		return
	for node in characters:
		if not is_instance_valid(node):
			continue
		for skeleton: Skeleton3D in node.find_children("*", "Skeleton3D", true, false):
			if skeleton.get_parent() is RetargetModifier3D:
				continue # la skin ya copia la pose sostenida
			var modifier := TwosModifier.new()
			modifier.name = "TwosModifier"
			modifier.state_machine = node.get_node("StateMachine")
			skeleton.add_child(modifier)
			_twos.append(modifier)
	if _skin:
		player.skel.move_child(_skin, -1) # corren en orden: la skin copia después de sostener

### Golpes ############################################

func _on_player_hit() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _look == null or _look.burst == null or now - _last_burst < BURST_COOLDOWN:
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
	var burst: Node3D = _look.burst.instantiate()
	add_child(burst)
	burst.global_position = at + to_camera.limit_length(0.6)
