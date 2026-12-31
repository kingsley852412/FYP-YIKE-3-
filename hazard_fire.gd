extends Node2D
## Placeholder fire sprite for level 19 Hazard Bloom.
##
## Currently a simple red sphere drawn procedurally. The grid logic only calls
## reset_fire() / ignite() / cancel_animation(), so future artwork can replace
## this scene with an AnimatedSprite2D fire (or any effect) and keep the API.
## The node is intentionally separate from the tile: the tile is terrain, the
## fire is the hazard marker drawn over it.

## Radius of the red sphere in this scene's local pixels.
@export var sphere_radius: float = 25.0

var is_active: bool = false
var _pulse_tween: Tween


func _ready() -> void:
	visible = false


func _draw() -> void:
	if not is_active:
		return
	var radius: float = sphere_radius
	# Soft outer glow, red body, orange inner body, and a small bright highlight
	# combine into a sphere-like placeholder without external art.
	draw_circle(Vector2.ZERO, radius * 1.28, Color(1.0, 0.22, 0.10, 0.16))
	draw_circle(Vector2.ZERO, radius, Color(0.93, 0.16, 0.10, 1.0))
	draw_circle(Vector2(-radius * 0.10, -radius * 0.10), radius * 0.79, Color(1.0, 0.33, 0.18, 1.0))
	draw_circle(Vector2(-radius * 0.30, -radius * 0.32), radius * 0.36, Color(1.0, 0.72, 0.48, 0.95))


## Shows or hides fire immediately, cancelling any playing pulse.
func reset_fire(active: bool) -> void:
	cancel_animation()
	is_active = active
	visible = active
	queue_redraw()


## Reveals the fire with a small pop. Called for sources at minute 0 and for
## newly contaminated safe cells in later replay waves.
func ignite(duration: float) -> void:
	cancel_animation()
	is_active = true
	visible = true
	scale = Vector2(0.35, 0.35)
	queue_redraw()
	_pulse_tween = create_tween()
	_pulse_tween.tween_property(self, "scale", Vector2.ONE, duration).set_trans(
		Tween.TRANS_BACK
	).set_ease(Tween.EASE_OUT)
	var running := _pulse_tween
	running.finished.connect(func() -> void:
		if _pulse_tween == running:
			_pulse_tween = null
	)


## Stops a pop without changing whether the fire is lit.
func cancel_animation() -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_pulse_tween = null
	scale = Vector2.ONE
