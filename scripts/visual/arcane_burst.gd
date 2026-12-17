extends MeshInstance3D
## Chispazo dibujado: avanza cuadro por cuadro y se borra solo.

const FPS := 15.0
const FRAMES := 5

var _time := 0.0

func _ready() -> void:
	set_instance_shader_parameter("seed", randf() * 50.0)

func _process(delta: float) -> void:
	_time += delta
	var frame := floorf(_time * FPS)
	if frame >= FRAMES:
		queue_free()
		return
	set_instance_shader_parameter("frame", frame)
