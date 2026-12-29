extends Control
## Overlay for one logical cell in level 19 Hazard Bloom.
##
## Terrain is drawn by the level's existing TileMapLayer; this scene only adds
## the small 0/1/2 number label and a separate fire view for value 2. Keeping the
## fire in hazard_fire.tscn lets the animation teammate replace its placeholder
## red sphere with real fire frames without touching grid/answer logic.

const WALL_TEXT_COLOR := Color(0.5, 0.57, 0.65, 0.9)
const VALUE_TEXT_COLOR := Color(0.95, 0.97, 1.0, 1.0)

@onready var value_label: Label = $ValueLabel
@onready var fire = $Fire

var value: int = 1
var _pulse_tween: Tween
var _rest_scale: Vector2


func _ready() -> void:
	_rest_scale = scale
	set_value(value)


## Updates the number only; fire visibility is handled by reset_view/ignite so
## a replay reveal can animate the fire without being reset again.
func set_value(new_value: int) -> void:
	value = new_value
	if value_label == null:
		return
	value_label.text = str(value)
	value_label.add_theme_color_override(
		"font_color", WALL_TEXT_COLOR if value == 0 else VALUE_TEXT_COLOR
	)


## Reset helper: number plus fire state immediately, no animation.
func reset_view(new_value: int) -> void:
	cancel_pulse()
	set_value(new_value)
	fire.reset_fire(value == 2)


## Contamination reveal: update number to 2 and light this cell's fire.
func ignite(duration: float) -> void:
	set_value(2)
	fire.ignite(duration)


## Small pop for the number label — used to draw attention to remaining safe
## cells after a correct -1 answer. Future fire art lives in hazard_fire.tscn.
func play_pulse(duration: float) -> void:
	cancel_pulse()
	pivot_offset = size * 0.5
	scale = _rest_scale * 0.78
	_pulse_tween = create_tween()
	_pulse_tween.tween_property(self, "scale", _rest_scale, duration).set_trans(
		Tween.TRANS_BACK
	).set_ease(Tween.EASE_OUT)
	var running := _pulse_tween
	running.finished.connect(func() -> void:
		if _pulse_tween == running:
			_pulse_tween = null
	)


func cancel_pulse() -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_pulse_tween = null
	if fire != null:
		fire.cancel_animation()
	scale = _rest_scale
	modulate = Color.WHITE
