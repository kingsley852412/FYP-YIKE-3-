extends Node2D

## Placeholder visual for one training or query object in the Probability Bucket demo.
## Art can be replaced without changing the level: colour, shape and size
## below are also the sample's visible data.

const PIECE_COLORS: Dictionary = {
	"red": Color(1.0, 0.32, 0.39, 1.0),
	"blue": Color(0.20, 0.72, 1.0, 1.0),
	"yellow": Color(1.0, 0.80, 0.27, 1.0),
	"unknown": Color(0.55, 0.55, 0.55, 1.0),
}
const QUERY_LABEL_COLOR := Color(0.78, 0.86, 0.94, 0.94)
const WRONG_MARK_COLOR := Color(1.0, 0.76, 0.27, 1.0)
const QUERY_LABEL_SIZE: int = 11
const SMALL_RADIUS: float = 12.0
const LARGE_RADIUS: float = 19.0
const TRIANGLE_RATIO: float = 1.18
const SQUARE_RATIO: float = 0.93

var piece_color_name: String = "red"
var piece_shape: String = "circle"
var piece_size: String = "small"
var home_position: Vector2 = Vector2.ZERO
## Zero for training objects. Query objects use their one-based query number
## so the player can match each grey silhouette to robot.classify(index, ...).
var query_number: int = 0
var show_wrong_mark: bool = false:
	set(value):
		show_wrong_mark = value
		queue_redraw()

## 0 is the normal vivid colour; 1 is the desaturated, darker "greying out"
## used while this piece is not part of the evidence being demonstrated.
var dim_amount: float = 0.0:
	set(value):
		dim_amount = clampf(value, 0.0, 1.0)
		queue_redraw()


func configure(color_name: String, shape_name: String, size_name: String) -> void:
	piece_color_name = color_name
	piece_shape = shape_name
	piece_size = size_name
	queue_redraw()


func _base_radius() -> float:
	return LARGE_RADIUS if piece_size == "large" else SMALL_RADIUS


func _triangle_points(radius: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, -radius),
		Vector2(radius * 0.8660254, radius * 0.5),
		Vector2(-radius * 0.8660254, radius * 0.5),
	])


func _paint_color() -> Color:
	var base: Color = PIECE_COLORS.get(piece_color_name, Color.WHITE)
	var desaturated: float = lerpf(base.s, base.s * 0.14, dim_amount)
	var darkened: float = lerpf(base.v, base.v * 0.40, dim_amount)
	return Color.from_hsv(base.h, desaturated, darkened, 1.0)


func _caption_text() -> String:
	if query_number <= 0:
		return ""
	if show_wrong_mark:
		return "Q%d !" % query_number
	return "Q%d" % query_number


func _draw_query_caption() -> void:
	var font: Font = ThemeDB.fallback_font
	var caption: String = _caption_text()
	if caption.is_empty():
		return
	var width: float = font.get_string_size(
		caption, HORIZONTAL_ALIGNMENT_LEFT, -1, QUERY_LABEL_SIZE
	).x
	var baseline := Vector2(-width * 0.5, _base_radius() + 27.0)
	var color := WRONG_MARK_COLOR if show_wrong_mark else QUERY_LABEL_COLOR
	draw_string(font, baseline, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, QUERY_LABEL_SIZE, color)


func _draw() -> void:
	var radius: float = _base_radius()
	var paint: Color = _paint_color()
	var ink := Color(0.035, 0.055, 0.085, 0.92)
	match piece_shape:
		"circle":
			draw_circle(Vector2(0.0, 2.0), radius + 1.5, ink)
			draw_circle(Vector2.ZERO, radius, paint)
			draw_arc(Vector2.ZERO, radius - 1.0, PI * 1.08, PI * 1.72, 12,
				Color(1.0, 1.0, 1.0, 0.28 + 0.20 * (1.0 - dim_amount)), 1.6, true)
		"square":
			var half: float = radius * SQUARE_RATIO
			draw_rect(Rect2(-half - 1.5, -half + 0.5, (half + 1.5) * 2.0, (half + 1.5) * 2.0), ink)
			draw_rect(Rect2(-half, -half, half * 2.0, half * 2.0), paint)
			draw_rect(Rect2(-half + 3.0, -half + 3.0, half * 0.75, half * 0.17),
				Color(1.0, 1.0, 1.0, 0.24 + 0.16 * (1.0 - dim_amount)))
		_:
			var points: PackedVector2Array = _triangle_points(radius * TRIANGLE_RATIO)
			draw_colored_polygon(points, paint)
			var shine := PackedVector2Array([
				Vector2(-radius * 0.20, -radius * 0.74),
				Vector2(radius * 0.19, -radius * 0.02),
				Vector2(-radius * 0.38, -radius * 0.04),
			])
			draw_colored_polygon(shine, Color(1.0, 1.0, 1.0, 0.14 + 0.12 * (1.0 - dim_amount)))
			var outline := PackedVector2Array([points[0], points[1], points[2], points[0]])
			draw_polyline(outline, ink, 1.8, true)
	_draw_query_caption()
