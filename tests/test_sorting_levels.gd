extends SceneTree
## Run with: godot --headless --path . --script tests/test_sorting_levels.gd

var failures := 0
var completed := false
var level: Control
var game


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func submit(source: String) -> void:
	completed = false
	level.code_text_edit.text = source
	level.submit_button.pressed.emit()
	var deadline := Time.get_ticks_msec() + 65000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not game.compiler.is_running, "program finished within the deadline")
	if game.compiler.is_running:
		game.stop_code()
	check(level.code_text_edit.editable, "editing restored after the run")


func _run() -> void:
	var manager = root.get_node("SceneManager")
	manager.debug_mode = false
	for number in [13, 14]:
		manager.selected_level = number
		level = load("res://level.tscn").instantiate()
		root.add_child(level)
		await process_frame
		game = level.game_map_scene
		game.level_completed.connect(func(): completed = true)

		await submit("n = len(array)\nsorted(array)")
		check("Line 2: RuntimeError: sorted() is disabled" in level.hint_label.text, "sorted() error shown")
		check("array.swap(i, j)" in level.hint_label.text, "error suggests manual swaps")
		check(level.code_text_edit.get_selected_text() == "sorted(array)", "offending line selected")
		check(not completed, "sorted() cannot complete the level")
		await submit("copy = list(array)\ncopy.sort()\nrobot.submit(copy)")
		check("Line 2:" in level.hint_label.text and ".sort() is disabled" in level.hint_label.text,
			"sorting a copy is rejected before any reads")
		check(not completed and game.robot_api.array_access_used == 0, "copy shortcut blocked")

		# Check the adapter independently of restrictions in the Python worker.
		var api = game.robot_api
		var expected: Array = api.answer[0].duplicate()
		check(game.array_values != expected, "board starts unsorted")
		var result: Dictionary = await api.dispatch("robot.submit", [expected])
		check(not result.get("value", false), "correct answer alone cannot pass")
		result = await api.dispatch("array.__setitem__", [0, expected[0]])
		check(result.has("error"), "direct writes unavailable")
		result = await api.dispatch("array.swap", [0, game.array_values.size()])
		check(result.has("error") and api.array_swap_used == 0, "out-of-range swap rejected")
		await api.dispatch("array.__getitem__", [0])
		await api.dispatch("array.swap", [0, 1])
		await api.dispatch("array.swap", [0, 1])
		check(api.array_swap_used == 2, "swaps are counted")
		result = await api.dispatch("robot.submit", [expected])
		check(not result.get("value", false), "dummy swaps cannot pass an unsorted board")

		var start := Time.get_ticks_msec()
		await submit(level.DEBUG_CODE_TEXT[number])
		print("Level %d: %d reads, %d swaps, %.2fs, %s" % [number, api.array_access_used,
			api.array_swap_used, (Time.get_ticks_msec() - start) / 1000.0, level.hint_label.text])
		check(completed, "level %d accepts its handwritten solution" % number)
		check(game.array_values == api.answer[0], "board matches the sorted answer")
		check(api.array_access_used > 0 and api.array_swap_used > 0, "reads and swaps recorded")
		level.queue_free()
		await process_frame

	print("Sorting level tests: %d failures" % failures)
	quit(1 if failures else 0)
