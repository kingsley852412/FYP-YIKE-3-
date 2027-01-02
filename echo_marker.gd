extends Node2D
## View-only placeholder for one sample or query on the KNN board.
##
## The level owns the data and decides what this marker is allowed to show.
## Future art can replace the child AnimatedSprite2D or the vector frames drawn
## below without changing grading, voting or the level's animation API.
##
## Class is encoded with BOTH colour and shape (no letter badges):
##   survivor echo   -> teal circle, the original Human sprite
##   corrupted decoy -> magenta diamond, the same sprite with a hue tint
## Query markers stay as a dark "?" silhouette until their prediction is accepted.
## A revealed mistake shows the true class with an amber ring and a "!".

const SURVIVOR_COLOR := Color(0.25, 0.92, 0.83, 1.0)
const DECOY_COLOR := Color(0.97, 0.43, 0.86, 1.0)
const UNKNOWN_COLOR := Color(0.48, 0.59, 0.70, 0.95)
const AMBER_COLOR := Color(1.0, 0.78, 0.30, 1.0)
const BACKING_COLOR := Color(0.035, 0.070, 0.105, 0.96)

const SURVIVOR_TINT := Color(0.58, 1.0, 0.94, 1.0)
const DECOY_TINT := Color(1.0, 0.42, 0.90, 1.0)

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var glyph: Label = $GlyphLabel

var _rest_scale: Vector2 = Vector2.ONE
var _tween: Tween
var _truth_tween: Tween
var _truth_from_color: Color = Color.TRANSPARENT
var _truth_to_color: Color = Color.TRANSPARENT
var _truth_from_tint: Color = Color.WHITE
var _truth_to_tint: Color = Color.WHITE
var _truth_target_class: int = 0
var _ring_color: Color = Color.TRANSPARENT
## 0 = circle, 1 = diamond, -1 = still unknown (dashed neutral ring).
var _class_shape: int = -1
var _is_query: bool = false
var _revealed_mismatch: bool = false


func _ready() -> void:
	_rest_scale = scale
	clear_marker()


## Hides the view until the level positions and fills it in.
func clear_marker() -> void:
	_kill_tween()
	visible = false
	_ring_color = Color.TRANSPARENT
	_class_shape = -1
	_is_query = false
	_revealed_mismatch = false
	glyph.visible = false
	sprite.visible = false
	queue_redraw()


## Shows one of the 32 labelled samples. The class is its training label.
func show_sample(class_id: int) -> void:
	_kill_tween()
	visible = true
	_is_query = false
	_revealed_mismatch = false
	_class_shape = class_id
	_ring_color = _class_color(class_id)
	_show_sprite(class_id)
	glyph.visible = false
	queue_redraw()


## Shows a query that has not been classified by the player yet.
func show_unknown_query() -> void:
	_kill_tween()
	visible = true
	_is_query = true
	_revealed_mismatch = false
	_class_shape = -1
	_ring_color = UNKNOWN_COLOR
	sprite.visible = false
	glyph.text = "?"
	glyph.add_theme_color_override("font_color", Color(0.82, 0.88, 0.94, 1.0))
	glyph.visible = true
	queue_redraw()


## Keeps the accepted KNN prediction visible as a ring of the predicted class.
func show_prediction(class_id: int) -> void:
	_kill_tween()
	visible = true
	_is_query = true
	_revealed_mismatch = false
	_class_shape = class_id
	_ring_color = _class_color(class_id)
	_show_sprite(class_id)
	glyph.visible = false
	queue_redraw()


## Final reveal only: swap the marker to its ground-truth class. If KNN got it
## wrong, the amber ring and "!" mark the mismatch without relying on the two
## class hues being distinguishable from each other.
func show_revealed_truth(truth_class: int, was_wrong: bool) -> void:
	_kill_tween()
	visible = true
	_is_query = true
	_revealed_mismatch = was_wrong
	_class_shape = truth_class
	_ring_color = AMBER_COLOR if was_wrong else _class_color(truth_class)
	_show_sprite(truth_class)
	glyph.text = "!"
	glyph.add_theme_color_override("font_color", AMBER_COLOR)
	glyph.visible = was_wrong
	queue_redraw()


