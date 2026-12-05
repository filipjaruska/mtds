extends CanvasLayer
## A roaming NPC's offer. Pick with the card keys or a click. Closes on walking
## away, damage, Esc or timeout. Takes over the trigger and card keys while open.

signal picked(index: int)
signal closed

var offer: Array[StringName] = []
var title := ""
var line := ""
var choose_seconds := 8.0

const SLOT := preload("res://src/entities/events/roaming_npc/trade_slot.tscn")

var _opened_msec := 0
var _done := false
var _last_health := -1

@onready var _cards: HBoxContainer = $Holder/Panel/Column/Cards
@onready var _fill: Control = $Holder/Panel/Column/Bar/Fill

func _ready() -> void:
	InputManager.choosing_card = true
	_opened_msec = Time.get_ticks_msec()
	$Holder/Panel/Column/Title.text = title
	$Holder/Panel/Column/Line.text = line
	show_offer(offer)
	EventManager.health_changed.connect(_on_health_changed)

func show_offer(cards: Array[StringName]) -> void:
	offer = cards
	for child in _cards.get_children():
		child.queue_free()
	for i in range(offer.size()):
		var def := PowerupDefs.get_def(offer[i])
		if def == null:
			continue
		var slot: Control = SLOT.instantiate()
		_cards.add_child(slot)
		var card_box: Control = slot.get_node("CardBox")
		card_box.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				choose(i))
		var view := CardView.create()
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_box.add_child(view)
		view.set_card(def, 1)
		view.set_hotkey(GameSettings.get_action_binding_text("powerup_slot_%d" % (i + 1)))
		slot.get_node("About").text = def.get_type_description()

func _process(_delta: float) -> void:
	var elapsed := (Time.get_ticks_msec() - _opened_msec) / 1000.0
	_fill.anchor_right = clampf(1.0 - elapsed / choose_seconds, 0.0, 1.0)
	if elapsed > choose_seconds:
		close()
		return
	for i in range(mini(offer.size(), 4)):
		if Input.is_action_just_pressed("powerup_slot_%d" % (i + 1)):
			choose(i)

func choose(index: int) -> void:
	if not _done:
		_done = true
		picked.emit(index)

func close() -> void:
	if not is_queued_for_deletion():
		closed.emit()
		queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

func _on_health_changed(player: Node, health: int, _max_health: int) -> void:
	if not player.is_multiplayer_authority():
		return
	if _last_health >= 0 and health < _last_health:
		close()
	_last_health = health

func _exit_tree() -> void:
	InputManager.choosing_card = false
