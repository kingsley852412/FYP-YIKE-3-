extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_10_boss.gd

const SAMPLE: Array[bool] = [
	false, false, false, true, false, false, false, false, false, false,
	true, false, false, false, false, true, true, false, false, false,
	false, false, true, true, false, false, false, false, false, true,
]

const SOLVER := """best_start = 0
best_length = 0
run_start = 0
run_length = 0
for i in range(len(awake)):
    if not awake[i]:
        if run_length == 0:
            run_start = i
        run_length += 1
        if run_length > best_length:
            best_length = run_length
            best_start = run_start
    else:
        run_length = 0
robot.sneak(best_start, best_length)
"""

var failures: int = 0
var level: Control
var game


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func wait_for_finish() -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not game.compiler.is_running, "program finishes within test deadline")
	if game.compiler.is_running:
		game.stop_code()
	await process_frame


func use_known_schedule(schedule: Array) -> void:
	game.level_reset()
	game.awake.assign(schedule)
	var info: Dictionary = game.analyze_awake_schedule(game.awake)
	game.best_start = int(info["best_start"])
	game.best_length = int(info["best_length"])
	game.best_count = int(info["best_count"])
	game.robot_api.setup_sneak_schedule(game.awake, game.best_start, game.best_length)
	game.rule_hud.set_schedule(game.awake)
	game.mushroom_boss.set_awake(false)
	game.sneak_tick_seconds = 0.01


