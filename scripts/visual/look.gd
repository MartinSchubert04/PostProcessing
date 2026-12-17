class_name Look
extends Node3D
## Un look completo: luces, post (hijos de este nodo), environment y shaders de superficie.
## LookManager lo enciende: convierte los materiales de la escena a `surface` / `foliage`
## y les pasa las entradas de shaders/surface_inputs.gdshaderinc más los params de acá.

@export var environment: Environment
@export var surface: Shader
@export var foliage: Shader              # igual que surface pero con recorte alfa y viento
@export var material_params := {}        # para todas las superficies
@export var character_params := {}       # se suman en personajes
@export var stage_params := {}           # se suman en el escenario
@export var burst: PackedScene           # efecto de golpe; opcional
@export var follow_player: Node3D        # p. ej. partículas de ambiente; opcional

@export_group("Intensidad")
@export var strength_label := "Intensidad"  # texto del slider en Ajustes
@export var strength_uniform: StringName    # global uniform 0..1 que mueve el slider
@export_range(0.0, 1.0) var strength_default := 0.7

@export_group("Lluvia")
@export var rain_tint := Color(0.7, 0.7, 0.7, 1.0)
@export_range(0.0, 1.0) var rain_amount := 1.0
