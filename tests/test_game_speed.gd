extends SceneTree
## GameSpeed state, Level toggle button, execution lock, and cross-level persistence.

var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func _open_level(level_number: int):
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = level_number
	var level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.25).timeout
	return level


func _run() -> void:
	var game_speed = root.get_node("GameSpeed")
	check(game_speed.get_speed_multiplier() == 1, "speed starts at 1x")
	check(is_equal_approx(game_speed.get_scaled_duration(0.6), 0.6), "1x keeps the base duration")

	game_speed.cycle_speed_multiplier()
	check(game_speed.get_speed_multiplier() == 2, "first cycle selects 2x")
	check(is_equal_approx(game_speed.get_scaled_duration(0.6), 0.3), "2x halves the duration")

	game_speed.cycle_speed_multiplier()
	check(game_speed.get_speed_multiplier() == 3, "second cycle selects 3x")
	check(is_equal_approx(game_speed.get_scaled_duration(0.6), 0.2), "3x divides the duration by three")

	game_speed.cycle_speed_multiplier()
	check(game_speed.get_speed_multiplier() == 1, "third cycle returns to 1x")

	var level = await _open_level(1)
	var button: Button = level.speed_button
	check(button.get_parent() == level.exit_button.get_parent(), "speed button shares Exit's top-row container")
	check(button.get_index() == level.exit_button.get_index() - 1, "speed button sits next to Exit")
	check(button.text == "SPEED: 1x", "button starts with the current speed label")
	check(level.mission_drawer.mission_bar.get_global_rect().end.x < button.get_global_rect().position.x,
		"mission bar does not cover the speed button")

	button.pressed.emit()
	check(game_speed.get_speed_multiplier() == 2, "button cycles to 2x")
	check(button.text == "SPEED: 2x", "button label updates to 2x")
	button.pressed.emit()
	check(game_speed.get_speed_multiplier() == 3, "button cycles to 3x")
	check(button.text == "SPEED: 3x", "button label updates to 3x")

	level.code_text_edit.text = level.DEFAULT_CODE_TEXT[1]
	level.submit_button.pressed.emit()
	check(button.disabled, "speed button is disabled immediately when Submit starts")
	check(level.game_map_scene.compiler.is_running, "code is running")

	var deadline := Time.get_ticks_msec() + 6000
	while level.game_map_scene.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not level.game_map_scene.compiler.is_running, "scaled code execution finishes")
	check(not button.disabled, "speed button is enabled again after execution")
	check(game_speed.get_speed_multiplier() == 3, "execution keeps the selected speed")

	level.queue_free()
	await process_frame
	await process_frame

	var next_level = await _open_level(2)
	check(game_speed.get_speed_multiplier() == 3, "speed persists across levels")
	check(next_level.speed_button.text == "SPEED: 3x", "next level shows the persisted speed")
	next_level.speed_button.pressed.emit()
	check(game_speed.get_speed_multiplier() == 1, "button cycles from 3x back to 1x")
	check(next_level.speed_button.text == "SPEED: 1x", "button label returns to 1x")

	next_level.queue_free()
	await process_frame
	await process_frame
	root.get_node("SceneManager").selected_level = 1
	print("GameSpeed tests: %d failures" % failures)
	quit(1 if failures else 0)
