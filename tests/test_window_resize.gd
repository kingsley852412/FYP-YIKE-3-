extends SceneTree
## Run with: godot --headless --path . --script tests/test_window_resize.gd

var failures: int = 0
var level


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func approx(a: Vector2, b: Vector2) -> bool:
	return a.is_equal_approx(b)


func reset_window(window, original_position: Vector2, original_size: Vector2) -> void:
	window.position = original_position
	window.size = original_size
	window.is_dragging = false
	window.is_resizing = false
	window._active_resize_corner = 0


func _run() -> void:
	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	# Godot arranges the controls in a hidden window only once it is shown.
	level.hint_window.show()
	await process_frame
	await process_frame
	await process_frame

	for window in [level.code_window, level.output_window, level.hint_window]:
		var label: String = str(window.name)
		check(window.top_left_resize_handle != null, label + " has a top-left resize handle")
		check(window.bottom_left_resize_handle != null, label + " has a bottom-left resize handle")
		check(window.resize_handle != null, label + " keeps its bottom-right resize handle")
		check(not window.has_node("TopRightResizeHandle"), label + " has no top-right resize handle")

		var window_rect: Rect2 = window.get_global_rect()
		var tl_rect: Rect2 = window.top_left_resize_handle.get_global_rect()
		var bl_rect: Rect2 = window.bottom_left_resize_handle.get_global_rect()
		var br_rect: Rect2 = window.resize_handle.get_global_rect()
		check(tl_rect.size == Vector2(16, 16), label + " top-left handle is 16x16")
		check(tl_rect.position.is_equal_approx(window_rect.position), label + " top-left handle is at the top-left corner")
		check(bl_rect.position.is_equal_approx(Vector2(window_rect.position.x, window_rect.end.y - 16.0)),
			label + " bottom-left handle is at the bottom-left corner")
		check(br_rect.position.is_equal_approx(Vector2(window_rect.end.x - 16.0, window_rect.end.y - 16.0)),
			label + " bottom-right handle is at the bottom-right corner")
		check(window.top_left_resize_handle.mouse_default_cursor_shape == 12, label + " top-left cursor is diagonal resize")
		check(window.bottom_left_resize_handle.mouse_default_cursor_shape == 11, label + " bottom-left cursor is diagonal resize")
		check(window.resize_handle.mouse_default_cursor_shape == 12, label + " bottom-right cursor is diagonal resize")

		# Enum order: NONE=0, TOP_LEFT=1, BOTTOM_LEFT=2, BOTTOM_RIGHT=3.
		check(window._get_resize_corner_at(tl_rect.get_center()) == 1, label + " top-left hit test")
		check(window._get_resize_corner_at(bl_rect.get_center()) == 2, label + " bottom-left hit test")
		check(window._get_resize_corner_at(br_rect.get_center()) == 3, label + " bottom-right hit test")
		var close_center: Vector2 = window.close_button.get_global_rect().get_center()
		check(window._get_resize_corner_at(close_center) == 0, label + " top-right close corner is not a resize handle")
		var title_center: Vector2 = window.title_bar.get_global_rect().get_center()
		check(window._get_resize_corner_at(title_center) == 0, label + " title bar remains a drag area")

		var original_position: Vector2 = window.position
		var original_size: Vector2 = window.size
		var original_right: float = original_position.x + original_size.x
		var original_bottom: float = original_position.y + original_size.y
		var mouse := Vector2(300.0, 300.0)

		# Top-left grows toward the top-left; bottom/right edges stay fixed.
		reset_window(window, original_position, original_size)
		window._begin_resize(1, mouse)
		window._update_resize(mouse + Vector2(-40.0, -20.0))
		check(approx(window.position, original_position + Vector2(-40.0, -20.0)), label + " top-left grows position")
		check(approx(window.size, original_size + Vector2(40.0, 20.0)), label + " top-left grows size")
		check(is_equal_approx(window.position.x + window.size.x, original_right), label + " top-left keeps right edge")
		check(is_equal_approx(window.position.y + window.size.y, original_bottom), label + " top-left keeps bottom edge")

		# Bottom-left grows toward the bottom-left; top/right edges stay fixed.
		reset_window(window, original_position, original_size)
		window._begin_resize(2, mouse)
		window._update_resize(mouse + Vector2(-30.0, 25.0))
		check(approx(window.position, original_position + Vector2(-30.0, 0.0)), label + " bottom-left moves left only")
		check(approx(window.size, original_size + Vector2(30.0, 25.0)), label + " bottom-left grows size")
		check(is_equal_approx(window.position.x + window.size.x, original_right), label + " bottom-left keeps right edge")
		check(is_equal_approx(window.position.y, original_position.y), label + " bottom-left keeps top edge")

		# Bottom-right keeps the original behavior: position fixed, size grows.
		reset_window(window, original_position, original_size)
		window._begin_resize(3, mouse)
		window._update_resize(mouse + Vector2(50.0, 30.0))
		check(approx(window.position, original_position), label + " bottom-right does not move")
		check(approx(window.size, original_size + Vector2(50.0, 30.0)), label + " bottom-right grows size")

		# Left-side shrinking never moves past min size: the opposite edge stays anchored.
		reset_window(window, original_position, original_size)
		window._begin_resize(2, mouse)
		window._update_resize(mouse + Vector2(5000.0, 5000.0))
		check(is_equal_approx(window.size.x, window.min_size.x), label + " bottom-left clamps min width")
		check(is_equal_approx(window.size.y, window.max_size.y), label + " bottom-left clamps max height")
		check(is_equal_approx(window.position.x + window.size.x, original_right), label + " min-clamped bottom-left keeps right edge")
		check(is_equal_approx(window.position.y, original_position.y), label + " min-clamped bottom-left keeps top edge")

		reset_window(window, original_position, original_size)
		window._begin_resize(1, mouse)
		window._update_resize(mouse + Vector2(5000.0, 5000.0))
		check(is_equal_approx(window.position.x + window.size.x, original_right), label + " min-clamped top-left keeps right edge")
		check(is_equal_approx(window.position.y + window.size.y, original_bottom), label + " min-clamped top-left keeps bottom edge")

		reset_window(window, original_position, original_size)
		window._begin_resize(1, mouse)
		window._update_resize(mouse + Vector2(-5000.0, -5000.0))
		check(approx(window.size, window.max_size), label + " top-left clamps max size")
		check(is_equal_approx(window.position.x + window.size.x, original_right), label + " max-clamped top-left keeps right edge")
		check(is_equal_approx(window.position.y + window.size.y, original_bottom), label + " max-clamped top-left keeps bottom edge")

		# Releasing the mouse ends the resize state.
		reset_window(window, original_position, original_size)
		window._begin_resize(1, mouse)
		check(window.is_resizing, label + " begins resizing")
		window._active_resize_corner = 0
		window.is_resizing = false
		reset_window(window, original_position, original_size)

	level.queue_free()
	await process_frame
	await process_frame
	print("Window resize tests: %d failures" % failures)
	quit(1 if failures else 0)
