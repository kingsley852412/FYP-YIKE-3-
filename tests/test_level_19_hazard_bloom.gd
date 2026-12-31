extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_19_hazard_bloom.gd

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


func wait_for_finish(target_game, timeout_ms: int = 10000) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while target_game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not target_game.compiler.is_running, "program finishes within test deadline")
	await process_frame


func blank_grid() -> Array:
	var result: Array = []
	for row in range(5):
		var values: Array[int] = []
		for column in range(7):
			values.append(0)
		result.append(values)
	return result


func simple_reachable_grid() -> Array:
	var result := blank_grid()
	result[1] = [2, 1, 1, 1, 0, 0, 0]
	return result


func multi_source_grid() -> Array:
	var result := blank_grid()
	result[1] = [2, 1, 1, 1, 1, 1, 2]
	return result


func unreachable_grid() -> Array:
	var result := blank_grid()
	result[1] = [2, 1, 1, 0, 1, 1, 1]
	return result


func no_safe_grid() -> Array:
	var result := blank_grid()
	result[1] = [2, 0, 0, 0, 0, 0, 2]
	return result


func reference_minutes(source_grid: Array) -> int:
	# Independent implementation: a plain list as a FIFO queue.
	var rows: int = source_grid.size()
	var cols: int = source_grid[0].size()
	var work: Array = []
	for row in range(rows):
		work.append((source_grid[row] as Array).duplicate())
	var queue: Array = []
	var safe := 0
	var latest := 0
	for row in range(rows):
		for column in range(cols):
			if work[row][column] == 2:
				queue.append([row, column, 0])
			elif work[row][column] == 1:
				safe += 1
	var head := 0
	while head < queue.size():
		var item: Array = queue[head]
		head += 1
		var row: int = item[0]
		var column: int = item[1]
		var minute: int = item[2]
		for direction in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var nr: int = row + int(direction[0])
			var nc: int = column + int(direction[1])
			if nr >= 0 and nr < rows and nc >= 0 and nc < cols and work[nr][nc] == 1:
				work[nr][nc] = 2
				safe -= 1
				latest = max(latest, minute + 1)
				queue.append([nr, nc, minute + 1])
	return latest if safe == 0 else -1


func set_test_grid(values: Array) -> void:
	game._cancel_replay(false)
	game.grid = []
	for row in values:
		game.grid.append(row.duplicate())
	game._paint_tiles()
	var solved: Dictionary = game._solve_grid(game.grid)
	game.expected_minutes = int(solved["minutes"])
	game.spread_layers = solved["layers"]
	for row in range(game.GRID_ROWS):
		for column in range(game.GRID_COLS):
			game._view_at(row, column).reset_view(int(game.grid[row][column]))
	game._set_status("READY")
	game.minutes_label.text = "MINUTES: —"


