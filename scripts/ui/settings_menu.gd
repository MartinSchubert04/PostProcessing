extends CanvasLayer
## Menú de ajustes. Todo se aplica al instante y se guarda en user://settings.cfg.

const PATH := "user://settings.cfg"
const SECTION := "look"

@export var arcane_style: ArcaneStyle

@onready var _open_button: Button = %OpenButton
@onready var _panel: Control = %Panel
@onready var _original: Button = %Original
@onready var _arcane: Button = %Arcane
@onready var _arcane_options: Control = %ArcaneOptions
@onready var _paint: HSlider = %Paint
@onready var _paint_value: Label = %PaintValue
@onready var _twos: CheckButton = %Twos

var _config := ConfigFile.new()

func _ready() -> void:
	_panel.hide()
	_config.load(PATH) # si no existe quedan los valores por defecto: look original
	_paint.value = _config.get_value(SECTION, "paint", 0.7) * 100.0
	_twos.button_pressed = _config.get_value(SECTION, "on_twos", true)
	var use_arcane: bool = _config.get_value(SECTION, "arcane", false)
	(_arcane if use_arcane else _original).button_pressed = true
	_apply()

	# Se conecta después de cargar, para no guardar mientras se arma
	_arcane.toggled.connect(_on_changed.unbind(1))
	_paint.value_changed.connect(_on_changed.unbind(1))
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
		(_arcane if _arcane.button_pressed else _original).grab_focus()

func _on_changed() -> void:
	_apply()
	_config.set_value(SECTION, "arcane", _arcane.button_pressed)
	_config.set_value(SECTION, "paint", _paint.value / 100.0)
	_config.set_value(SECTION, "on_twos", _twos.button_pressed)
	var error := _config.save(PATH)
	if error != OK:
		push_warning("No se pudieron guardar los ajustes: %s" % error_string(error))

func _apply() -> void:
	arcane_style.paint = _paint.value / 100.0
	arcane_style.on_twos = _twos.button_pressed
	arcane_style.enabled = _arcane.button_pressed
	_paint_value.text = "%d %%" % _paint.value
	# Estas opciones solo existen en Arcane: se apagan en vez de esconderse para que el panel no salte
	_paint.editable = arcane_style.enabled
	_twos.disabled = not arcane_style.enabled
	_paint.focus_mode = Control.FOCUS_ALL if arcane_style.enabled else Control.FOCUS_NONE
	_twos.focus_mode = _paint.focus_mode
	_arcane_options.modulate.a = 1.0 if arcane_style.enabled else 0.4
