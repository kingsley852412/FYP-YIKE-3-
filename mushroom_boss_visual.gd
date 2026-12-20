class_name MushroomBossVisual
extends Node2D
## Temporary non-animated placeholder art for the level-10 mushroom boss.
##
## The real boss art can replace this script later. Until then the boss is a
## simple circle: grey while it is asleep and red while it is awake.

@export var sleeping_color: Color = Color(0.52, 0.54, 0.57, 1.0)
@export var awake_color: Color = Color(0.92, 0.18, 0.16, 1.0)
@export var radius: float = 46.0
@export var outline_width: float = 4.0

var is_awake: bool = false


func _ready() -> void:
	queue_redraw()


## Switches the placeholder between its sleeping (grey) and awake (red) look.
func set_awake(value: bool) -> void:
	if is_awake == value:
		return
	is_awake = value
	queue_redraw()


func _draw() -> void:
	var body_color := awake_color if is_awake else sleeping_color
	var outline_color := Color(1.0, 0.72, 0.68) if is_awake else Color(0.82, 0.84, 0.88)
	draw_circle(Vector2.ZERO, radius, body_color)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, outline_color, outline_width, true)
