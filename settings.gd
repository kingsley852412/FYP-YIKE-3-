extends Node

@onready var back_button: Button = $VBoxContainer/BackButton

@onready var musicVolume: HSlider = $VBoxContainer/VBoxContainer/HBoxContainer/musicSlider

@onready var seVolume: HSlider = $VBoxContainer/VBoxContainer/HBoxContainer2/seSlider

@onready var debug_mode_check_button: CheckButton = $VBoxContainer/VBoxContainer/DebugModeCheckButton




# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	back_button.pressed.connect(SceneManager.goto_start_menu)
	debug_mode_check_button.button_pressed = SceneManager.debug_mode
	debug_mode_check_button.toggled.connect(_on_debug_mode_toggled)
	
	


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func _on_back_button_pressed() -> void:
	AudioManager.play_click()


func _on_debug_mode_toggled(toggled_on: bool) -> void:
	SceneManager.debug_mode = toggled_on
	AudioManager.play_click()