func _run() -> void:
	# ---- Load the real level through the real UI ----------------------------
	var scene_manager = root.get_node("SceneManager")
	scene_manager.selected_level = 10
	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	game = level.game_map_scene
	game.sneak_tick_seconds = 0.01

	check(level.title_label.text == "Level 10", "level 10 loads in the real level UI")
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_boss_1_sneak.gd",
		"boss level script is attached")

	# ---- Pure schedule analysis and generator checks ------------------------
	var sample_info: Dictionary = game.analyze_awake_schedule(SAMPLE)
	check(int(sample_info["best_start"]) == 4, "sample best start is 4")
	check(int(sample_info["best_length"]) == 6, "sample best length is 6")
	check(int(sample_info["best_count"]) == 1, "sample has a unique longest run")
	check(game.analyze_awake_schedule([false, false, true, false, false])["best_count"] == 2,
		"tied longest runs are counted")
	check(game.analyze_awake_schedule([true, true, true])["best_length"] == 0,
		"no asleep timestep gives length zero")
	for _i in range(500):
		var generated: Array[bool] = game.generate_awake_schedule()
		var info: Dictionary = game.analyze_awake_schedule(generated)
		check(generated.size() == 30, "generated schedule has 30 timesteps")
		check(generated[0] == false, "boss starts asleep at timestep 0")
		check(int(info["best_count"]) == 1, "generated schedule has one longest asleep run")
		check(int(info["best_length"]) >= 4 and int(info["best_length"]) <= 10,
			"generated best length is in the tuned range")
		check(generated.count(true) >= 4, "generated schedule has awake timesteps")

	check(game.awake.size() == 30, "level starts with a 30 timestep schedule")
	check(game.best_count == 1, "current schedule answer is unique")
	check(game.mc_body.position == game.START_POSITION, "robot starts at the far-left start position")
	check(game.rule_hud.awake == game.awake, "HUD shows a copy of the same schedule")
	check(game.rule_hud.window_start == -1, "HUD starts without a highlighted window")
	check(game.mushroom_boss.is_awake == false, "mushroom starts asleep (grey)")
	check(game.hints.size() >= 6, "boss hints are available")
	check("longest consecutive run" in level.hint_label.text, "initial hint states the rule")

	# ---- Real player code through the worker: correct algorithm succeeds ----
	var shown: Array = game.awake.duplicate()
	level.code_text_edit.text = SOLVER
	level.submit_button.pressed.emit()
	check(game.awake != shown, "submission rolls a fresh boss schedule")
	check(game.rule_hud.awake == game.awake, "the HUD displays the fresh schedule")
	await wait_for_finish()
	check(game.mc_body.position.is_equal_approx(game.EXIT_POSITION), "correct sneak reaches the far-right exit")
	check(game.mushroom_boss.is_awake == game.awake[game.SCHEDULE_LENGTH - 1],
		"mushroom follows the final timestep of the schedule after the full cycle")
	check(game.rule_hud.window_start == game.best_start, "HUD highlighted the successful start")
	check(game.rule_hud.window_length == game.best_length, "HUD highlighted the successful length")
	check(game.rule_hud.playhead == game.SCHEDULE_LENGTH - 1,
		"all 30 timesteps play and the playhead ends at timestep 29")
	await create_timer(1.15).timeout
	check(level.confirm_modal.visible, "success opens the completion modal")
	level.confirm_modal.hide()
	level._hide_all_windows()
	level.visible = true

	# ---- Direct Godot validation with a known schedule ----------------------
	var api = game.robot_api
	api.setup_sneak_schedule(SAMPLE, 4, 6)
	api.begin_run()
	var invalid_cases := [
		[], [4], [4, 6, 1], ["4", 6], [4, 2.5],
		[-1, 2], [4, 0], [4, -1], [28, 3], [30, 1],
	]
	for invalid_args in invalid_cases:
		var invalid_result: Dictionary = await api.dispatch("robot.sneak", invalid_args)
		check(invalid_result.has("error"), "invalid sneak arguments are rejected: %s" % [invalid_args])
	check(api._sneak_attempted_this_run == false, "invalid arguments do not consume the one attempt")
	# JSON sends whole numbers as floats; they must be accepted.
	var whole_floats: Dictionary = await api.dispatch("robot.sneak", [4.0, 6.0])
	check(whole_floats.get("value") == true, "whole float arguments are accepted")

	api.begin_run()
	var too_short: Dictionary = await api.dispatch("robot.sneak", [4, 5])
	check(too_short.get("value") == false, "safe but shorter run loses")
	check(too_short.get("sneak_outcome") == "too_short", "short window is reported as too_short")
	check("Too short" in str(too_short.get("message", "")), "short window has a helpful message")
	var second_call: Dictionary = await api.dispatch("robot.sneak", [4, 6])
	check(second_call.has("error") and "once per run" in str(second_call.get("error", "")),
		"a second sneak in one run is rejected")

	api.begin_run()
	var overlap: Dictionary = await api.dispatch("robot.sneak", [2, 4])
	check(overlap.get("value") == false, "window overlapping an awake timestep loses")
	check(overlap.get("sneak_outcome") == "awake", "overlap is reported as awake")
	check(int(overlap.get("awake_timestep", -1)) == 3, "earliest awake timestep is reported")
	check("woke at timestep 3" in str(overlap.get("message", "")), "overlap message names the timestep")

	api.begin_run()
	var success: Dictionary = await api.dispatch("robot.sneak", [4, 6])
	check(success.get("value") == true, "exact unique longest window succeeds")
	check(success.get("sneak_outcome") == "success", "success outcome is reported")

	api.begin_run()
	scene_manager.selected_level = 1
	var wrong_level: Dictionary = await api.dispatch("robot.sneak", [4, 6])
	check(wrong_level.has("error"), "robot.sneak is unavailable outside level 10")
	scene_manager.selected_level = 10
	api.begin_run()
	var blocked_move: Dictionary = await api.dispatch("robot.move_left", [1])
	check(blocked_move.has("error"), "ordinary robot movement is unavailable in the boss level")

	# ---- Real worker errors and failure flow --------------------------------
	use_known_schedule(SAMPLE)
	game.execute_code("robot.sneak(-1, 3)")
	await wait_for_finish()
	check("ValueError" in level.hint_label.text and "start must be at least 0" in level.hint_label.text,
		"validated start is reported through the Python runtime error path")
	check(api._sneak_attempted_this_run == false, "worker-side invalid arguments do not consume the attempt")

	use_known_schedule(SAMPLE)
	game.execute_code("robot.sneak(4, 5)\nprint('should not run')")
	await wait_for_finish()
	check(game.mushroom_boss.is_awake == true, "too-short window visibly wakes the mushroom")
	check(not level.output_text.text.contains("should not run"),
		"a failed sneak stops the player's code immediately")
	await create_timer(1.15).timeout
	check(level.retry_modal.visible, "too-short sneak opens the retry modal")
	check("Too short" in level.retry_modal.message_label.text,
		"too-short failure message reaches the modal")
	level.retry_modal.hide()

	use_known_schedule(SAMPLE)
	game.sneak_tick_seconds = 0.06
	var attempted_start := 2
	game.execute_code("robot.sneak(2, 4)")
	var max_x_before_start: float = game.START_POSITION.x
	while game.compiler.is_running and game.rule_hud.playhead < attempted_start:
		max_x_before_start = maxf(max_x_before_start, game.mc_body.position.x)
		await process_frame
	check(is_equal_approx(max_x_before_start, game.START_POSITION.x),
		"robot waits at START during every timestep before its sneak window")
	await wait_for_finish()
	check(game.rule_hud.playhead == game.SCHEDULE_LENGTH - 1,
		"a failed sneak still plays the full 30-timestep cycle")
	check(game.mushroom_boss.is_awake == true, "overlapping window visibly wakes the mushroom")
	check(game.mc_body.position.x > game.START_POSITION.x, "robot advanced through the safe tick before being caught")
	check(not game.mc_body.position.is_equal_approx(game.EXIT_POSITION), "caught robot never reaches the exit")
	await create_timer(1.15).timeout
	check(level.retry_modal.visible, "overlap sneak opens the retry modal")
	check("woke at timestep 3" in level.retry_modal.message_label.text,
		"overlap failure message reaches the modal")

	level.queue_free()
	await process_frame
	await process_frame
	print("Level 10 boss tests: %d failures" % failures)
	quit(1 if failures else 0)
