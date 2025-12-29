extends PanelContainer
class_name CartridgeCard

## UI card for displaying a single cartridge
## Shows cartridge metadata and emits launch requests

signal launch_requested(cartridge: Cartridge)

@onready var icon: TextureRect = $Margin/HBox/Icon
@onready var name_label: Label = $Margin/HBox/VBox/NameLabel
@onready var platform_label: Label = $Margin/HBox/VBox/PlatformLabel
@onready var launch_button: Button = $Margin/HBox/LaunchButton

var cartridge: Cartridge

func _ready() -> void:
	if launch_button:
		launch_button.pressed.connect(_on_launch_pressed)

func setup(cart: Cartridge) -> void:
	cartridge = cart

	name_label.text = cart.name
	platform_label.text = cart.platform.capitalize()

	if FileAccess.file_exists(cart.artwork_path):
		var image = Image.load_from_file(cart.artwork_path)
		if image:
			icon.texture = ImageTexture.create_from_image(image)
	else:
		var icon_path := cart.get_icon_path()
		if FileAccess.file_exists(icon_path):
			icon.texture = load(icon_path)

func _on_launch_pressed() -> void:
	if cartridge:
		launch_requested.emit(cartridge)
