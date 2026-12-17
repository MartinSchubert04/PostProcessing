class_name TwosModifier
extends SkeletonModifier3D
## Sostiene la pose visible a `fps`, como la animación "en twos".
## Los modifiers no tocan la pose de la AnimationTree: el root motion, el IK y los
## tiempos de ataque siguen a tasa completa. Va último para sostener el resultado final.

const FULL_RATE_STATE := &"AttackState"  # los golpes van completos, y con ellos el hitbox de la espada

@export var fps := 12.0
var state_machine: StateMachine

var _held: Array[Transform3D] = []
var _elapsed := 0.0

func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	var attacking := state_machine and state_machine.current_state \
			and state_machine.current_state.name == FULL_RATE_STATE
	_elapsed += delta
	var step := 1.0 / fps
	if attacking or _held.size() != skeleton.get_bone_count() or _elapsed >= step:
		_elapsed = fmod(_elapsed, step)
		_held.resize(skeleton.get_bone_count())
		for i in _held.size():
			_held[i] = skeleton.get_bone_pose(i)
	else:
		for i in _held.size():
			skeleton.set_bone_pose(i, _held[i])