## Wrong-submission feedback only: keep the predicted look while the neighbour
## evidence appears, then morph its colours to the actual ground-truth class.
## The marker adopts that class's full shape/tint at the end of the morph.
func tween_to_truth(truth_class: int, duration: float) -> void:
	_kill_pulse_tween()
	if _truth_tween != null and _truth_tween.is_valid():
		_truth_tween.kill()
	_truth_tween = null
	visible = true
	_is_query = true
	_revealed_mismatch = false
	glyph.visible = false
	_truth_target_class = truth_class
	_truth_to_color = SURVIVOR_COLOR if truth_class == 0 else DECOY_COLOR
	_truth_to_tint = SURVIVOR_TINT if truth_class == 0 else DECOY_TINT
	_truth_from_color = _ring_color
	_truth_from_tint = sprite.modulate
	# On the special query a wrong KNN submission can already show the truth.
	# There is no colour change to morph, so give it the same-scale pulse.
	if _ring_color.is_equal_approx(_truth_to_color) and sprite.modulate.is_equal_approx(_truth_to_tint):
		_finish_truth_transition()
		pulse(duration)
		return
	if duration <= 0.0:
		_finish_truth_transition()
		return
	var running := create_tween()
	_truth_tween = running
	running.tween_method(_apply_truth_transition, 0.0, 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	running.finished.connect(func() -> void:
		if _truth_tween == running:
			_truth_tween = null
			_finish_truth_transition()
	)


func _apply_truth_transition(progress: float) -> void:
	_ring_color = _truth_from_color.lerp(_truth_to_color, progress)
	if sprite.visible:
		sprite.modulate = _truth_from_tint.lerp(_truth_to_tint, progress)
	queue_redraw()


func _finish_truth_transition() -> void:
	_ring_color = _truth_to_color
	sprite.modulate = _truth_to_tint
	_class_shape = _truth_target_class
	_revealed_mismatch = false
	glyph.visible = false
	queue_redraw()


## Called by the level when the scaled morph timer ends. It is idempotent, so
## it is safe if the tween happened to finish first.
func finish_truth_tween() -> void:
	if _truth_tween != null:
		if _truth_tween.is_valid():
			_truth_tween.kill()
		_truth_tween = null
	_finish_truth_transition()


## Small scale pop used when a prediction is accepted or truth is revealed.
func pulse(duration: float) -> void:
	_kill_pulse_tween()
	if duration <= 0.0:
		return
	scale = _rest_scale * 0.84
	_tween = create_tween()
	_tween.tween_property(self, "scale", _rest_scale * 1.16, duration * 0.52).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "scale", _rest_scale, duration * 0.48).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var running := _tween
	running.finished.connect(func() -> void:
		if _tween == running:
			_tween = null
	)


## Stops only the scale tween; the level decides what the marker should show.
func cancel_pulse() -> void:
	_kill_tween()


func _kill_pulse_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	scale = _rest_scale


func _kill_tween() -> void:
	_kill_pulse_tween()
	if _truth_tween != null and _truth_tween.is_valid():
		_truth_tween.kill()
	_truth_tween = null


func _show_sprite(class_id: int) -> void:
	sprite.visible = true
	sprite.modulate = SURVIVOR_TINT if class_id == 0 else DECOY_TINT
	sprite.play("default")


func _class_color(class_id: int) -> Color:
	return SURVIVOR_COLOR if class_id == 0 else DECOY_COLOR


func _draw() -> void:
	if _ring_color.a <= 0.0:
		return
	if _class_shape == -1:
		# Dashed neutral ring: this query is still unclassified.
		for index in range(14):
			var start_angle: float = float(index) * TAU / 14.0 + 0.06
			var end_angle: float = float(index + 1) * TAU / 14.0 - 0.06
			draw_arc(Vector2.ZERO, 13.5, start_angle, end_angle, 5, _ring_color, 2.0, true)
		return

	var radius: float = 14.8 if _is_query else 12.8
	var line_width: float = 2.5 if _is_query else 2.0
	var fill_color := BACKING_COLOR
	if _class_shape == 0:
		draw_circle(Vector2.ZERO, radius, fill_color)
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, _ring_color, line_width, true)
		if _revealed_mismatch:
			draw_arc(Vector2.ZERO, radius + 2.4, -PI * 0.15, PI * 1.15, 24, Color(AMBER_COLOR, 0.85), 2.0, true)
	else:
		var outer := _diamond(radius)
		draw_colored_polygon(outer, fill_color)
		draw_polyline(_closed(outer), _ring_color, line_width, true)
		# A small inner diamond gives the decoy frame a second, non-colour cue.
		var inner := _diamond(radius - 3.0)
		draw_polyline(_closed(inner), Color(_ring_color, 0.55), 1.0, true)


func _diamond(radius: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, -radius),
		Vector2(radius, 0.0),
		Vector2(0.0, radius),
		Vector2(-radius, 0.0),
	])


func _closed(points: PackedVector2Array) -> PackedVector2Array:
	var result := points.duplicate()
	result.append(points[0])
	return result
