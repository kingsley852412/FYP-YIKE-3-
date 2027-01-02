extends SceneTree
## Run with: godot --headless --path . --script tests/test_call_whitelists.gd
## Each level owns an explicit allowlist. Python's call validator checks the
## RPC name before the scene's call handler can run payment, movement or scoring.

var failures := 0

const EXPECTED_ALLOWED := {
	1: ["robot.can_move", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "robot.position", "robot.target_position", "robot.target_reached", "robot.rescue"],
	2: ["robot.can_move", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "robot.position", "robot.target_position", "robot.target_reached", "robot.rescue"],
	3: ["robot.can_move", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "robot.position", "robot.target_position", "robot.target_reached", "robot.rescue"],
	4: ["robot.can_move", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "robot.position", "robot.target_position", "robot.target_reached", "robot.rescue"],
	5: ["robot.can_move", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "robot.position", "robot.target_position", "robot.target_reached", "robot.rescue"],
	6: ["robot.can_move", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "robot.position", "robot.target_position", "robot.target_reached", "robot.goto", "robot.charge"],
	7: ["robot.can_move", "robot.position", "robot.target_position", "robot.target_reached", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "robot.goto", "robot.collect"],
	8: ["robot.can_move", "robot.position", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "robot.goto", "robot.rescue"],
	9: ["robot.insert_coin"],
	10: ["robot.sneak"],
	11: ["robot.can_move", "robot.move_down", "robot.move_left", "robot.move_right", "robot.move_up", "robot.position", "robot.target_position", "robot.target_reached", "robot.submit", "_wait", "array.__getitem__"],
	12: ["robot.can_move", "robot.move_down", "robot.move_left", "robot.move_right", "robot.move_up", "robot.position", "robot.target_position", "robot.target_reached", "robot.submit", "array.swap", "_wait", "array.__getitem__"],
	13: ["robot.can_move", "robot.move_down", "robot.move_left", "robot.move_right", "robot.move_up", "robot.position", "robot.target_position", "robot.target_reached", "robot.submit", "_wait", "array.__getitem__"],
	14: ["tower.move"],
	15: ["robot.can_move", "robot.move_down", "robot.move_left", "robot.move_right", "robot.move_up", "robot.position", "robot.target_position", "robot.target_reached", "robot.submit", "array.swap", "_wait", "array.__getitem__"],
	16: ["robot.can_move", "robot.position", "robot.target_position", "robot.target_reached", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right", "_wait", "array.__getitem__", "robot.breakthrough"],
	17: ["board.place", "board.revert", "board.has_conflict", "board.submit"],
	18: ["robot.merge"],
	19: ["robot.submit"],
	20: ["robot.scan", "robot.position", "robot.can_move", "robot.items_remaining", "robot.exit_unlocked", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right"],
	21: ["robot.get_state", "robot.scan", "robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right"],
	22: ["robot.classify"],
	23: ["robot.prior_probability", "robot.conditional_probability", "robot.classify"],
}


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func _run() -> void:
	var manager = root.get_node("SceneManager")
	manager.debug_mode = false
	for number: int in EXPECTED_ALLOWED:
		manager.selected_level = number
		var level = load("res://level.tscn").instantiate()
		root.add_child(level)
		await process_frame
		var game = level.game_map_scene

		var expected: Array = EXPECTED_ALLOWED[number].duplicate()
		expected.sort()
		var actual: Array = game.ALLOWED_CALLS.duplicate()
		actual.sort()
		check(actual == expected, "level %d has exactly its approved wire allowlist" % number)
		check(game.ALLOWED_CALLS.size() == EXPECTED_ALLOWED[number].size(),
			"level %d lists each allowed call once" % number)
		for method: String in game.ALLOWED_CALLS:
			check(game._is_call_allowed(method), "level %d allows %s" % [number, method])

		# Every level exposes robot.classify as a Python wrapper. It must be
		# rejected by the validator in levels 1–21 without changing the board.
		# Levels 22 and 23 allow classify, so probe their action API instead.
		var forbidden := "robot.sneak" if number == 22 or number == 23 else "robot.classify"
		check(not game._is_call_allowed(forbidden), "level %d rejects %s" % [number, forbidden])
		level.code_text_edit.text = "robot.sneak(0, 1)" if number == 22 or number == 23 else "robot.classify(0, 0)"
		level.submit_button.pressed.emit()
		var deadline := Time.get_ticks_msec() + 15000
		while game.compiler.is_running and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not game.compiler.is_running, "level %d worker finishes after validator rejects" % number)
		check("%s is not available in this level." % forbidden in level.hint_label.text,
			"level %d reports the whitelist error through Python" % number)
		level.queue_free()
		await process_frame

	print("Call whitelist tests: %d failures" % failures)
	quit(1 if failures else 0)
