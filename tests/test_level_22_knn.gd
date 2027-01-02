extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_22_knn.gd
##
## Covers the real level UI, the canonical data contract, all eight symmetry
## transforms, independent KNN recomputation, the Python round trip, wrong /
## duplicate / banned actions, Stop mid-vote, and Stop mid-reveal rollback.

var failures: int = 0
var level
var game
var completed := false
var failed := false
var failed_message := ""
var python_output := ""
var python_errors: Array = []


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


func _on_python_output(text: String) -> void:
	python_output += text


func _on_python_error(error: Dictionary) -> void:
	python_errors.append(error)


func clear_run() -> void:
	completed = false
	failed = false
	failed_message = ""
	python_output = ""
	python_errors.clear()


func wait_for_finish(timeout_ms: int = 12000) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not game.compiler.is_running, "program finishes within test deadline")
	await process_frame


func wait_until(condition: Callable, timeout_ms: int = 3000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return bool(condition.call())


## Independent reference: plain arrays and their lexicographic sort. It mirrors
## the documented tie rule (distance, label, x, y, runtime sample index) but
## does not call any KNN production helper.
func reference_vote(runtime_samples: Array, query_x: int, query_y: int) -> Dictionary:
	var ranked: Array = []
	for sample_index in range(runtime_samples.size()):
		var sample: Dictionary = runtime_samples[sample_index]
		var dx: int = int(sample["x"]) - query_x
		var dy: int = int(sample["y"]) - query_y
		ranked.append([dx * dx + dy * dy, int(sample["label"]), int(sample["x"]), int(sample["y"]), sample_index])
	ranked.sort()
	var votes: Array = [0, 0]
	var top_indices: Array = []
	for rank in range(game.k):
		var entry: Array = ranked[rank]
		votes[int(entry[1])] += 1
		top_indices.append(int(entry[4]))
	return {"votes": votes, "prediction": 1 if int(votes[1]) > int(votes[0]) else 0, "top_indices": top_indices}


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 22
	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	game = level.game_map_scene
	game.level_completed.connect(_on_completed)
	game.level_failed.connect(_on_failed)
	game.compiler.output_received.connect(_on_python_output)
	game.compiler.execution_failed.connect(_on_python_error)

	# ---- registration, data, scene composition, initial views ----------------
	check(level.title_label.text == "Level 22", "level 22 loads in the real UI")
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_knn.gd", "KNN script is attached")
	check(game.get_node("Hud").get_parent() == game, "HUD is part of GameMapScene, not an external overlay")
	check(game.get_node("Hud/Margin/Layout").get_child_count() == 2, "HUD contains only the two-line readout like the early levels")
	check(game.classified_label.get_theme_font_size("font_size") == 18 and game.correct_predictions_label.get_theme_font_size("font_size") == 18, "both HUD lines use the simple early-level font size")
	check(game.get_node_or_null("Camera2D") == null, "KNN has no camera rig or movement guide")
	check(game.road.tile_set != null and game.road.get_used_cells().size() == 225, "the 15 x 15 road uses the existing TileMapLayer tileset")
	check(game.links_layer.z_index > game.markers_layer.z_index, "vote lines draw above the sprites so short neighbour links remain visible")
	check(game.dataset_bank.size() == 3, "three canonical datasets load from data/ai/knn")
	check(int(game.k) == 3 and int(game.board_width) == 15 and int(game.board_height) == 15, "K, width and height come from the canonical data")
	check(game.samples.size() == 32 and game.queries.size() == 8, "field starts with 32 samples and 8 queries")
	check(game.markers_layer.get_child_count() == 40, "32 sample views and 8 query views are attached")
	check(game._sample_views.size() == 32 and game._query_views.size() == 8, "marker view arrays match the data counts")
	var mission_body: String = level.MISSION_TEXT[22]["body"]
	check(mission_body.contains("8 / 8 accepted regardless of accuracy"), "mission explains that accuracy is diagnostic, not a pass threshold")
	check(mission_body.contains("l2_distance(point_a, point_b)"), "mission documents the L2 distance helper signature")
	check(mission_body.contains("l2_distance(query, sample)"), "mission shows how the query and sample fit the helper")
	check(mission_body.contains("CORRECT PREDICTIONS"), "mission explains the simplified HUD wording")
	check(mission_body.contains("previews its class and neighbours, then changes to the ground-truth colour before failing"), "mission explains the wrong-prediction feedback before failure")
	check(level.DEFAULT_CODE_TEXT[22].contains("# write your Code here!") and level.DEFAULT_CODE_TEXT[22].contains("prediction = None"), "student starter keeps the editable KNN working slots")
	check(level.DEFAULT_CODE_TEXT[22].split("\n").size() <= 10, "starter stays compact")
	check(level.DEFAULT_CODE_TEXT[22].contains("robot.classify(query_index, prediction)"), "starter ends by submitting the prediction placeholder")
	check(level.DEBUG_CODE_TEXT[22].contains("l2_distance(sample, query)"), "debug answer uses the same helper as the intended solution")

	for index in range(game.samples.size()):
		var sample_view = game._sample_views[index]
		check(sample_view.visible and not sample_view._is_query, "sample %d is a visible labelled sample" % index)
		check(sample_view._class_shape == int(game.samples[index]["label"]), "sample %d uses its class shape and colour" % index)
		check(not sample_view.glyph.visible, "sample %d has no H/D badge" % index)
	for index in range(game.queries.size()):
		var query_view = game._query_views[index]
		check(query_view.visible and query_view._is_query and query_view._class_shape == -1, "query %d starts neutral" % index)
		check(query_view.glyph.visible and query_view.glyph.text == "?", "query %d shows the unknown marker" % index)
	check(game.status_message == game.STATUS_READY, "initial status is READY")
	check(game.accepted_count == 0 and game.matches_truth == 0 and not game.truth_revealed, "initial counters are hidden/empty")
	check(game.classified_label.text == "CLASSIFIED: 0 / 8", "classified readout starts at zero")
	check(game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 8", "correct-prediction readout is hidden before the reveal")

	# ---- canonical data contract and every symmetry transform ----------------
	var raw_json = JSON.parse_string(FileAccess.get_file_as_string(game.DATA_PATH))
	check(raw_json is Dictionary, "canonical dataset JSON parses")
	var canonical: Array = raw_json["datasets"]
	check(canonical.size() == 3, "JSON contains exactly three canonical datasets")
	for source_index in range(canonical.size()):
		var source: Dictionary = canonical[source_index]
		check(source["samples"].size() == 32, "canonical dataset %d has 32 labelled samples" % source_index)
		check(source["queries"].size() == 8, "canonical dataset %d has 8 query points" % source_index)
		for orientation in range(8):
			var built: Dictionary = game._build_runtime_dataset(source, orientation, false, false)
			var built_samples: Array = built["samples"]
			var built_queries: Array = built["queries"]
			check(built_samples.size() == 32 and built_queries.size() == 8, "orientation %d keeps all data for %s" % [orientation, source["name"]])
			for sample_index in range(32):
				var raw_sample: Array = source["samples"][sample_index]
				var expected_position: Vector2i = game._orient_cell(int(raw_sample[0]), int(raw_sample[1]), orientation)
				var built_sample: Dictionary = built_samples[sample_index]
				check(int(built_sample["x"]) == expected_position.x and int(built_sample["y"]) == expected_position.y, "orientation %d transforms sample position %d" % [orientation, sample_index])
				check(int(built_sample["label"]) == int(raw_sample[2]), "orientation %d preserves sample label %d" % [orientation, sample_index])
			var truth_hits := 0
			for query_index in range(8):
				var raw_query: Dictionary = source["queries"][query_index]
				var built_query: Dictionary = built_queries[query_index]
				var expected_query_position: Vector2i = game._orient_cell(int(raw_query["x"]), int(raw_query["y"]), orientation)
				var expected_truth: int = int(game.label_values[str(raw_query["ground_truth"])])
				check(int(built_query["source_index"]) == int(raw_query["index"]), "orientation %d preserves source query index %d" % [orientation, query_index])
				check(int(built_query["x"]) == expected_query_position.x and int(built_query["y"]) == expected_query_position.y, "orientation %d transforms query %d" % [orientation, query_index])
				check(int(built_query["ground_truth"]) == expected_truth, "orientation %d keeps query %d truth" % [orientation, query_index])
				var reference: Dictionary = reference_vote(built_samples, expected_query_position.x, expected_query_position.y)
				check(built_query["neighbors"].size() == 3, "query %d exposes three neighbour lines" % query_index)
				check(built_query["votes"] == reference["votes"], "orientation %d query %d votes are recomputed from samples" % [orientation, query_index])
				check(int(built_query["prediction"]) == int(reference["prediction"]), "orientation %d query %d prediction is the KNN majority" % [orientation, query_index])
				for rank in range(3):
					check(int(built_query["neighbors"][rank]["sample_index"]) == int(reference["top_indices"][rank]), "orientation %d query %d neighbour rank %d uses distance order" % [orientation, query_index, rank])
				if int(built_query["prediction"]) == expected_truth:
					truth_hits += 1
			check(truth_hits == 7, "orientation %d: honest KNN matches canonical truth on 7 of 8, never 8 of 8" % orientation)
			var special: Dictionary = built_queries[7]
			check(int(special["source_index"]) == 7, "orientation %d keeps the teaching query at runtime index 7" % orientation)
			check(int(special["ground_truth"]) == 0 and int(special["prediction"]) == 1, "orientation %d special query is a genuine KNN misclassification" % orientation)
			check(int(special["votes"][0]) == 0 and int(special["votes"][1]) == 3, "orientation %d special query is a unanimous decoy vote" % orientation)

	# ---- anti-memorisation on real resets -----------------------------------
	var signatures: Dictionary = {}
	var datasets_seen: Dictionary = {}
	for attempt in range(24):
		game.level_reset()
		await process_frame
		var signature := "%s|%d|" % [game.dataset_name, game.current_dataset_index]
		for sample in game.samples:
			signature += "%d,%d,%d;" % [int(sample["x"]), int(sample["y"]), int(sample["label"])]
		signature += "|"
		for query in game.queries:
			signature += "%d,%d,%d;" % [int(query["x"]), int(query["y"]), int(query["source_index"])]
		signatures[signature] = true
		datasets_seen[game.dataset_name] = true
		check(int(game.queries[7]["source_index"]) == 7, "reset %d keeps the special query at index 7" % attempt)
		check(game.accepted_count == 0 and not game.truth_revealed, "reset %d clears progress" % attempt)
	check(datasets_seen.size() >= 2, "resets draw from multiple canonical fields")
	check(signatures.size() >= 8, "resets vary symmetry, sample order and query order")

	# ---- Python sees only public data; every other robot method is blocked ---
	clear_run()
	game.execute_code("assert k == 3\nassert len(samples) == 32 and len(queries) == 8\nassert set(samples[0].keys()) == {'x', 'y', 'label'}\nassert set(queries[0].keys()) == {'x', 'y'}\nassert callable(l2_distance)\nfor action in (robot.move_right, robot.rescue, robot.sneak, robot.scan, robot.get_state):\n    try:\n        action(0, 1) if action == robot.sneak else action()\n    except RuntimeError as error:\n        assert 'is not available in this level' in str(error)\n    else:\n        raise AssertionError('robot method was not blocked')\nprint('L2_HELPER_OK')\nprint('PUBLIC_DATA_AND_ALLOWLIST_OK')\n")
	await wait_for_finish()
	check(python_errors.is_empty(), "valid public data plus caught blocked-action errors finish cleanly")
	check(python_output.contains("PUBLIC_DATA_AND_ALLOWLIST_OK") and python_output.contains("L2_HELPER_OK"), "Python received only x/y/label fields, saw only classify allowed, and can call the pure distance helper")
	check(game.accepted_count == 0 and game.status_message == game.STATUS_READY and game.links_layer.get_child_count() == 0, "blocked actions never change board state")

	# ---- malformed classify arguments are rejected, not coerced -------------
	for bad_args in [[], [0], [0, 0, 0], ["0", 0], [0, "0"], [true, 0], [0, false], [1.5, 0], [0, 0.5], [-1, 0], [8, 0], [0, 2], [0, -1]]:
		var rejected: Dictionary = await game._handle_classify(bad_args, 0)
		check(str(rejected.get("error", "")).contains("robot.classify:"), "malformed args %s are rejected with a helpful API error" % str(bad_args))
		check(not bool(rejected.get("value", false)), "malformed args %s have no success value" % str(bad_args))
		check(game.accepted_count == 0 and game.status_message == game.STATUS_READY and game.links_layer.get_child_count() == 0, "malformed args %s leave the board untouched" % str(bad_args))

	# ---- duplicate accepted query is a RuntimeError; valid first call sticks -
	clear_run()
	var prediction_zero: int = int(game.queries[0]["prediction"])
	game.execute_code("robot.classify(0, %d)\nrobot.classify(0, %d)\n" % [prediction_zero, prediction_zero])
	await wait_for_finish()
	check(game.accepted_count == 1 and bool(game.accepted[0]), "first valid prediction is committed once")
	check(game.status_message == game.STATUS_READY and not game.truth_revealed, "duplicate does not reveal truth or complete")
	check(python_errors.size() == 1 and str(python_errors[0].get("message", "")).contains("already accepted"), "second classify raises a clear duplicate error into Python")
	check(game._query_views[0]._class_shape == prediction_zero and not game._query_views[0].glyph.visible, "accepted query keeps its predicted-class marker")
	check(game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 8" and game.classified_label.text == "CLASSIFIED: 1 / 8", "HUD counts only accepted calls and still hides truth")
	game.level_reset()
	await process_frame
	check(game.accepted_count == 0 and not bool(game.accepted[0]) and game._query_views[0].glyph.text == "?", "Reset restores neutral queries after an accepted call")
	check(game._query_views[0]._class_shape == -1 and game.classified_label.text == "CLASSIFIED: 0 / 8", "Reset removes accepted ring and count")

	# ---- wrong prediction: predicted preview -> evidence -> truth tween -> fail -
	clear_run()
	var wrong_zero: int = 1 - int(game.queries[0]["prediction"])
	var truth_zero: int = int(game.queries[0]["ground_truth"])
	var view_zero = game._query_views[0]
	game.execute_code("robot.classify(0, %d)" % wrong_zero)
	var wrong_feedback_seen: bool = await wait_until(func() -> bool: return game.status_message == game.STATUS_SIMULATING and game.links_layer.get_child_count() == 9, 3000)
	check(wrong_feedback_seen and not failed and game.accepted_count == 0, "wrong class first previews the submitted class and its neighbour evidence")
	check(view_zero._class_shape == wrong_zero and view_zero._ring_color == game._class_color(wrong_zero) and not view_zero.glyph.visible, "wrong preview uses the submitted class shape and colour, with no warning glyph yet")
	var truth_tween_seen: bool = await wait_until(func() -> bool: return view_zero._truth_tween != null, 3000)
	check(truth_tween_seen and not failed and game.links_layer.get_child_count() == 0, "after the evidence fades, a wrong prediction starts the truth-colour tween before failing")
	var tween_from_color: Color = view_zero._ring_color
	await create_timer(0.12).timeout
	check(not failed and not view_zero._ring_color.is_equal_approx(tween_from_color) and not view_zero._ring_color.is_equal_approx(game._class_color(truth_zero)), "the ring is between submitted and truth colours while the failure is still pending")
	check(view_zero._class_shape == wrong_zero and not view_zero.glyph.visible and view_zero._ring_color != view_zero.AMBER_COLOR, "the morph does not use the final-reveal amber ring or exclamation mark")
	await wait_for_finish(5000)
	check(failed and failed_message.contains("Incorrect prediction for query 0"), "after the truth-colour tween, wrong class emits the failure once")
	check(game.status_message == game.STATUS_INCORRECT, "wrong class sets the INCORRECT state")
	check(game.accepted_count == 0 and not bool(game.accepted[0]) and not completed, "wrong class is not accepted and never completes")
	check(game.matches_truth == 0 and not game.truth_revealed and game.links_layer.get_child_count() == 0, "wrong class reveals nothing and leaves no transient lines")
	check(view_zero._class_shape == truth_zero and view_zero._ring_color.is_equal_approx(game._class_color(truth_zero)) and view_zero.glyph.text == "?", "after failing, the query ends in the truth class colour and shape with no count or reveal")
	check(view_zero.sprite.modulate.is_equal_approx(view_zero.SURVIVOR_TINT if truth_zero == 0 else view_zero.DECOY_TINT) and not view_zero._revealed_mismatch, "the failed query also finishes with the truth-class sprite tint rather than the amber mismatch treatment")
	game.level_reset()
	await process_frame
	check(game.status_message == game.STATUS_READY and game.accepted_count == 0, "Reset recovers after a wrong prediction")
	check(view_zero._class_shape == -1 and view_zero.glyph.visible and view_zero._truth_tween == null, "Reset clears the failed prediction's truth-coloured marker")

	# ---- Stop during the new truth tween cancels without a failure modal ------
	var original_wrong_tween: float = game.wrong_prediction_tween_duration
	game.wrong_prediction_tween_duration = 0.8
	clear_run()
	prediction_zero = int(game.queries[0]["prediction"])
	game.execute_code("robot.classify(0, %d)" % (1 - prediction_zero))
	var wrong_tween_started: bool = await wait_until(func() -> bool: return game._query_views[0]._truth_tween != null and not failed, 3000)
	check(wrong_tween_started, "wrong class reaches its truth-colour tween before Stop is pressed")
	game.stop_code()
	var wrong_stop_settled: bool = await wait_until(func() -> bool: return game._active_request_ticket == -1 and game._active_query_index == -1, 3000)
	check(wrong_stop_settled, "the interrupted wrong-prediction handler releases its request")
	await wait_for_finish()
	check(game.status_message == game.STATUS_READY and game.accepted_count == 0 and not failed and not completed, "Stop mid-tween is not a wrong answer or a completion")
	check(game._query_views[0]._class_shape == -1 and game._query_views[0].glyph.visible and game._query_views[0]._truth_tween == null, "Stop cancels the colour morph and restores the unknown query")
	game.wrong_prediction_tween_duration = original_wrong_tween

	# ---- Reset during a wrong tween cannot spoil the next run's request -------
	game.wrong_prediction_tween_duration = 0.6
	clear_run()
	prediction_zero = int(game.queries[0]["prediction"])
	game.execute_code("robot.classify(0, %d)" % (1 - prediction_zero))
	var reset_tween_started: bool = await wait_until(func() -> bool: return game._query_views[0]._truth_tween != null, 3000)
	check(reset_tween_started, "wrong class reaches its tween before Reset starts a fresh attempt")
	game.level_reset()
	await process_frame
	clear_run()
	var fresh_prediction: int = int(game.queries[0]["prediction"])
	game.execute_code("robot.classify(0, %d)" % fresh_prediction)
	var fresh_accepted: bool = await wait_until(func() -> bool: return game.accepted_count == 1 and game.status_message == game.STATUS_READY, 4000)
	check(fresh_accepted and not failed and not completed, "the old wrong-prediction timer cannot fail or clear the next accepted run")
	check(bool(game.accepted[0]) and game._query_views[0]._class_shape == fresh_prediction and game._active_request_ticket == -1, "the fresh accepted marker survives the stale wrong-prediction coroutine")
	check(game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 8" and not game.truth_revealed, "the fresh accepted run keeps the truth hidden")
	game.wrong_prediction_tween_duration = original_wrong_tween
	game.level_reset()
	await process_frame

	# ---- Submitting truth on the special query is still a wrong KNN vote ------
	clear_run()
	var special_wrong: int = 1 - int(game.queries[7]["prediction"])
	check(special_wrong == int(game.queries[7]["ground_truth"]) and special_wrong == 0, "the special query's wrong KNN submission is already truth-coloured")
	game.execute_code("robot.classify(7, %d)" % special_wrong)
	var special_pulse_seen: bool = await wait_until(func() -> bool: return game.status_message == game.STATUS_SIMULATING and game.links_layer.get_child_count() == 0 and game._query_views[7]._tween != null, 3000)
	check(special_pulse_seen and game._query_views[7]._truth_tween == null and not failed and game.accepted_count == 0, "the already-truth-coloured special query pulses instead of morphing, and is not accepted")
	await wait_for_finish(5000)
	check(failed and failed_message.contains("Incorrect prediction for query 7") and game.status_message == game.STATUS_INCORRECT, "the special query still fails when the submission disagrees with KNN even though it matches hidden truth")
	check(game._query_views[7]._class_shape == 0 and game._query_views[7]._ring_color.is_equal_approx(game.SURVIVOR_COLOR) and not game._query_views[7]._revealed_mismatch and not game._query_views[7].glyph.visible, "the failed special submission keeps its survivor colour without the final-reveal exclamation marker")
	check(game.accepted_count == 0 and not completed and not game.truth_revealed, "the special wrong submission does not count or reveal truth")
	game.level_reset()
	await process_frame
	clear_run()

	# ---- Stop mid-vote: nothing is committed and the marker is restored ------
	var original_vote_hold: float = game.vote_hold_duration
	game.vote_hold_duration = 1.2
	clear_run()
	prediction_zero = int(game.queries[0]["prediction"])
	game.execute_code("robot.classify(0, %d)" % prediction_zero)
	var voting_seen: bool = await wait_until(func() -> bool: return game.status_message == game.STATUS_SIMULATING and game.links_layer.get_child_count() == 9, 3000)
	check(voting_seen and game.accepted_count == 0 and not game.truth_revealed, "active vote shows three neighbour links while acceptance is still pending")
	check(game._query_views[0]._class_shape == prediction_zero and game.status_message == game.STATUS_SIMULATING, "active vote previews its ring and updates status")
	check(game.classified_label.text == "CLASSIFIED: 0 / 8" and game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 8", "HUD stays on its two simple counters while a prediction is previewed")
	game.stop_code()
	await wait_for_finish()
	check(game.accepted_count == 0 and not bool(game.accepted[0]) and game.status_message == game.STATUS_READY, "Stop during feedback does not commit the pending acceptance")
	check(game.links_layer.get_child_count() == 0 and game._query_views[0]._class_shape == -1 and game._query_views[0].glyph.text == "?", "Stop clears the links, preview ring and restores the unknown query")
	check(not failed and not completed and not game.truth_revealed, "Stop is not a wrong answer, completion or truth reveal")
	game.vote_hold_duration = original_vote_hold

	# ---- Stop mid-final-reveal rolls back the tentative eighth acceptance ----
	var original_reveal_step: float = game.reveal_step_duration
	game.reveal_step_duration = 1.0
	game.level_reset()
	await process_frame
	clear_run()
	game.execute_code(level.DEBUG_CODE_TEXT[22])
	# Eight full classification feedbacks (about 6 s) happen before the reveal
	# starts; allow enough real time for all of them plus the first reveal step.
	var reveal_seen: bool = await wait_until(func() -> bool: return game.status_message == game.STATUS_REVEALING and game.accepted_count == 8, 30000)
	check(reveal_seen and not game.truth_revealed, "all eight accepted predictions start an incremental, initially uncommitted truth reveal")
	check(game.classified_label.text == "CLASSIFIED: 8 / 8", "HUD shows eight classified predictions during the reveal")
	game.stop_code()
	var rolled_back: bool = await wait_until(func() -> bool: return game.accepted_count == 7 and game.status_message == game.STATUS_READY and game._active_request_ticket == -1, 4000)
	check(rolled_back, "Stop during reveal rolls back the tentative eighth acceptance")
	check(not bool(game.accepted[7]) and bool(game.accepted[0]) and not game.truth_revealed and not completed, "rollback keeps seven prior acceptances and hides all truth")
	check(game._query_views[7]._class_shape == -1 and game._query_views[7].glyph.text == "?", "rolled-back query returns to the neutral unknown marker")
	check(game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 8" and game.classified_label.text == "CLASSIFIED: 7 / 8", "rolled-back HUD hides truth and counts seven")
	check(game.matches_truth == 0 and game.links_layer.get_child_count() == 0, "rollback clears partial matches and transient overlays")
	game.reveal_step_duration = original_reveal_step

	# ---- Reset + immediate new run supersedes a still-awaited reveal ----------
	# A timed-out coroutine from the old run must not later roll back or relabel
	# the fresh run's accepted predictions.
	game.reveal_step_duration = 1.0
	game.level_reset()
	await process_frame
	clear_run()
	game.execute_code(level.DEBUG_CODE_TEXT[22])
	var reveal_before_reset: bool = await wait_until(func() -> bool: return game.status_message == game.STATUS_REVEALING and game.accepted_count == 8, 30000)
	check(reveal_before_reset, "second run reaches the reveal before Reset is pressed")
	game.level_reset()
	await process_frame
	check(game.status_message == game.STATUS_READY and game.accepted_count == 0 and not game.truth_revealed, "Reset during reveal immediately clears all progress and truth")
	game.reveal_step_duration = original_reveal_step
	clear_run()
	game.execute_code(level.DEBUG_CODE_TEXT[22])

	# ---- the real debug solution through the real Python worker --------------
	await wait_for_finish(15000)
	check(completed and not failed, "honest KNN solution completes through the real Python worker")
	check(python_errors.is_empty(), "debug solution produces no Python/runtime errors")
	check(python_output.contains("Query 0 votes") and python_output.contains("Query 7 votes"), "debug solution computes and prints all eight votes")
	check(game.accepted_count == 8 and game.truth_revealed and game.status_message == game.STATUS_COMPLETED, "eight accepted calls reveal truth and complete the run")
	check(game.classified_label.text == "CLASSIFIED: 8 / 8" and game.correct_predictions_label.text == "CORRECT PREDICTIONS: 7 / 8", "completion requires 8 / 8 accepted even though honest accuracy is 7 / 8")
	check(game.matches_truth == 7, "logic retains the diagnostic accuracy after completion")
	check(game.links_layer.get_child_count() == 0, "neighbour links are cleared before completion")
	var mismatches := 0
	for query_index in range(game.queries.size()):
		var query: Dictionary = game.queries[query_index]
		var view = game._query_views[query_index]
		var truth_class: int = int(query["ground_truth"])
		var predicted_class: int = int(query["prediction"])
		var was_wrong: bool = truth_class != predicted_class
		check(view._class_shape == truth_class and view._revealed_mismatch == was_wrong, "final marker %d shows ground truth with mismatch=%s" % [query_index, str(was_wrong)])
		if was_wrong:
			mismatches += 1
			check(view.glyph.visible and view.glyph.text == "!", "the one wrong KNN prediction gets the amber exclamation marker")
			check(view._ring_color == view.AMBER_COLOR, "the mismatch ring is amber rather than a class colour")
		else:
			check(not view.glyph.visible, "correct predictions reveal truth without a warning glyph")
	check(mismatches == 1 and int(game.queries[7]["ground_truth"]) == 0 and int(game.queries[7]["prediction"]) == 1, "the revealed teaching error is the special query at runtime index 7")

	# ---- completion still resets into a fresh run ----------------------------
	game.level_reset()
	await process_frame
	check(game.status_message == game.STATUS_READY and game.accepted_count == 0 and game.matches_truth == 0 and not game.truth_revealed, "Reset after completion returns to a fresh run")
	check(game.classified_label.text == "CLASSIFIED: 0 / 8" and game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 8", "Reset after completion clears both HUD counters")
	check(game._query_views[0]._class_shape == -1 and game._query_views[7]._class_shape == -1, "Reset after completion restores neutral query markers")

	level.queue_free()
	await process_frame
	await process_frame
	scene_manager.debug_mode = false
	scene_manager.selected_level = 1
	print("Level 22 KNN Echoes tests: %d failures" % failures)
	quit(1 if failures else 0)
