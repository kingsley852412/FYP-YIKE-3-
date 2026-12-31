extends SceneTree
## Camera keys must not move the GameMapScene while player code/animations run.

var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func send_key(keycode: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = pressed
	Input.parse_input_event(event)


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 18

	var level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	var game = level.game_map_scene
	level.code_text_edit.release_focus()

	# Camera panning and zooming still work when no code is running.
	var before_idle: Vector2 = game.position
	send_key(KEY_D, true)
	await process_frame
	await process_frame
	var moved_while_idle: bool = not game.position.is_equal_approx(before_idle)
	check(moved_while_idle, "camera pan still works while the level is idle")
	var before_zoom: Vector2 = game.scale
	send_key(KEY_E, true)
	await process_frame
	await process_frame
	send_key(KEY_E, false)
	check(not game.scale.is_equal_approx(before_zoom), "camera zoom still works while the level is idle")

	# Submitting with a moved camera behaves like R: the 0.4s reset tween runs
	# first, and the code only starts after the camera is back to its initial
	# position and scale.
	level.code_text_edit.text = level.DEBUG_CODE_TEXT[18]
	level.submit_button.pressed.emit()
	check(level.is_resetting_camera, "submit starts a camera reset when the view is moved")
	check(not game.compiler.is_running, "code waits until the camera reset has finished")
	var start_deadline := Time.get_ticks_msec() + 3000
	while not game.compiler.is_running and Time.get_ticks_msec() < start_deadline:
		await process_frame
	check(game.compiler.is_running, "code starts after the camera reset finishes")
	check(game.position.is_equal_approx(level.initial_map_position), "submit resets the panned camera position")
	check(game.scale.is_equal_approx(level.initial_map_scale), "submit resets the zoomed camera scale")
	check(not level.is_resetting_camera, "camera reset flag is cleared before execution")

	# From this point the compiler is running, so _process must ignore camera keys.
	var pan_start: Vector2 = game.position
	var scale_start: Vector2 = game.scale
	await process_frame
	await process_frame
	level._process(0.5)
	check(game.position.is_equal_approx(pan_start), "D key does not pan GameMapScene while code runs")
	check(game.scale.is_equal_approx(scale_start), "zoom scale is unchanged while code runs")

	# R must not start a camera-reset tween while code is running either.
	send_key(KEY_R, true)
	await process_frame
	check(not level.is_resetting_camera, "R does not start camera reset while code runs")
	await process_frame
	check(game.position.is_equal_approx(pan_start), "R leaves the map still while code runs")
	send_key(KEY_R, false)
	send_key(KEY_D, false)

	# Let the actual robot.merge animation finish without camera interference.
	Engine.time_scale = 20.0
	var deadline := Time.get_ticks_msec() + 20000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	Engine.time_scale = 1.0
	check(not game.compiler.is_running, "debug merge run finishes")
	check(game.status_message == "COMPLETED", "merge level still completes correctly")

	# Once execution is over, camera input should work again.
	var before_after_run: Vector2 = game.position
	send_key(KEY_D, true)
	await process_frame
	await process_frame
	check(not game.position.is_equal_approx(before_after_run), "camera pan is available again after execution")
	send_key(KEY_D, false)

	level.queue_free()
	await process_frame
	await process_frame
	scene_manager.selected_level = 1
	print("Camera execution-lock tests: %d failures" % failures)
	quit(1 if failures else 0)
