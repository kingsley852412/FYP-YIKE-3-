extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_8_closest_pillar.gd

var failures: int = 0
var level
var game
var completed := false
var failed := false
var failed_message := ""


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func _on_completed() -> void:
	completed = true


func _on_failed(message: String) -> void:
	failed = true
	failed_message = message


func wait_for_finish() -> void:
	var deadline := Time.get_ticks_msec() + 8000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not game.compiler.is_running, "program finishes within test deadline")
	if game.compiler.is_running:
		game.stop_code()
	await process_frame


func expected_nearest_steps() -> int:
	var start: Vector2i = game.mc_body.get_cell()
	var best: int = 999
	for coordinate in game.pillar_coordinates:
		var c := Vector2i(coordinate)
		best = min(best, abs(c.x - start.x) + abs(c.y - start.y))
	return best


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 8

	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	game = level.game_map_scene
	game.mc_body.movement_delay = 0.01
	game.level_completed.connect(_on_completed)
	game.level_failed.connect(_on_failed)

	check(level.title_label.text == "Level 8", "level 8 loads in the real UI")
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_closest_pillar.gd",
		"closest pillar script is attached")
	check(game.target_bodies.size() == 5, "level creates five pillar targets")
	check(game.pillar_coordinates.size() == 5, "level exposes five pillar coordinates")
	check(game.mc_body.get_cell() == Vector2i(5, 2), "robot starts at the expected cell")

	var seen := {}
	var nearest: int = 999
	for i in range(game.pillar_coordinates.size()):
		var coordinate := Vector2i(game.pillar_coordinates[i])
		check(not seen.has(coordinate), "pillar coordinates are unique")
		seen[coordinate] = true
		check(coordinate != Vector2i(5, 2), "pillar is not on the robot start cell")
		check(game.target_bodies[i].visible, "pillar %d is visible" % i)
		check(game.target_bodies[i].get_cell() == coordinate, "pillar %d sits on its coordinate" % i)
		nearest = min(nearest, abs(coordinate.x - 5) + abs(coordinate.y - 2))
	check(game.robot_api.max_movement_steps == nearest, "movement budget equals nearest Manhattan distance")
	check(nearest == expected_nearest_steps(), "test helper agrees with nearest distance")

	# target_position / target_reached are banned in this level.
	var target_position_result: Dictionary = await game.robot_api.dispatch("robot.target_position", [])
	check(target_position_result.has("error"), "robot.target_position is unavailable")
	var target_reached_result: Dictionary = await game.robot_api.dispatch("robot.target_reached", [])
	check(target_reached_result.has("error"), "robot.target_reached is unavailable")

	# Rescue succeeds on any pillar and fails elsewhere.
	var start_rescue: Dictionary = await game.robot_api.dispatch("robot.rescue", [])
	check(start_rescue.get("rescued") == false, "rescue fails when not standing on a pillar")
	for i in range(game.target_bodies.size()):
		game.mc_body.snap_to_cell(game.target_bodies[i].get_cell())
		var target_rescue: Dictionary = await game.robot_api.dispatch("robot.rescue", [])
		check(target_rescue.get("rescued") == true, "rescue succeeds on pillar %d" % i)

	# Real player code via the real worker: nearest pillar using robot.goto.
	game.level_reset()
	completed = false
	failed = false
	failed_message = ""
	var expected_steps: int = expected_nearest_steps()
	check(game.robot_api.max_movement_steps == expected_steps, "reset sets the new nearest distance")
	level.code_text_edit.text = level.DEBUG_CODE_TEXT[8]
	level.submit_button.pressed.emit()
	expected_steps = expected_nearest_steps()
	await wait_for_finish()
	check(completed and not failed, "debug nearest-pillar answer completes the level")
	check(game.robot_api.steps_used == expected_steps, "robot.goto consumes exactly the Manhattan distance")
	check(game.robot_api.steps_used <= game.robot_api.max_movement_steps, "winning goto stays within the budget")
	check(game.pillar_coordinates.has(Vector2(game.mc_body.get_cell())), "winning robot is on a pillar")
	await create_timer(1.15).timeout
	check(level.confirm_modal.visible, "success opens the completion modal")
	level.confirm_modal.hide()
	level._hide_all_windows()

	# Trying to goto a farther pillar must hit the movement limit.
	game.level_reset()
	completed = false
	failed = false
	var far_index: int = -1
	var max_distance: int = -1
	for attempt in range(20):
		var distances: Array[int] = []
		for coordinate in game.pillar_coordinates:
			var c := Vector2i(coordinate)
			distances.append(abs(c.x - 5) + abs(c.y - 2))
		max_distance = distances.max()
		if max_distance > distances.min():
			far_index = distances.find(max_distance)
			break
		game.level_reset()
	check(far_index != -1, "a farther pillar exists for the over-budget test")
	if far_index != -1:
		var far_cell := Vector2i(game.pillar_coordinates[far_index])
		var budget_before: int = game.robot_api.max_movement_steps
		game.execute_code("robot.goto([%d, %d])" % [far_cell.x, far_cell.y])
		await wait_for_finish()
		check(not completed and not failed, "over-budget goto ends through the execution error path")
		check(game.robot_api.steps_used == budget_before, "goto stops spending after exhausting the budget")
		check("Movement limit exceeded" in level.hint_label.text, "farther pillar is blocked by movement limit")
		check(game.mc_body.get_cell() != far_cell, "robot did not reach the farther pillar")

	level.queue_free()
	await process_frame
	await process_frame
	scene_manager.selected_level = 1
	print("Level 8 closest pillar tests: %d failures" % failures)
	quit(1 if failures else 0)