func layer_contains(layer: Array, coordinate: Vector2i) -> bool:
	for cell in layer:
		if cell == coordinate:
			return true
	return false


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 19

	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	game = level.game_map_scene
	game.level_completed.connect(_on_completed)
	game.level_failed.connect(_on_failed)

	# ---- registration, grid shape, placeholder cells, readout ----------------
	check(level.title_label.text == "Level 19", "level 19 loads in the real UI")
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_hazard_bloom.gd",
		"hazard bloom script is attached")
	check(game.get_node("Readout").get_parent() == game, "plain readout is in the GameMapScene")
	check(game.road.get_parent() == game, "tile map layer is in the GameMapScene")
	check(game.road.tile_set != null, "grid reuses a TileSet resource")
	check(game.GRID_ROWS == 5 and game.GRID_COLS == 7, "top-level grid hyperparameters are 5x7")
	check(is_equal_approx(game.WALL_CHANCE, 0.20), "top-level wall chance is 0.20")
	check(game.MIN_SOURCE_COUNT == 2 and game.MAX_SOURCE_COUNT == 3,
		"top-level source count range is 2-3")
	check(game._cell_views.size() == 35, "35 placeholder number/fire overlays exist")
	check(game.grid.size() == 5, "grid has 5 rows")
	for row in range(5):
		check(game.grid[row].size() == 7, "row %d has 7 columns" % row)
		for column in range(7):
			var value: int = game.grid[row][column]
			check(value in [0, 1, 2], "grid cell (%d,%d) has encoding 0/1/2" % [column, row])
			var view = game._view_at(row, column)
			check(view.value == value, "cell view (%d,%d) matches grid" % [column, row])
			check(view.value_label.text == str(value), "cell view (%d,%d) displays its number" % [column, row])
			var source_id: int = game.road.get_cell_source_id(Vector2i(column, row))
			if value == 0:
				check(source_id == -1, "wall cell (%d,%d) leaves the tilemap empty" % [column, row])
			else:
				check(source_id != -1, "safe/hazard cell (%d,%d) uses the existing tileset" % [column, row])
			check(view.fire.is_active == (value == 2) and view.fire.visible == (value == 2),
				"cell fire (%d,%d) matches whether it is hazardous" % [column, row])
	check(game.expected_minutes == reference_minutes(game.grid),
		"random grid's expected answer matches independent BFS")
	var source_count := 0
	var safe_count := 0
	for row in range(5):
		for column in range(7):
			source_count += int(game.grid[row][column] == 2)
			safe_count += int(game.grid[row][column] == 1)
	check(source_count >= 2 and source_count <= 3, "random grid has 2-3 hazard sources")
	check(safe_count >= 1, "random grid leaves at least one safe cell")
	check(game.status_message == "READY" and game.status_label.text == "STATUS: READY",
		"reset starts with READY status readout")
	check(game.minutes_label.text == "MINUTES: —", "answer minutes are hidden before submit")

	# ---- _solve_grid fixtures: single source, multi-source, unreachable, zero --
	var solved: Dictionary = game._solve_grid(simple_reachable_grid())
	check(solved["minutes"] == 3, "single-source line needs 3 minutes")
	check(solved["layers"].size() == 4 and solved["layers"][0].size() == 1,
		"single-source replay has minute 0 plus three wave layers")
	check(layer_contains(solved["layers"][1], Vector2i(1, 1))
		and layer_contains(solved["layers"][2], Vector2i(2, 1))
		and layer_contains(solved["layers"][3], Vector2i(3, 1)),
		"single-source BFS layers are in distance order")

	solved = game._solve_grid(multi_source_grid())
	check(solved["minutes"] == 3, "two sources spreading inward need 3 minutes")
	check(solved["layers"].size() == 4 and solved["layers"][0].size() == 2,
		"multi-source replay starts with both sources at minute 0")
	check(solved["layers"][1].size() == 2 and solved["layers"][2].size() == 2
		and solved["layers"][3].size() == 1,
		"multi-source waves expand from both ends simultaneously")

	solved = game._solve_grid(unreachable_grid())
	check(solved["minutes"] == -1, "walled-off safe region returns -1")
	check(solved["layers"].size() == 3,
		"unreachable replay only includes layers reached from sources")

	solved = game._solve_grid(no_safe_grid())
	check(solved["minutes"] == 0, "no safe cells needs zero minutes")

	# ---- random generation over many resets stays valid ----------------------
	for trial in range(35):
		game.level_reset()
		var grid_ok: bool = game.grid.size() == 5
		for row in game.grid:
			grid_ok = grid_ok and row.size() == 7
		check(grid_ok, "trial %d generates a 5x7 grid" % trial)
		check(game.expected_minutes == reference_minutes(game.grid),
			"trial %d answer matches independent BFS" % trial)
		var srcs := 0
		for row in game.grid:
			for value in row:
				srcs += int(value == 2)
		check(srcs >= 2 and srcs <= 3, "trial %d has 2-3 sources" % trial)
	check(game.status_message == "READY", "reset after generation loop returns to READY")

	# ---- immutable solver and invalid submit arguments -----------------------
	var original: Array = simple_reachable_grid()
	var snapshot := str(original)
	game._solve_grid(original)
	check(str(original) == snapshot, "_solve_grid does not mutate authoritative grid")
	set_test_grid(simple_reachable_grid())
	var invalid_count: Dictionary = await game._handle_submit([], 0)
	check(invalid_count.has("error") and game.status_message == "INVALID ANSWER",
		"submit with wrong argument count is a validation error")
	var invalid_type: Dictionary = await game._handle_submit(["3"], 0)
	check(invalid_type.has("error") and game.status_message == "INVALID ANSWER",
		"submit with a non-number is a validation error")
	var invalid_float: Dictionary = await game._handle_submit([3.5], 0)
	check(invalid_float.has("error"), "submit with a fractional number is a validation error")
	check(game.expected_minutes == 3, "invalid submit arguments do not change the grid answer")

	# ---- real Python worker: queue BFS debug answer, replay, win ------------
	Engine.time_scale = 20.0
	set_test_grid(multi_source_grid())
	completed = false
	failed = false
	failed_message = ""
	game.execute_code(level.DEBUG_CODE_TEXT[19])
	await wait_for_finish(game, 20000)
	check(completed and not failed, "queue-based BFS debug answer completes the level")
	check(game.expected_minutes == 3 and game.status_message == "COMPLETED",
		"correct answer ends with COMPLETED")
	check(game.minutes_label.text == "MINUTES: 3", "readout shows the correct minutes")
	check(game._view_at(1, 0).value == 2 and game._view_at(1, 6).value == 2,
		"sources are affected during replay")
	check(game._view_at(1, 1).value == 2 and game._view_at(1, 5).value == 2,
		"minute 1 cells were revealed during replay")
	check(game._view_at(1, 3).value == 2, "last reachable cell was revealed during replay")
	check(game._view_at(1, 0).fire.visible and game._view_at(1, 1).fire.visible
		and game._view_at(1, 3).fire.visible,
		"replay lights the placeholder fire on contaminated tiles")
	await create_timer(1.15).timeout
	check(level.confirm_modal.visible, "winning opens the existing completion modal")
	level.confirm_modal.hide()

	# ---- correct -1: animate reachable cells, keep blocked safe cells safe ---
	set_test_grid(unreachable_grid())
	completed = false
	failed = false
	failed_message = ""
	game.execute_code(level.DEBUG_CODE_TEXT[19])
	await wait_for_finish(game, 20000)
	check(completed and not failed, "correct -1 answer completes the level")
	check(game.expected_minutes == -1 and game.minutes_label.text == "MINUTES: -1",
		"correct unreachable answer is shown as -1")
	check(game._view_at(1, 1).value == 2 and game._view_at(1, 2).value == 2,
		"reachable cells are revealed before reporting unreachable")
	check(game._view_at(1, 4).value == 1 and game._view_at(1, 5).value == 1
		and game._view_at(1, 6).value == 1,
		"unreachable safe cells remain visually safe")
	check(not game._view_at(1, 4).fire.visible, "unreachable cells do not gain fire")
	await create_timer(1.15).timeout
	check(level.confirm_modal.visible, "-1 completion opens the existing modal")
	level.confirm_modal.hide()

	# ---- wrong integer fails immediately and does not replay ----------------
	set_test_grid(simple_reachable_grid())
	completed = false
	failed = false
	failed_message = ""
	game.execute_code("robot.submit(2)")
	await wait_for_finish(game, 10000)
	check(failed and not completed, "wrong integer immediately fails the attempt")
	check(failed_message.contains("Incorrect answer"), "wrong answer failure explains the result")
	check(game.status_message == "INCORRECT" and game.status_label.text == "STATUS: INCORRECT",
		"wrong answer shows INCORRECT status")
	check(game._view_at(1, 1).value == 1 and game._view_at(1, 2).value == 1
		and game._view_at(1, 3).value == 1,
		"wrong answer does not partially replay the board")
	check(game.minutes_label.text == "MINUTES: —", "wrong answer does not reveal minutes")
	await create_timer(1.15).timeout
	check(level.retry_modal.visible, "wrong answer opens the existing retry modal")
	level.retry_modal.hide()

	# ---- Reset while replaying cancels without winning or corrupting grid ----
	Engine.time_scale = 1.0
	set_test_grid(multi_source_grid())
	completed = false
	failed = false
	game.execute_code(level.DEBUG_CODE_TEXT[19])
	var deadline := Time.get_ticks_msec() + 5000
	while game.status_message != "SIMULATING" and Time.get_ticks_msec() < deadline:
		await process_frame
	check(game.status_message == "SIMULATING", "correct submit reaches replay")
	game.level_reset()
	check(game.status_message == "READY" and game.minutes_label.text == "MINUTES: —",
		"reset during replay returns to READY and clears the minute display")
	await create_timer(0.35).timeout
	check(not completed and not failed, "cancelled replay does not emit win or fail")
	check(game.status_message == "READY", "late replay coroutine does not overwrite reset state")
	check(game.grid.size() == 5, "reset during replay generates a valid grid")
	for row in range(5):
		for column in range(7):
			check(game._view_at(row, column).value == int(game.grid[row][column]),
				"reset restores placeholder (%d,%d) to the new grid" % [column, row])

	Engine.time_scale = 1.0
	level.queue_free()
	await process_frame
	await process_frame
	scene_manager.selected_level = 1
	scene_manager.debug_mode = false
	print("Level 19 Hazard Bloom tests: %d failures" % failures)
	quit(1 if failures else 0)
