extends HSlider
## Volume slider for one bus.

@export
var bus_name: String

func _ready():
	if AudioServer.get_bus_index(bus_name) == -1:
		editable = false
		visible = false
		return
	value = GameSettings.get_bus_volume(bus_name)
	value_changed.connect(_on_value_changed)

func _on_value_changed(linear: float) -> void:
	GameSettings.set_bus_volume(bus_name, linear)
