extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_14_hanoi_tower.gd

var failures: int = 0
var completed: bool = false
var failed_errors: Array = []
var game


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
	scene_manager.selected_level = 14
	var level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout

	game = level.game_map_scene
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_hanoi_tower.gd",
		"level 14 loads the Tower of Hanoi scene")

	# Tower calls belong to Hanoi, not the shared adapter.
	var direct_api: Dictionary = await game.robot_api.dispatch("tower.move", [0, 2])
	check(direct_api.get("error") == "Unknown game API: tower.move",
		"RobotAPI does not route tower calls")
	check(game._hanoi_pegs[0] == [3, 2, 1, 0] and game._hanoi_pegs[1].is_empty()
		and game._hanoi_pegs[2].is_empty(), "an unrouted tower call leaves the pegs unchanged")

	game.level_completed.connect(_on_completed)
	game.compiler.execution_failed.connect(_on_failed)

	# Stop while the first disk is moving: the tween must stop immediately.
	game.execute_code("tower.move(0, 1)\n")
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		if game.disk_tween != null and game.disk_tween.is_running():
			break
		await process_frame
	check(game.disk_tween != null and game.disk_tween.is_running(), "the first move starts animating")
	var generation_before: int = game._anim_generation
	var position_mid_move: Vector2 = game.disk_nodes[0].position
	var last_stable_position: Vector2 = game._grid_position(0, game.num_disks - 1)
	game.stop_code()
	check(not game.compiler.is_running, "Stop ends the running program")
	check(game._anim_generation == generation_before + 1, "Stop invalidates the animation ticket")
	check(game.disk_tween == null, "Stop clears the active disk tween")
	await create_timer(0.12).timeout
	check(game.disk_nodes[0].position == last_stable_position,
		"the cancelled move returns the disk to its last stable position instead of leaving it floating")
	check(position_mid_move != last_stable_position, "the disk had moved before Stop interrupted it")
	check(not completed and failed_errors.is_empty(), "Stop does not complete or fail the level")

	# Run the real debug program through Python, the compiler, and Hanoi.
	game.level_reset()
	completed = false
	failed_errors.clear()
	var game_speed = root.get_node("GameSpeed")
	while game_speed.get_speed_multiplier() != 3:
		game_speed.cycle_speed_multiplier()
	game.execute_code(level.DEBUG_CODE_TEXT[14])
	deadline = Time.get_ticks_msec() + 30000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	if game.compiler.is_running:
		game.stop_code()
	while game_speed.get_speed_multiplier() != 1:
		game_speed.cycle_speed_multiplier()

	check(not game.compiler.is_running, "the debug program finishes within the test deadline")
	check(failed_errors.is_empty(), "the debug program has no Python or API errors")
	check(completed, "moving every disk to the right pillar completes the level")
	check(game._hanoi_pegs[2].size() == game.num_disks and game._hanoi_pegs[0].is_empty()
		and game._hanoi_pegs[1].is_empty(), "all disks finish on the right pillar")
	print("Level 14 Tower of Hanoi tests: %d failures" % failures)
	quit(failures)
