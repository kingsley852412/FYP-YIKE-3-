extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_17_k_queens.gd

var failures: int = 0
var completed: bool = false
var failed_errors: Array = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func _on_completed() -> void:
	completed = true


func _on_failed(error: Dictionary) -> void:
	failed_errors.append(error)


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 17
	var level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout

	var game = level.game_map_scene
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_k_queen.gd",
		"level 17 loads the K-Queens scene")

	# Board calls belong to K-Queens, not the shared adapter.
	var direct_api = await game.robot_api.dispatch("board.place", [0, 0])
	check(direct_api.get("error") == "Unknown game API: board.place",
		"RobotAPI does not route board calls")
	check(game.placed_queens.is_empty() and game.target_bodies.is_empty(),
		"an unrouted board call leaves the board empty")

	# Run the real debug program through Python, the compiler, and K-Queens.
	var game_speed = root.get_node("GameSpeed")
	while game_speed.get_speed_multiplier() != 3:
		game_speed.cycle_speed_multiplier()
	game.level_completed.connect(_on_completed)
	game.compiler.execution_failed.connect(_on_failed)
	game.execute_code(level.DEBUG_CODE_TEXT[17])
	var deadline := Time.get_ticks_msec() + 30000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	if game.compiler.is_running:
		game.stop_code()
	while game_speed.get_speed_multiplier() != 1:
		game_speed.cycle_speed_multiplier()

	check(not game.compiler.is_running, "the debug program finishes within the test deadline")
	check(failed_errors.is_empty(), "the debug program has no Python or API errors")
	check(completed, "board.submit completes the level through the normal callback")
	check(game.placed_queens.size() == 7 and game.target_bodies.size() == 7,
		"a seven-queens solution remains on the board")
	check(not game.board_has_conflict(), "the placed solution has no conflicts")
	print("Level 17 K-Queens tests: %d failures" % failures)
	quit(failures)
