class_name MushroomSneakHud
extends Control
## Compact 30-step sleep timeline for the mushroom boss.
##
## The schedule is owned by the level script / Godot; this control only draws
## a copy for the player. The written instructions live in the HintLabel.

const AWAKE_COLOR := Color(0.88, 0.25, 0.22, 1.0)
const ASLEEP_COLOR := Color(0.43, 0.48, 0.55, 1.0)
const CELL_SIZE := Vector2(22.0, 24.0)
const CELL_GAP := 2.0
const GRID_LEFT := 6.0
const GRID_TOP := 5.0
const WINDOW_OUTLINE_COLOR := Color(1.0, 0.90, 0.50, 1.0)
const PLAYHEAD_COLOR := Color(1.0, 1.0, 1.0, 1.0)

var awake: Array[bool] = []
var window_start: int = -1
var window_length: int = 0
var playhead: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


## Replaces the displayed timeline with the fresh Godot-owned schedule.
func set_schedule(values: Array[bool]) -> void:
	awake = values.duplicate()
	clear_highlight()
	queue_redraw()


## Marks the window that the player is currently trying to sneak through.
func set_highlight(start: int, length: int) -> void:
	window_start = start
	window_length = length
	queue_redraw()


func set_playhead(index: int) -> void:
	playhead = index
	queue_redraw()


func clear_highlight() -> void:
	window_start = -1
	window_length = 0
	playhead = -1
	queue_redraw()


func _cell_rect(index: int) -> Rect2:
	return Rect2(
		Vector2(GRID_LEFT + float(index) * (CELL_SIZE.x + CELL_GAP), GRID_TOP),
		CELL_SIZE
	)


func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO, size)
	draw_rect(bounds, Color(0.055, 0.075, 0.11, 0.96), true)
	draw_rect(bounds.grow(-0.75), Color(0.42, 0.50, 0.62, 0.9), false, 1.5)

	for index in range(awake.size()):
		var rect := _cell_rect(index)
		var is_awake: bool = awake[index]
		draw_rect(rect, AWAKE_COLOR if is_awake else ASLEEP_COLOR, true)
		draw_rect(rect, Color(0.06, 0.08, 0.12, 1.0), false, 1.0)
		draw_string(
			ThemeDB.fallback_font,
			Vector2(rect.position.x, rect.position.y + CELL_SIZE.y + 12.0),
			str(index),
			HORIZONTAL_ALIGNMENT_CENTER,
			CELL_SIZE.x,
			10,
			Color(0.76, 0.82, 0.90)
		)

	if window_start >= 0:
		for offset in range(window_length):
			var index := window_start + offset
			if index < 0 or index >= awake.size():
				continue
			draw_rect(_cell_rect(index).grow(1.2), WINDOW_OUTLINE_COLOR, false, 1.8)

	if playhead >= 0 and playhead < awake.size():
		draw_rect(_cell_rect(playhead).grow(2.8), PLAYHEAD_COLOR, false, 2.5)
