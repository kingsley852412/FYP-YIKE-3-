extends SceneTree
## Checks the level 5/7 readouts and the enlarged level 4 mist-search room.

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


func _board_top(game) -> float:
	var road: TileMapLayer = game.get_node("RoadTileMapLayer")
	var center: Vector2 = road.to_global(road.map_to_local(Vector2i(0, 0)))
	var half_tile_height: float = road.tile_set.tile_size.y * road.global_scale.y * 0.5
	return center.y - half_tile_height


func _check_board_below_readout(game, level, readout: Control, label: String) -> void:
	check(_board_top(game) > readout.get_global_rect().end.y,
		label + " board starts below the readout")
	var road: TileMapLayer = game.get_node("RoadTileMapLayer")
	var last_center: Vector2 = road.to_global(road.map_to_local(Vector2i(10, 5)))
	var half_tile_height: float = road.tile_set.tile_size.y * road.global_scale.y * 0.5
	check(last_center.y + half_tile_height <= level.panel.global_position.y + level.panel.size.y,
		label + " shifted board still fits inside the panel")


func _run() -> void:
	await _test_level_4()
	await _test_level_5()
	await _test_level_7()
	root.get_node("SceneManager").selected_level = 1
	print("Early readout and mist tests: %d failures" % failures)
	quit(1 if failures else 0)


func _test_level_4() -> void:
	var level = await _open_level(4)
	var game = level.game_map_scene
	var road: TileMapLayer = game.get_node("RoadTileMapLayer")
	var mountain: TileMapLayer = game.get_node("MountainTileMapLayer")

	# The bottom-right 3x3 target room is now fully walkable.
	var target_zone: Array[Vector2i] = []
	for x in range(4, 7):
		for y in range(2, 5):
			var cell := Vector2i(x, y)
			target_zone.append(cell)
			check(road.get_cell_source_id(cell) != -1, "%s is road" % cell)
			check(mountain.get_cell_source_id(cell) == -1, "%s has no wall tile" % cell)
	check(target_zone.size() == 9, "target room is a literal 3x3")

	# Every one of those cells is reachable from the robot start by road.
	var reached := {Vector2i(0, 0): true}
	var queue: Array[Vector2i] = [Vector2i(0, 0)]
	var directions: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		for direction in directions:
			var next: Vector2i = current + direction
			if road.get_cell_source_id(next) != -1 and not reached.has(next):
				reached[next] = true
				queue.append(next)
	for cell in target_zone:
		check(reached.has(cell), "%s is reachable from the start" % cell)

	# Repeated resets stay inside the room and can use all nine positions.
	var seen: Dictionary = {}
	for i in range(120):
		game.level_reset()
		var target: Vector2i = game.target_body.get_cell()
		check(target.x >= 4 and target.x <= 6 and target.y >= 2 and target.y <= 4,
			"reset target %s is inside the 3x3 room" % target)
		check(road.get_cell_source_id(target) != -1, "reset target %s is on road" % target)
		seen[target] = true
	check(seen.size() == 9, "all nine target positions can be chosen")

	level.queue_free()
	await process_frame
	await process_frame


func _test_level_5() -> void:
	var level = await _open_level(5)
	var game = level.game_map_scene
	var readout: Control = game.get_node("StepsReadout")
	check(readout.get_parent() == game, "steps readout belongs to the level's GameMapScene")
	check(readout.global_position.x < game.global_position.x + 100.0, "steps readout is at the left")
	check(readout.global_position.y < game.global_position.y + 50.0, "steps readout is at the top")
	_check_board_below_readout(game, level, readout, "level 5")

	var budget: int = game.robot_api.max_movement_steps
	var robot_cell: Vector2i = game.mc_body.get_cell()
	var target_cell: Vector2i = game.target_body.get_cell()
	check(budget == abs(target_cell.x - robot_cell.x) + abs(target_cell.y - robot_cell.y),
		"shifted board still computes the Manhattan step budget correctly")
	check(game.steps_used_label.text == "STEPS USED: 0 / %d" % budget, "steps readout starts at zero")
	check(game.steps_remaining_label.text == "REMAINING: %d" % budget, "remaining starts at the budget")

	game.robot_api.steps_used = 1
	game._process(0.0)
	check(game.steps_used_label.text == "STEPS USED: 1 / %d" % budget, "used steps update in the readout")
	check(game.steps_remaining_label.text == "REMAINING: %d" % (budget - 1), "remaining updates in the readout")

	game.level_reset()
	var new_budget: int = game.robot_api.max_movement_steps
	check(game.steps_used_label.text == "STEPS USED: 0 / %d" % new_budget, "reset zeroes used steps")
	check(game.steps_remaining_label.text == "REMAINING: %d" % new_budget, "reset restores the new budget")

	level.queue_free()
	await process_frame
	await process_frame


func _test_level_7() -> void:
	var level = await _open_level(7)
	var game = level.game_map_scene
	var readout: Control = game.get_node("CollectionReadout")
	check(readout.get_parent() == game, "collection readout belongs to the level's GameMapScene")
	check(readout.global_position.x < game.global_position.x + 100.0, "collection readout is at the left")
	check(readout.global_position.y < game.global_position.y + 50.0, "collection readout is at the top")
	_check_board_below_readout(game, level, readout, "level 7")

	check(game.targets_collected_label.text == "TARGETS COLLECTED: 0 / 10", "collection readout starts at zero")
	check(game.targets_remaining_label.text == "REMAINING: 10", "ten targets remain at reset")
	check(game.mc_body.get_cell() == Vector2i(5, 3), "level 7 robot starts on the correct cell after the shift")

	game.mc_body.snap_to_cell(game.target_bodies[0].get_cell())
	var result: Dictionary = await game.robot_api.dispatch("robot.collect", [])
	check(result.get("collected", false), "collect succeeds on the first target")
	check(game.robot_api.get_collected_target_count() == 1, "RobotAPI reports one collected target")
	game._process(0.0)
	check(game.targets_collected_label.text == "TARGETS COLLECTED: 1 / 10", "successful collect increments count")
	check(game.targets_remaining_label.text == "REMAINING: 9", "successful collect decrements remaining")

	game.mc_body.snap_to_cell(game.target_bodies[1].get_cell())
	await game.robot_api.dispatch("robot.collect", [])
	game._process(0.0)
	check(game.targets_collected_label.text == "TARGETS COLLECTED: 2 / 10", "second collect increments count again")

	game.level_reset()
	check(game.robot_api.get_collected_target_count() == 0, "RobotAPI reports zero collected targets after reset")
	check(game.targets_collected_label.text == "TARGETS COLLECTED: 0 / 10", "reset zeroes collected count")
	check(game.targets_remaining_label.text == "REMAINING: 10", "reset restores all remaining targets")

	level.queue_free()
	await process_frame
	await process_frame
