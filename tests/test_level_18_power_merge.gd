extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_18_power_merge.gd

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


func reference_cost(values: Array) -> int:
	var work: Array[int] = []
	for value in values:
		work.append(int(value))
	var total := 0
	while work.size() > 1:
		work.sort()
		var a: int = work.pop_front()
		var b: int = work.pop_front()
		var merged := a + b
		total += merged
		work.insert(work.bsearch(merged), merged)
	return total


func wait_for_finish(target_game, timeout_ms: int = 20000) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while target_game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not target_game.compiler.is_running, "program finishes within test deadline")
	await process_frame


func set_cells(values: Array) -> void:
	game.cell_values.fill(0)
	game.cells_left = values.size()
	for index in range(game.MAX_CELL_COUNT):
		var cell = game.cell_nodes[index]
		cell.cancel_movement()
		if index < values.size():
			game.cell_values[index] = int(values[index])
			cell.reset_view(game._slot_home_position(index), int(values[index]), index)
		else:
			cell.visible = false
	game.optimal_cost = reference_cost(values)
	game.total_power_spent = 0
	game._set_status("READY")
	game._refresh_payment_readout()


func active_indices() -> Array[int]:
	var indices: Array[int] = []
	for index in range(game.MAX_CELL_COUNT):
		if game.cell_values[index] > 0:
			indices.append(index)
	return indices


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 18

	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	game = level.game_map_scene
	game.level_completed.connect(_on_completed)
	game.level_failed.connect(_on_failed)

	# ---- registration, board, placeholder cells, and initial readout --------
	check(level.title_label.text == "Level 18", "level 18 loads in the real UI")
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_power_merge.gd",
		"power merge script is attached")
	check(game.get_node("PowerReadout").get_parent() == game,
		"plain power readout is a child of the GameMapScene")
	check(game.road.get_used_rect() == Rect2i(0, 0, 11, 2), "road board is exactly 2 rows by 11 columns")
	check(game.cells_left >= 8 and game.cells_left <= 11, "cell count is in the 8-11 range")
	check(game.cell_nodes.size() == 11, "eleven reusable placeholder cell views exist")
	var initial_values: Array[int] = []
	for index in range(game.cells_left):
		var value: int = game.cell_values[index]
		initial_values.append(value)
		check(value >= 1 and value <= 30, "initial power is in 1-30")
		var cell = game.cell_nodes[index]
		check(cell.visible, "active cell %d is visible" % index)
		check(cell.slot_index == index, "cell %d keeps slot index %d" % [index, index])
		check(cell.power_value == value, "cell %d view matches authoritative value" % index)
		check(cell.get_node("NumberTag/TextureRect/Label").text == str(value),
			"cell %d placeholder NumberTag shows its power" % index)
		check(cell.global_position.is_equal_approx(game._slot_home_position(index)),
			"cell %d starts at its home slot" % index)
	for index in range(game.cells_left, game.MAX_CELL_COUNT):
		check(not game.cell_nodes[index].visible, "unused cell slot %d is hidden" % index)
	check(game.mc_body.get_cell() == Vector2i(5, 1), "robot starts at (5, 1)")
	check(game.merge_point.global_position.y < game.road.to_global(game.road.map_to_local(Vector2i(0, 0))).y,
		"MergePoint is above the board")
	check(game.optimal_cost == reference_cost(initial_values), "optimal cost matches reference greedy cost")
	check(game.optimal_cost == game._calculate_optimal_cost(initial_values),
		"gameplay optimal cost matches the independent reference")
	check(game.total_power_spent == 0 and game.cells_left == initial_values.size(),
		"reset starts with zero spent and full cell count")
	check(game.status_message == "READY", "reset status is READY")
	check(game.total_power_spent_label.text == "TOTAL POWER SPENT: 0", "readout starts at zero spent")
	check(game.cells_left_label.text == "CELLS LEFT: %d" % game.cells_left, "readout shows cells left")
	check(game.status_label.text == "STATUS: READY", "readout starts with READY")

	# ---- deterministic pair lookup, including duplicate values ---------------
	set_cells([3, 1, 3, 2, 1])
	check(game._find_cells_for_merge(1, 3) == [1, 0],
		"different powers use lowest index for each, in argument order")
	check(game._find_cells_for_merge(3, 1) == [0, 1],
		"reversing pair order reverses robot visit order")
	check(game._find_cells_for_merge(3, 3) == [0, 2],
		"equal powers pick the two lowest-index distinct cells")
	check(game._find_cells_for_merge(9, 1).is_empty(), "missing power has no cell pair")
	check(game._find_cells_for_merge(2, 2).is_empty(), "one copy of a value cannot merge with itself")

	# ---- invalid merge validation leaves all state untouched ----------------
	var before_total: int = game.total_power_spent
	var before_left: int = game.cells_left
	var before_values: Array[int] = game.cell_values.duplicate()
	for bad_args in [[], [1], [1, 2, 3], ["3", 1], [3.5, 1], [0, 1], [-2, 1]]:
		var bad_result: Dictionary = await game._handle_merge(bad_args, 0)
		check(bad_result.has("error"), "invalid merge args %s return an error" % str(bad_args))
		check(game.total_power_spent == before_total and game.cells_left == before_left,
			"invalid merge args do not change payment state")
		check(game.cell_values == before_values, "invalid merge args do not change cells")
	check(game.status_message == "INVALID MERGE", "invalid merge sets INVALID MERGE status")
	check(game.status_label.text == "STATUS: INVALID MERGE", "invalid merge status reaches readout")
	var missing_result: Dictionary = await game._handle_merge([9, 1], 0)
	check(missing_result.has("error"), "merging nonexistent powers returns an error")
	check(game.cell_values == before_values, "missing-power merge does not change cells")

	# ---- reset during an actual merge cancels it and commits nothing --------
	game.level_reset()
	Engine.time_scale = 1.0
	completed = false
	failed = false
	level.code_text_edit.text = level.DEBUG_CODE_TEXT[18]
	level.submit_button.pressed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while game.status_message != "MERGING…" and Time.get_ticks_msec() < deadline:
		await process_frame
	check(game.status_message == "MERGING…", "debug answer reaches the live merge animation")
	check(game.total_power_spent == 0, "merge cost is not committed before its animation completes")
	game.level_reset()
	check(game.status_message == "READY" and game.total_power_spent == 0,
		"reset during animation clears the in-progress merge")
	check(game.mc_body.get_cell() == Vector2i(5, 1), "reset during animation returns robot to its start")
	await create_timer(0.35).timeout
	check(not completed and not failed, "cancelled merge does not emit a result")
	check(game.status_message == "READY" and game.total_power_spent == 0 and game.cells_left >= 8,
		"late coroutine tidying does not overwrite reset state")
	var restored_count := 0
	for index in range(game.MAX_CELL_COUNT):
		if game.cell_nodes[index].visible:
			restored_count += 1
			check(game.cell_nodes[index].global_position.is_equal_approx(game._slot_home_position(index)),
				"reset cell %d is back at its home slot" % index)
	check(restored_count == game.cells_left, "reset restores the correct number of visible cells")

	# ---- real Python worker: greedy debug answer wins ------------------------
	# Speed up timers/tweens only; Python still runs against its normal timeout.
	Engine.time_scale = 10.0
	game.level_reset()
	completed = false
	failed = false
	failed_message = ""
	level.code_text_edit.text = level.DEBUG_CODE_TEXT[18]
	level.submit_button.pressed.emit()
	var run_target_values: Array[int] = []
	for index in range(game.cells_left):
		run_target_values.append(game.cell_values[index])
	var expected_total: int = reference_cost(run_target_values)
	var expected_cell_sum := 0
	for value in run_target_values:
		expected_cell_sum += value
	await wait_for_finish(game, 30000)
	check(completed and not failed, "greedy debug answer completes level 18 through the real worker")
	check(game.cells_left == 1, "winning run leaves exactly one cell")
	check(game.total_power_spent == expected_total and expected_total == game.optimal_cost,
		"winning total spent equals the optimal cost")
	check(game.cell_values[0] == expected_cell_sum, "surviving cell holds the sum of all starting powers")
	check(active_indices() == [0], "lower-index survival always leaves slot 0 as the final cell")
	check(game.cell_nodes[0].visible and game.cell_nodes[0].power_value == expected_cell_sum,
		"final visible cell view matches the authoritative state")
	check(game.cell_nodes[0].slot_index == 0, "final cell keeps the lower-index slot")
	check(game.cells_left_label.text == "CELLS LEFT: 1", "readout shows one cell left after winning")
	check(game.status_message == "COMPLETED" and game.status_label.text == "STATUS: COMPLETED",
		"winning status reaches the readout")
	await create_timer(1.15).timeout
	check(level.confirm_modal.visible, "winning opens the existing completion modal")
	level.confirm_modal.hide()

	# ---- deterministic partial merge commits only after its animation --------
	Engine.time_scale = 10.0
	completed = false
	failed = false
	failed_message = ""
	game.level_reset()
	set_cells([3, 2, 4, 1, 5])
	game.execute_code("robot.merge(1, 2)")
	var expected_after_first: int = 3
	await wait_for_finish(game)
	check(not failed, "a merge below the optimum is allowed")
	check(game.total_power_spent == expected_after_first and game.cells_left == 4,
		"first accepted merge commits its cost and removes two cells")
	check(game.cell_values[0] == 3 and game.cell_values[1] == 3
		and game.cell_values[2] == 4 and game.cell_values[3] == 0 and game.cell_values[4] == 5,
		"merged cell survives in the lower index and other slots become empty")
	check(game.cell_nodes[1].visible and not game.cell_nodes[3].visible,
		"the lower-index view survives even when the lower-index power was the second argument")
	check(game.total_power_spent == 3, "partial merge total is correct")
	level.hint_window.hide()

	# ---- landing exactly on the optimum is still allowed before completion ---
	completed = false
	failed = false
	failed_message = ""
	set_cells([3, 2, 4, 1, 5])
	game.total_power_spent = game.optimal_cost - 3
	game.execute_code("robot.merge(1, 2)")
	await wait_for_finish(game)
	check(not failed and not completed, "total spent equal to optimum with cells remaining is allowed")
	check(game.total_power_spent == game.optimal_cost and game.cells_left == 4,
		"equal-to-optimum merge commits normally but is not yet a win")
	check(game.status_message == "READY", "non-final allowed merge returns to READY")

	game.level_reset()
	completed = false
	failed = false
	set_cells([1, 2, 100])
	game.execute_code("robot.merge(100, 2)\nrobot.merge(102, 1)\n")
	await wait_for_finish(game)
	check(failed and not completed, "exceeding the optimal total loses the run")
	check(failed_message.contains("Power limit exceeded"), "failure explains the power limit")
	check(game.total_power_spent == 102 and game.cells_left == 2,
		"allowed first merge is committed; rejected over-limit merge is not")
	check(game.cell_values[0] == 1 and game.cell_values[1] == 102 and game.cell_values[2] == 0,
		"lower-index slot 1 kept its merged cell; high-index slot 2 was consumed")
	check(game.cell_nodes[1].visible and not game.cell_nodes[2].visible,
		"merged cell view is in the lower-index slot")
	check(game.status_message == "POWER LIMIT EXCEEDED"
		and game.status_label.text == "STATUS: POWER LIMIT EXCEEDED",
		"over-limit status reaches the readout")
	await create_timer(1.15).timeout
	check(level.retry_modal.visible, "power limit opens the existing retry modal")
	level.retry_modal.hide()

	Engine.time_scale = 1.0
	level.queue_free()
	await process_frame
	await process_frame
	scene_manager.selected_level = 1
	scene_manager.debug_mode = false
	print("Level 18 power merge tests: %d failures" % failures)
	quit(1 if failures else 0)
