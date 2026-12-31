extends Node2D
## Visual placeholder for one power cell in level 18.
##
## The level logic owns power values and slot indices. This node only displays
## a value (using the existing TargetBody look and NumberTag) and provides the
## small animation surface the level calls. Future artwork can replace the
## contents of power_cell.tscn while keeping these methods.

@onready var value_label: Label = $NumberTag/TextureRect/Label
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

var power_value: int = 0
var slot_index: int = -1
var home_position: Vector2 = Vector2.ZERO

var _rest_scale: Vector2
var _move_tween: Tween


func _ready() -> void:
	# Remember the placeholder's normal scale so a future pop/scale animation
	# can return to it without guessing the value.
	_rest_scale = scale
	_apply_value()


## Updates the displayed power value.
func set_power(value: int) -> void:
	power_value = value
	if value_label != null:
		_apply_value()


## Puts the cell back at its slot with a fresh value and normal transform.
## Also used by reset and by the level's interrupted-animation cleanup.
func reset_view(at_home_position: Vector2, value: int, index: int) -> void:
	cancel_movement()
	home_position = at_home_position
	slot_index = index
	global_position = at_home_position
	scale = _rest_scale
	rotation = 0.0
	modulate = Color.WHITE
	power_value = value
	_apply_value()
	if sprite != null:
		sprite.play("default")
	visible = true


## Starts a movement tween and returns it so the level can move two cells in
## parallel, or await it for a single move. Replaces artwork here later if the
## animation teammate wants a different transition.
func move_to(target_global_position: Vector2, duration: float, transition: Tween.TransitionType = Tween.TRANS_SINE, easing: Tween.EaseType = Tween.EASE_IN_OUT) -> Tween:
	cancel_movement()
	_move_tween = create_tween()
	_move_tween.tween_property(self, "global_position", target_global_position, duration).set_trans(transition).set_ease(easing)
	var running := _move_tween
	running.finished.connect(func() -> void:
		if _move_tween == running:
			_move_tween = null
	)
	return running


## Stops only this cell's movement tween; state is restored by reset_view().
func cancel_movement() -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_move_tween = null


func _apply_value() -> void:
	value_label.text = str(power_value)
