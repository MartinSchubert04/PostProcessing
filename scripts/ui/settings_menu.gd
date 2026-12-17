extends CanvasLayer
## Menú de ajustes. Todo se aplica al instante y se guarda en user://settings.cfg.
## Cada fila de opciones es un HBox/Grid de botones con `metadata/value`.

const PATH := "user://settings.cfg"
const SECTION := "look"

@export var manager: LookManager

@onready var _open_button: Button = %OpenButton
@onready var _panel: Control = %Panel
@onready var _look: Container = %Look
@onready var _character: Container = %Character
@onready var _world: Container = %World
@onready var _fps: Container = %Fps
@onready var _look_options: Control = %LookOptions
@onready var _strength_label: Label = %StrengthLabel
@onready var _strength: HSlider = %Strength
@onready var _strength_value: Label = %StrengthValue
@onready var _twos: CheckButton = %Twos

var _config := ConfigFile.new()

func _ready() -> void:
	_panel.hide()
	_config.load(PATH) # si no existe quedan los valores por defecto: todo original
	_select(_look, _config.get_value(SECTION, "look", "arcane" if _config.get_value(SECTION, "arcane", false) else "original"))
	_select(_character, _config.get_value(SECTION, "character", "original"))
	_select(_world, _config.get_value(SECTION, "world", "original"))
	_select(_fps, _config.get_value(SECTION, "max_fps", 60))
	_twos.button_pressed = _config.get_value(SECTION, "on_twos", true)
	_apply.call_deferred() # en _ready el árbol todavía no deja agregar ni sacar nodos

	for row: Container in [_look, _character, _world, _fps]:
		(row.get_child(0) as Button).button_group.pressed.connect(_on_changed.unbind(1))
	_strength.value_changed.connect(_on_strength_changed)
	_twos.toggled.connect(_on_changed.unbind(1))
	_open_button.pressed.connect(set_open.bind(true))
	%Close.pressed.connect(set_open.bind(false))

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_settings"):
		set_open(not _panel.visible)
		get_viewport().set_input_as_handled()

func set_open(open: bool) -> void:
	_panel.visible = open
	_open_button.visible = not open
	get_tree().paused = open
	if open:
		(_look.get_child(0) as Button).button_group.get_pressed_button().grab_focus()

func _select(row: Container, value: Variant) -> void:
	for button: Button in row.get_children():
		if str(button.get_meta("value")) == str(value):
			button.button_pressed = true
			return
	(row.get_child(0) as Button).button_pressed = true # valor viejo o desconocido

func _value(row: Container) -> Variant:
	return (row.get_child(0) as Button).button_group.get_pressed_button().get_meta("value")

func _strength_key() -> String:
	return "strength_%s" % manager.look

func _on_changed() -> void:
	_apply()
	_config.set_value(SECTION, "look", _value(_look))
	_config.set_value(SECTION, "character", _value(_character))
	_config.set_value(SECTION, "world", _value(_world))
	_config.set_value(SECTION, "max_fps", _value(_fps))
	_config.set_value(SECTION, "on_twos", _twos.button_pressed)
	_save()

func _on_strength_changed(value: float) -> void:
	_strength_value.text = "%d %%" % value
	manager.set_strength(value / 100.0)
	_config.set_value(SECTION, _strength_key(), value / 100.0)
	_save()

func _save() -> void:
	var error := _config.save(PATH)
	if error != OK:
		push_warning("No se pudieron guardar los ajustes: %s" % error_string(error))

func _apply() -> void:
	Engine.max_fps = _value(_fps)
	manager.set_all(StringName(_value(_look)), StringName(_value(_character)), StringName(_value(_world)), _twos.button_pressed)

	var has_look := manager.look != LookManager.ORIGINAL
	if has_look:
		var current := manager.get_look(manager.look)
		var strength: float = _config.get_value(SECTION, _strength_key(), current.strength_default)
		_strength_label.text = current.strength_label
		_strength.set_value_no_signal(strength * 100.0)
		_strength_value.text = "%d %%" % _strength.value
		manager.set_strength(strength)
	# No aplican al look original: se apagan en vez de esconderse para que el panel no salte
	_strength.editable = has_look
	_twos.disabled = not has_look
	_strength.focus_mode = Control.FOCUS_ALL if has_look else Control.FOCUS_NONE
	_twos.focus_mode = _strength.focus_mode
	_look_options.modulate.a = 1.0 if has_look else 0.4
