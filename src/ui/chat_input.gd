extends Control
class_name ChatInput
## Chat field above your player: Enter opens and sends, Esc closes.
## Gameplay input is muted while typing.

const FIELD_WIDTH := 210.0
const ABOVE_PLAYER := 96.0

## PlayerUI's owner: ChatInput -> PlayerUI -> PlayerCamera -> CameraComponent -> Player.
@onready var player: Node2D = get_node("../../../..")

@onready var _field: LineEdit = $Field

var _open := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.max_length = ChatRules.MAX_LENGTH
	_field.visible = false
	_field.text_submitted.connect(_on_submitted)
	_field.focus_exited.connect(_close)
	_field.gui_input.connect(_on_field_input)

func _exit_tree() -> void:
	if _open:
		ChatManager.set_typing(false)

func _input(event: InputEvent) -> void:
	if _open or not event.is_action_pressed("chat") or event.is_echo():
		return
	if not player.is_multiplayer_authority() or not GameManager.is_state(GameManager.GameState.PLAYING) or InputManager.menu_open:
		return
	_open = true
	_field.text = ""
	_field.visible = true
	_field.grab_focus()
	ChatManager.set_typing(true)
	# Keep this Enter press from submitting the empty field.
	get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if not _open:
		return
	if not GameManager.is_state(GameManager.GameState.PLAYING):
		_close()
		return
	var screen := player.get_global_transform_with_canvas().origin
	_field.position = screen + Vector2(-FIELD_WIDTH * 0.5, -ABOVE_PLAYER)

func _on_submitted(text: String) -> void:
	ChatManager.send(text)
	_close()

func _on_field_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_close()
		_field.accept_event()

func _close() -> void:
	if not _open:
		return
	_open = false
	_field.visible = false
	_field.release_focus()
	ChatManager.set_typing(false)

func is_open() -> bool:
	return _open
