extends Control
class_name CartridgeOverlay

## Overlay UI for displaying and selecting USB cartridges
## Listens to CartridgeManager and shows cards for each cartridge

@onready var cartridge_list: VBoxContainer = $Panel/Margin/VBox/ScrollContainer/CartridgeList
@onready var no_cartridges_label: Label = $Panel/Margin/VBox/NoCartridgesLabel

const CartridgeCardScene = preload("res://plugins/org.opengamepadui.usbcart/ui/cartridge_card.tscn")

var manager: CartridgeManager

func _ready() -> void:
	# Try to find the manager
	manager = get_node_or_null("/root/Main/PluginManager/org.opengamepadui.usbcart/CartridgeManager")
	if manager:
		manager.cartridges_changed.connect(_update_ui)

	visible = false  # Hidden by default
	_update_ui()

func _update_ui() -> void:
	for child in cartridge_list.get_children():
		child.queue_free()

	if manager == null or manager.active_cartridges.is_empty():
		no_cartridges_label.visible = true
		cartridge_list.visible = false
		return

	no_cartridges_label.visible = false
	cartridge_list.visible = true

	for cart in manager.active_cartridges:
		var card = CartridgeCardScene.instantiate()
		card.setup(cart)
		card.launch_requested.connect(_on_launch_requested)
		cartridge_list.add_child(card)

	# Focus first card for controller navigation
	if cartridge_list.get_child_count() > 0:
		var first_card = cartridge_list.get_child(0)
		first_card.grab_focus()

func show_overlay() -> void:
	visible = true
	_update_ui()

func hide_overlay() -> void:
	visible = false

func _on_launch_requested(cartridge: Cartridge) -> void:
	if manager:
		manager.launch_cartridge(cartridge)
	hide_overlay()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return

	if event.is_action_pressed("ui_cancel"):
		hide_overlay()
