extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_23_probability_bucket.gd
##
## Covers the Naive Bayes demo end to end: real UI/data contract, independent
## probability recomputation, scripted positions and colour dimming, RPC
## validation, Python round trip, Stop/Reset recovery and final truth reveal.

var failures: int = 0
var level
var game
var completed := 0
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
	completed += 1


func _on_failed(message: String) -> void:
	failed = true
	failed_message = message


func _on_python_output(text: String) -> void:
	python_output += text


func _on_python_error(error: Dictionary) -> void:
	python_errors.append(error)


func clear_run() -> void:
	completed = 0
	failed = false
	failed_message = ""
	python_output = ""
	python_errors.clear()


func fast_timing() -> void:
	game.dim_duration = 0.0
	game.rise_duration = 0.0
	game.hold_duration = 0.0
	game.restore_duration = 0.0
	game.reveal_step_duration = 0.0


func wait_for_finish(timeout_ms: int = 12000) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not game.compiler.is_running, "program finishes within test deadline")
	await process_frame
	await process_frame


func wait_until(condition: Callable, timeout_ms: int = 4000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not bool(condition.call()) and Time.get_ticks_msec() < deadline:
		await process_frame
	return bool(condition.call())


func send_camera_key(keycode: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = pressed
	Input.parse_input_event(event)


func run_source(source: String) -> void:
	clear_run()
	level.code_text_edit.text = source
	level.submit_button.pressed.emit()
	await wait_for_finish()


func check_all_restored(label: String, allow_lifting: bool = false) -> void:
	var all_vivid := true
	var all_masks := true
	var all_home := true
	for piece in game.pieces:
		if piece.dim_amount > 0.001:
			all_vivid = false
		if piece.z_index != 0:
			all_masks = false
		if not piece.position.is_equal_approx(piece.home_position):
			all_home = false
	if allow_lifting:
		check(game._lifted_pieces.size() > 0, label + ": evidence is actually lifted")
	else:
		check(game._lifted_pieces.is_empty(), label + ": no piece stays marked as lifted")
		check(all_home, label + ": every piece is back at its scripted position")
		check(all_vivid, label + ": every dim amount returns to zero")
		check(all_masks, label + ": drawing priority returns to normal")


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 23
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

	# ---- registration, simple readout and explicit Mission -----------------
	check(level.title_label.text == "Level 23", "level 23 loads in the real UI")
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_probability_bucket.gd", "Probability Bucket script is attached")
	check(game.get_node("Hud").get_parent() == game, "HUD is a direct part of the GameMapScene")
	check(game.get_node("Hud/Margin/Layout").get_child_count() == 3, "HUD contains the two counts and one calculation line")
	check(game.classified_label.text == "CLASSIFIED: 0 / 10", "classified starts at zero")
	check(game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 10", "correct predictions are hidden before reveal")
	check(game.classified_label.get_theme_font_size("font_size") == 18 and game.correct_predictions_label.get_theme_font_size("font_size") == 18, "HUD matches the plain early-level typography")
	check(game.calculation_label.text == game.CALCULATION_IDLE and game.calculation_label.get_theme_font_size("font_size") == 16, "HUD has a smaller idle calculation line before any call")
	check(game.get_node_or_null("Camera2D") == null, "Probability Bucket has no camera rig or movement guide")
	check(game.get_node_or_null("QueryBoard") == null and game.find_children("*", "GridContainer", true, false).is_empty(), "queries are no longer listed in a HUD board")
	check(game._query_views.size() == 10 and game.queries_layer.get_child_count() == 10, "ten query pieces live in the game map's own scene layer")
	check(game.get_node_or_null("Walls") == null and game.pieces_layer.get_parent() == game, "the bucket has no physics walls and the pieces belong to the map scene")
	check(game.pieces_layer.z_index > 0 and game.queries_layer.z_index > game.pieces_layer.z_index and game.get_node("Hud").z_index > game.queries_layer.z_index, "query silhouettes sit above the training objects and below the HUD")
	var mission: String = level.MISSION_TEXT[23]["body"]
	check(level.MISSION_TEXT[23]["title"] == "Probability Bucket · Naive Bayes", "Mission names the model")
	for phrase in ["36", "red", "blue", "yellow", "robot.prior_probability(color)", "robot.conditional_probability(color, shape=None, size=None)", "P(evidence | color)", "exactly one", "P(c) × P(shape | c) × P(size | c)", "robot.classify(query_index, predicted_color)", "best-effort guesses"]:
		check(mission.contains(phrase), "Mission explains: " + phrase)
	check(not level.DEFAULT_CODE_TEXT[23].contains("robot.prior_probability("), "starter does not crowd its small outline with full API documentation")
	check(level.DEFAULT_CODE_TEXT[23].split("\n").size() <= 8 and level.DEFAULT_CODE_TEXT[23].contains("TODO"), "starter is a short query-loop skeleton")
	check(level.DEBUG_CODE_TEXT[23].contains("robot.prior_probability") and level.DEBUG_CODE_TEXT[23].contains("robot.conditional_probability") and level.DEBUG_CODE_TEXT[23].contains("robot.classify"), "debug solution uses the probability instrument and submits predictions")

	# ---- dataset contract, counts and independently derived predictions ---
	var raw = JSON.parse_string(FileAccess.get_file_as_string(game.DATA_PATH))
	check(raw is Dictionary, "Probability Bucket JSON parses")
	check(game.samples.size() == 36 and game.queries.size() == 10, "36 samples and 10 queries load from data/ai/naive_bayes")
	check(game.colors == ["red", "blue", "yellow"] and game.shapes == ["triangle", "square", "circle"] and game.sizes == ["small", "large"], "category lists match the mission")
	var counts := {}
	for sample in game.samples:
		var key: String = "%s|%s|%s" % [sample["color"], sample["shape"], sample["size"]]
		counts[key] = int(counts.get(key, 0)) + 1
	check(counts.get("red|triangle|small", 0) == 2 and counts.get("red|triangle|large", 0) == 3 and counts.get("yellow|triangle|large", 0) == 1, "contingency table includes every intended cell")
	check(counts.size() == 18 and int(counts.get("red|triangle|small", 0)) > 0 and int(counts.get("yellow|circle|small", 0)) > 0, "every colour × shape × size combination has at least one sample")
	check(game._prior_value("red") == 15.0 / 36.0 and game._prior_value("blue") == 12.0 / 36.0 and game._prior_value("yellow") == 9.0 / 36.0, "priors match the actual training counts")
	check(game._prior_value("purple") == 0.0 and game._conditional_value("purple", "shape", "triangle") == 0.0, "unknown valid categories count zero without dividing by zero")
	for color_name in game.colors:
		for shape_name in game.shapes:
			var numerator: int = int(counts.get("%s|%s|small" % [color_name, shape_name], 0)) + int(counts.get("%s|%s|large" % [color_name, shape_name], 0))
			check(is_equal_approx(game._conditional_value(color_name, "shape", shape_name), float(numerator) / float(int(counts.get(color_name + "|triangle|small", 0)) + int(counts.get(color_name + "|triangle|large", 0)) + int(counts.get(color_name + "|square|small", 0)) + int(counts.get(color_name + "|square|large", 0)) + int(counts.get(color_name + "|circle|small", 0)) + int(counts.get(color_name + "|circle|large", 0)))), "P(%s shape | %s colour) uses the colour's count as denominator" % [shape_name, color_name])
	check(not is_equal_approx(game._conditional_value("yellow", "shape", "triangle"), 4.0 / 13.0), "likelihood is P(shape | colour), not the reverse posterior direction")
	var expected_predictions := {
		"triangle|small": "yellow", "triangle|large": "red", "square|small": "blue",
		"square|large": "blue", "circle|small": "red", "circle|large": "red",
	}
	for key in expected_predictions:
		var parts: PackedStringArray = str(key).split("|")
		check(game._naive_bayes_prediction(parts[0], parts[1]) == expected_predictions[key], "Naive Bayes argmax for %s is %s" % [key, expected_predictions[key]])
	var wrong_truth_indices: Array = []
	for query_index in range(game.queries.size()):
		var query: Dictionary = game.queries[query_index]
		check(str(query["prediction"]) == game._naive_bayes_prediction(str(query["shape"]), str(query["size"])), "query %d prediction is recomputed from public samples" % query_index)
		if str(query["prediction"]) != str(query["ground_truth"]):
			wrong_truth_indices.append(query_index)
	check(game.queries[8]["shape"] == "circle" and game.queries[8]["size"] == "small" and game.queries[8]["ground_truth"] == "red" and game.queries[8]["prediction"] == "red", "Q9 is a correctly predicted small red circle")
	check(game.queries[9]["shape"] == "square" and game.queries[9]["size"] == "large" and game.queries[9]["ground_truth"] == "blue" and game.queries[9]["prediction"] == "blue", "Q10 is a correctly predicted large blue square")
	check(wrong_truth_indices == [1, 7], "hidden ground truth disagrees with the model only at queries 2 and 8")
	check(level.MISSION_TEXT[23]["body"].to_lower().contains("two"), "Mission hints that some guesses disagree with reality")
	check(mission.contains("training objects are grouped on the left") and mission.contains("grey silhouettes on the right") and mission.contains("odd-numbered (small) queries form the far-right column") and mission.contains("even-numbered (large) queries form the column beside them"), "Mission explains that the training set is on the left and the query set is on the right")

	# ---- ten grey query silhouettes at scripted positions beside training --
	var query_positions: Array = []
	var neutral_grey: Color = game.PIECE_SCRIPT.PIECE_COLORS[game.NEUTRAL_COLOR_NAME]
	for query_index in range(10):
		var view = game._query_views[query_index]
		var query: Dictionary = game.queries[query_index]
		query_positions.append(view.position)
		check(view.get_parent() == game.queries_layer and not game.get_node("Hud").is_ancestor_of(view), "query %d is a world-space bucket piece, not HUD content" % (query_index + 1))
		check(view.get_class() == "Node2D" and not view is PhysicsBody2D and not view is CanvasLayer and view.get_child_count() == 0, "query %d is a plain drawn shape with no physics or label child" % (query_index + 1))
		check(view.home_position == game.QUERY_SLOTS[query_index] and view.position == view.home_position and game.BUCKET_RECT.has_point(view.position), "query %d rests at its authored position beside the dataset" % (query_index + 1))
		check(view.query_number == query_index + 1 and view._caption_text() == "Q%d" % (query_index + 1), "query %d carries its one-based call index" % (query_index + 1))
		check(view.piece_shape == str(query["shape"]) and view.piece_size == str(query["size"]), "query %d visibly shows the shape and size supplied to Python" % (query_index + 1))
		check(view._base_radius() == (19.0 if view.piece_size == "large" else 12.0), "query %d draws at the size of its feature value" % (query_index + 1))
		if query_index % 2 == 0:
			check(view.position.x > 630.0 and view.piece_size == "small", "odd-numbered query %d is small and sits in the far-right column" % (query_index + 1))
		else:
			check(view.position.x > 530.0 and view.position.x < 630.0 and view.piece_size == "large", "even-numbered query %d is large and sits in the next right-hand column" % (query_index + 1))
		check(view.dim_amount == 0.0 and view.piece_color_name == game.NEUTRAL_COLOR_NAME and view._paint_color().is_equal_approx(neutral_grey), "query %d starts as neutral grey, hiding every colour class including its ground truth" % (query_index + 1))
		check(neutral_grey.s == 0.0 and not view.show_wrong_mark and not view._caption_text().contains("!"), "query %d starts with no colour or error hint" % (query_index + 1))
		for training_piece in game.pieces:
			check(view.position.distance_to(training_piece.position) >= 48.0, "query %d keeps clear of every training sample" % (query_index + 1))
			check(view.position.x - training_piece.position.x >= 80.0, "query %d sits on the right and its training sample %d sits to the left with a clear gap" % [query_index + 1, game.pieces.find(training_piece) + 1])
	check(query_positions.size() == 10 and _distinct_positions(query_positions).size() == 10, "all ten query pieces have distinct scripted positions")

	# ---- 36 visual samples at fixed, scripted positions --------------------
	check(game.pieces.size() == 36, "36 scripted pieces exist")
	var piece_signatures := {}
	var positions_are_valid := true
	for piece in game.pieces:
		check(piece.get_class() == "Node2D" and not piece is PhysicsBody2D and not piece is CollisionObject2D, "every toy is a plain Node2D with no physics body")
		check(piece.get_child_count() == 0, "every toy has no collision shape or physics child")
		check(piece.position == piece.home_position and posmod(piece.rotation, TAU) == 0.0, "every toy starts upright at its authored position")
		if not game.BUCKET_RECT.has_point(piece.position) or piece.position.distance_to(piece.home_position) > 0.001:
			positions_are_valid = false
		check(piece.home_position.x < game.BUCKET_RECT.get_center().x and piece.home_position.x < 380.0, "every training object belongs to the left-hand training set")
		var sign_key: String = "%s|%s|%s" % [piece.piece_color_name, piece.piece_shape, piece.piece_size]
		piece_signatures[sign_key] = int(piece_signatures.get(sign_key, 0)) + 1
	check(positions_are_valid, "every toy is inside the bucket at its unique scripted home")
	check(piece_signatures == counts, "visual pieces are the same multiset as the 36 public training rows")
	var home_positions: Array = game.pieces.map(func(piece): return piece.position)
	check(home_positions.size() == 36 and home_positions.size() == _distinct_positions(home_positions).size(), "all 36 scripted positions are distinct")
	var no_overlaps := true
	for first in range(game.pieces.size()):
		for second in range(first + 1, game.pieces.size()):
			if game.pieces[first].position.distance_to(game.pieces[second].position) < 41.0:
				no_overlaps = false
	check(no_overlaps, "scripted rows leave clear space between every pair of toys")
	fast_timing()
	game.level_reset()
	check(game.pieces.size() == 36, "Reset rebuilds all 36 scripted pieces")
	check(game.pieces.map(func(piece): return piece.position) == home_positions, "Reset reproduces exactly the same positions")
	check(game.find_children("*", "PhysicsBody2D", true, false).is_empty() and game.find_children("*", "CollisionShape2D", true, false).is_empty(), "the level contains no physics bodies or collision shapes")
	await create_timer(0.30).timeout
	check(game.pieces.all(func(piece): return piece.position == piece.home_position), "pieces never move on their own")

	# ---- camera pan, zoom and reset only move the parent transform ---------
	var initial_camera_position: Vector2 = game.position
	var initial_camera_scale: Vector2 = game.scale
	var start_y: float = game.position.y
	send_camera_key(KEY_W, true)
	check(await wait_until(func(): return game.position.y > start_y + 30.0, 1500), "W actually pans GameMapScene")
	send_camera_key(KEY_W, false)
	await process_frame
	await process_frame
	check(game.pieces.all(func(piece): return piece.position == piece.home_position), "panning does not change any piece's scripted position")
	check(game._lifted_pieces.is_empty() and game.pieces.all(func(piece): return piece.dim_amount == 0.0), "panning does not trigger feedback or dimming")

	var start_scale: float = game.scale.x
	send_camera_key(KEY_E, true)
	check(await wait_until(func(): return game.scale.x > start_scale + 0.01, 1500), "E actually zooms GameMapScene")
	send_camera_key(KEY_E, false)
	await process_frame
	await process_frame
	check(game.pieces.all(func(piece): return piece.position == piece.home_position), "zooming does not change any piece's scripted position")

	send_camera_key(KEY_R, true)
	check(await wait_until(func(): return level.is_resetting_camera, 1500), "R starts the camera reset tween")
	send_camera_key(KEY_R, false)
	check(game.pieces.all(func(piece): return piece.position == piece.home_position), "camera reset tween leaves every scripted position unchanged")
	check(await wait_until(func(): return not level.is_resetting_camera, 2000), "camera reset finishes")
	check(game.position.is_equal_approx(initial_camera_position) and game.scale.is_equal_approx(initial_camera_scale), "R restores the original camera position and zoom")
	check(game.pieces.all(func(piece): return piece.position == piece.home_position), "pieces stay at home after the reset tween")

	# ---- invalid direct calls never animate, score or retract progress ------
	clear_run()
	var bad_prior_args: Array = [[], ["red", "blue"], [1], [null], [true]]
	for bad_args in bad_prior_args:
		var reply: Dictionary = await game._handle_prior(bad_args, 0)
		check(reply.has("error") and not reply.has("value"), "prior rejects malformed arguments")
	check(game._lifted_pieces.is_empty() and game.status_message == game.STATUS_READY and game.accepted_count == 0, "rejected prior calls do nothing")
	var bad_conditional_args: Array = [
		["red", "triangle"], ["red", "triangle", "small", "extra"], [1, "triangle", null],
		["red", "triangle", "small"], ["red", null, null], ["red", 4, null],
		["red", null, 3], [null, "triangle", null],
	]
	for bad_args in bad_conditional_args:
		var reply: Dictionary = await game._handle_conditional(bad_args, 0)
		check(reply.has("error") and not reply.has("value"), "conditional rejects malformed/both/neither evidence arguments")
	check(game._lifted_pieces.is_empty() and game.status_message == game.STATUS_READY and game.accepted_count == 0, "rejected conditional calls do nothing")
	var bad_classify_args: Array = [
		[], [0], [0, "yellow", "extra"], [true, "yellow"], [1.5, "yellow"], ["0", "yellow"],
		[-1, "yellow"], [10, "yellow"], [0, 0], [0, null], [0, "YELLOW"], [0, "purple"], [0, true],
	]
	for bad_args in bad_classify_args:
		var reply: Dictionary = await game._handle_classify(bad_args, 0)
		check(reply.has("error") and reply.get("error", "").begins_with("robot.classify:"), "classify rejects non-whole index, wrong range or invalid colour")
	check(game.accepted_count == 0 and not failed and game.status_message == game.STATUS_READY and not game.truth_revealed, "invalid classify values do not count or fail the attempt")

	# ---- real Python round trip: priors, likelihood direction, zero counts ---
	clear_run()
	fast_timing()
	await run_source("""
assert abs(robot.prior_probability("red") - 15 / 36) < 1e-9
assert abs(robot.prior_probability("blue") - 12 / 36) < 1e-9
assert abs(robot.prior_probability("yellow") - 9 / 36) < 1e-9
assert robot.prior_probability("purple") == 0.0
assert abs(robot.conditional_probability("yellow", shape="triangle") - 5 / 9) < 1e-9
assert abs(robot.conditional_probability("red", size="small") - 5 / 15) < 1e-9
assert robot.conditional_probability("red", shape="purple") == 0.0
assert robot.conditional_probability("purple", size="large") == 0.0
print("PROBABILITIES_OK")
""")
	check(python_errors.is_empty(), "valid probability calls return floats without a worker error")
	check(python_output.contains("PROBABILITIES_OK"), "Python received the expected conditional likelihoods and zero counts")
	check(not failed and completed == 0 and game.accepted_count == 0 and not game.truth_revealed, "inspecting probabilities alone does not classify or complete")
	check_all_restored("after probability-only program")

	# ---- invalid wire calls surface as Python RuntimeError, no progress -----
	clear_run()
	await run_source("robot.conditional_probability('red', shape='triangle', size='small')")
	check(python_errors.size() == 1 and str(python_errors[0].get("message", "")).contains("exactly one of shape or size"), "both shape and size raises a clear RuntimeError in Python")
	check(game.accepted_count == 0 and not failed and not game.truth_revealed, "malformed conditional does not claim progress")
	clear_run()
	await run_source("robot.conditional_probability('red')")
	check(python_errors.size() == 1 and str(python_errors[0].get("message", "")).contains("exactly one of shape or size"), "neither shape nor size is rejected too")
	clear_run()
	await run_source("robot.prior_probability('red', 'extra')")
	check(python_errors.size() == 1, "wrong argument count raises in Python")
	clear_run()
	await run_source("robot.classify(0, 'purple')")
	check(python_errors.size() == 1 and not failed and game.accepted_count == 0, "unknown predicted colour is an error, not a failed guess")
	clear_run()
	await run_source("robot.move_right()")
	check(not game._is_call_allowed("robot.move_right") and not game._is_call_allowed("robot.rescue"), "movement and rescue are not in the Probability Bucket allowlist")
	check(not failed and game.accepted_count == 0 and level.hint_label.text.contains("not available in this level"), "disallowed robot action is rejected before any scene effect")

	# ---- accepted predictions, duplicate protection and wrong-colour failure -
	clear_run()
	await run_source("print(robot.classify(0, 'yellow'))\nprint(robot.classify(0, 'yellow'))")
	check(game.accepted_count == 1 and game.accepted[0] and not game.accepted[1], "first classify call counts once")
	check(python_errors.size() == 1 and str(python_errors[0].get("message", "")).contains("already accepted"), "duplicate classify raises without adding a count")
	check(python_output.contains("True"), "robot.classify returns True for an accepted prediction")
	check(game.status_message == game.STATUS_READY and not failed and not completed and not game.truth_revealed, "partial run exposes no truth and does not finish")
	check(game.classified_label.text == "CLASSIFIED: 1 / 10" and game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 10", "HUD increments only accepted predictions while truth stays hidden")
	var q0_view = game._query_views[0]
	check(q0_view.piece_color_name == "yellow" and q0_view._paint_color().is_equal_approx(game.PIECE_SCRIPT.PIECE_COLORS["yellow"]) and not q0_view.show_wrong_mark, "accepted query silhouette displays its predicted colour without spoiling truth")
	clear_run()
	game.level_reset()
	check(game.accepted_count == 0 and not game.accepted[0] and q0_view.piece_color_name == game.NEUTRAL_COLOR_NAME and q0_view._paint_color().is_equal_approx(neutral_grey), "reset clears accepted predictions and restores the neutral grey query")
	clear_run()
	await run_source("robot.classify(0, 'blue')")
	check(failed and failed_message.contains("Incorrect colour for query 0"), "wrong prediction reports a clear failure")
	check(game.accepted_count == 0 and not game.accepted[0] and game.status_message == game.STATUS_INCORRECT and not completed and not game.truth_revealed, "wrong prediction gives no count, truth or completion")
	check(q0_view.piece_color_name == game.NEUTRAL_COLOR_NAME and not q0_view.show_wrong_mark, "a wrong submission leaves the query grey without revealing its class")
	clear_run()
	game.level_reset()
	check(game.status_message == game.STATUS_READY and not failed and game.accepted_count == 0, "reset recovers from a wrong prediction")

	# ---- prior feedback: lift only red, grey every other colour economically -
	clear_run()
	game.dim_duration = 0.10
	game.rise_duration = 0.30
	game.hold_duration = 1.15
	game.restore_duration = 0.16
	level.code_text_edit.text = "print(round(robot.prior_probability('red'), 6))"
	level.submit_button.pressed.emit()
	check(await wait_until(func(): return game.status_message == game.STATUS_SIMULATING and game._lifted_pieces.size() == 15), "red prior starts a visible simulation")
	check(game.calculation_label.text == 'CALCULATING: robot.prior_probability("red")', "HUD names the prior call while its animation runs")
	check(await wait_until(func(): return game.dim_duration > 0.0 and _all_other_colours_dimmed("red")), "non-red pieces reach a greyed-out state")
	check_all_restored("during prior feedback", true)
	check(game._query_views.all(func(view): return view.piece_color_name == game.NEUTRAL_COLOR_NAME and view._paint_color().is_equal_approx(neutral_grey) and view.dim_amount == 0.0 and view.position == view.home_position and not view.show_wrong_mark), "probability feedback leaves the grey query silhouettes neutral and in place")
	var lifted_y_sum := 0.0
	var red_count := 0
	var dimmed_count := 0
	for piece in game.pieces:
		var base_color: Color = piece.PIECE_COLORS[piece.piece_color_name]
		var paint: Color = piece._paint_color()
		if piece.piece_color_name == "red":
			red_count += 1
			check(piece in game._lifted_pieces and piece.z_index == 2 and piece.dim_amount < 0.001 and piece.position.y < piece.home_position.y - 20.0, "each red sample is scripted to rise without being greyed")
			lifted_y_sum += piece.position.y
		else:
			dimmed_count += 1
			check(not piece in game._lifted_pieces and piece.position == piece.home_position and piece.z_index == 0, "non-red samples stay at their scripted home")
			check(piece.dim_amount > 0.99 and paint.v < base_color.v * 0.5 and paint.s < base_color.s * 0.35, "dimming desaturates and lowers HSV value rather than just hiding the sprite")
	check(red_count == 15 and dimmed_count == 21, "prior feedback selects exactly the 15 red samples and dims the 21 others")
	check(lifted_y_sum / 15.0 < 290.0, "the lifted group visibly rises above the resting rows")
	await wait_for_finish()
	check(game.status_message == game.STATUS_READY and not failed and not completed and game.accepted_count == 0, "prior call returns its value without submitting a prediction")
	check(python_output.strip_edges() == "0.416667", "prior value printed through Python is 5/12 rounded to six places")
	check(game.calculation_label.text == game.CALCULATION_IDLE, "HUD clears the calculation line when prior feedback finishes")
	check_all_restored("after prior feedback finishes")
	for piece in game.pieces:
		check(piece._paint_color().is_equal_approx(piece.PIECE_COLORS[piece.piece_color_name]), "original vivid HSV colour is restored after a finished API call")

	# ---- conditional feedback: P(evidence | colour), only exact matches lift -
	clear_run()
	game.dim_duration = 0.08
	game.rise_duration = 0.22
	game.hold_duration = 1.0
	game.restore_duration = 0.14
	level.code_text_edit.text = "print(round(robot.conditional_probability('yellow', shape='triangle'), 6))"
	level.submit_button.pressed.emit()
	check(await wait_until(func(): return game.status_message == game.STATUS_SIMULATING and game._lifted_pieces.size() == 5), "P(triangle | yellow) lifts the five matching yellow triangles")
	check(game.calculation_label.text == 'CALCULATING: robot.conditional_probability("yellow", shape="triangle")', "HUD names the conditional call and its evidence while the animation runs")
	check(await wait_until(func(): return _all_other_colours_dimmed("yellow")), "conditional call dims non-yellow pieces while leaving yellow family vivid")
	var match_count := 0
	var same_colour_grounded := 0
	var other_colour_grounded := 0
	for piece in game.pieces:
		if piece.piece_color_name == "yellow" and piece.piece_shape == "triangle":
			match_count += 1
			check(piece in game._lifted_pieces and piece.z_index == 2 and piece.dim_amount < 0.001 and piece.position.y < piece.home_position.y - 20.0, "yellow triangle matches stay bright and float to their scripted targets")
		elif piece.piece_color_name == "yellow":
			same_colour_grounded += 1
			check(not piece in game._lifted_pieces and piece.position == piece.home_position and piece.z_index == 0 and piece.dim_amount < 0.001, "yellow non-triangles stay bright at their scripted home")
		else:
			other_colour_grounded += 1
			check(not piece in game._lifted_pieces and piece.position == piece.home_position and piece.dim_amount > 0.99, "objects of a non-candidate colour stay home and are greyed out")
	check(match_count == 5 and same_colour_grounded == 4 and other_colour_grounded == 27, "conditional demo counts match the 36 samples exactly")
	await wait_for_finish()
	check(python_output.strip_edges() == "0.555556", "P(triangle | yellow) is 5/9 in the correct likelihood direction")
	check(game.status_message == game.STATUS_READY and not failed and game.accepted_count == 0, "conditional inspection does not complete the task")
	check(game.calculation_label.text == game.CALCULATION_IDLE, "HUD clears the calculation line when conditional feedback finishes")
	check_all_restored("after conditional feedback finishes")

	# ---- Stop in the middle of levitation / dimming restores every toy ------
	clear_run()
	game.dim_duration = 0.06
	game.rise_duration = 0.35
	game.hold_duration = 1.8
	game.restore_duration = 0.20
	level.code_text_edit.text = "robot.prior_probability('red')"
	level.submit_button.pressed.emit()
	check(await wait_until(func(): return game.status_message == game.STATUS_SIMULATING and game._lifted_pieces.size() == 15), "Stop test reaches the middle of a lifted prior")
	await create_timer(0.25).timeout
	check(game.pieces.any(func(piece): return piece.position != piece.home_position), "the scripted rise is in progress before Stop")
	game.stop_code()
	await wait_for_finish()
	check(not failed and completed == 0 and game.accepted_count == 0 and not game.truth_revealed, "stopping a probability call is not a wrong answer or completion")
	check(game.status_message == game.STATUS_READY and game._active_request_ticket == -1 and game._active_query_index == -1, "Stop clears the active request and returns to READY")
	check(game.calculation_label.text == game.CALCULATION_IDLE, "Stop clears the calculation line immediately")
	check_all_restored("after Stop mid-animation")

	# ---- Reset mid-animation followed immediately by another run: no stale clear
	clear_run()
	game.dim_duration = 0.05
	game.rise_duration = 0.15
	game.hold_duration = 0.75
	game.restore_duration = 0.15
	level.code_text_edit.text = "robot.conditional_probability('blue', size='large')"
	level.submit_button.pressed.emit()
	check(await wait_until(func(): return game.status_message == game.STATUS_SIMULATING and game._lifted_pieces.size() == 7), "first run lifts all seven large blue objects")
	check(game.calculation_label.text == 'CALCULATING: robot.conditional_probability("blue", size="large")', "HUD names a size conditional call while its animation runs")
	game.level_reset()
	check(game.calculation_label.text == game.CALCULATION_IDLE, "Reset clears the calculation line")
	fast_timing()
	clear_run()
	await run_source("""
assert abs(robot.conditional_probability("blue", size="large") - 7 / 12) < 1e-9
print("SECOND_RUN_OK")
""")
	check(python_errors.is_empty() and python_output.contains("SECOND_RUN_OK"), "a fresh run succeeds immediately after Reset")
	await create_timer(0.95).timeout
	check(game.status_message == game.STATUS_READY and game._active_request_ticket == -1 and game._active_query_index == -1, "late timer from the discarded run does not clear the new request state")
	check_all_restored("after stale coroutine timer wakes")

	# ---- Stop during the final truth reveal rolls back the tenth acceptance
	clear_run()
	fast_timing()
	game.reveal_step_duration = 0.18
	level.code_text_edit.text = level.DEBUG_CODE_TEXT[23]
	level.submit_button.pressed.emit()
	check(await wait_until(func(): return game.status_message == game.STATUS_REVEALING and game.revealed_queries >= 2, 9000), "reference program reaches the staged truth reveal")
	game.stop_code()
	await wait_for_finish()
	check(not failed and completed == 0 and game.accepted_count == 9 and game.accepted[9] == false, "Stop during reveal rolls back the tentatively accepted tenth query")
	check(not game.truth_revealed and game.revealed_queries == 0 and game.matches_truth == 0, "interrupted reveal hides all truth and counts again")
	check(game.status_message == game.STATUS_READY and game.classified_label.text == "CLASSIFIED: 9 / 10" and game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 10", "HUD returns to nine accepted predictions and a hidden truth count")
	check(game._query_views[9].piece_color_name == game.NEUTRAL_COLOR_NAME and game._query_views[9]._paint_color().is_equal_approx(neutral_grey) and not game._query_views[9].show_wrong_mark and game._query_views[9]._caption_text() == "Q10", "the rolled-back query silhouette is neutral grey again")
	check(game._query_views[1].piece_color_name == "red" and game._query_views[1]._paint_color().is_equal_approx(game.PIECE_SCRIPT.PIECE_COLORS["red"]) and not game._query_views[1].show_wrong_mark and game._query_views[1]._caption_text() == "Q2", "earlier accepted queries keep their predicted colours and hidden truth")
	check_all_restored("after interrupted reveal")

	# ---- complete reference solution through the real Python worker --------
	clear_run()
	game.level_reset()
	fast_timing()
	level.code_text_edit.text = level.DEBUG_CODE_TEXT[23]
	level.submit_button.pressed.emit()
	check(await wait_until(func(): return game.status_message == game.STATUS_COMPLETED and not game.compiler.is_running, 9000), "reference Naive Bayes program completes")
	await wait_for_finish()
	check(completed == 1 and not failed and python_errors.is_empty(), "real worker solves the level exactly once without errors")
	check(game.accepted_count == 10 and game.accepted.count(true) == 10, "all ten Naive Bayes predictions are accepted")
	check(game.truth_revealed and game.revealed_queries == 10 and game.matches_truth == 8, "final truth reveals eight correct predictions out of ten")
	check(game.status_message == game.STATUS_COMPLETED, "status reaches COMPLETED")
	check(game.classified_label.text == "CLASSIFIED: 10 / 10" and game.correct_predictions_label.text == "CORRECT PREDICTIONS: 8 / 10", "HUD reports ten classified and eight correct")
	check(game.calculation_label.text == game.CALCULATION_IDLE, "a completed run leaves the calculation line idle")
	var wrong_count := 0
	for query_index in range(10):
		var view = game._query_views[query_index]
		var truth: String = str(game.queries[query_index]["ground_truth"])
		var is_wrong: bool = query_index == 1 or query_index == 7
		check(view.piece_color_name == truth and view._paint_color().is_equal_approx(game.PIECE_SCRIPT.PIECE_COLORS[truth]), "final query %d takes the revealed truth colour" % (query_index + 1))
		check(view.show_wrong_mark == is_wrong, "only the two misclassified queries get a wrong mark")
		check(view._caption_text() == ("Q%d !" % (query_index + 1) if is_wrong else "Q%d" % (query_index + 1)), "query %d caption shows its number and only adds the error mark when needed" % (query_index + 1))
		if query_index >= 8:
			check(str(game.queries[query_index]["prediction"]) == truth and view._caption_text() == "Q%d" % (query_index + 1), "new query %d is correctly classified and keeps its clean caption" % (query_index + 1))
		if is_wrong:
			wrong_count += 1
	check(wrong_count == 2 and game._query_views[1]._caption_text() == "Q2 !" and game._query_views[7]._caption_text() == "Q8 !", "mismatches are visible on the large triangle Q2 and large circle Q8 while correct captions remain clean")
	check(level.output_text.text.contains("Query 7 predict red"), "debug output shows the model's majority-score prediction for the last query")
	check_all_restored("after successful reveal")
	game.level_reset()
	check(game.accepted_count == 0 and game.matches_truth == 0 and not game.truth_revealed and game.revealed_queries == 0, "Reset clears the completed run")
	check(game.pieces.size() == 36 and game.classified_label.text == "CLASSIFIED: 0 / 10" and game.correct_predictions_label.text == "CORRECT PREDICTIONS: — / 10", "Reset rebuilds the dataset and both HUD lines")
	check(game.calculation_label.text == game.CALCULATION_IDLE, "Reset keeps the calculation line idle")
	check(game._query_views.all(func(view): return view.piece_color_name == game.NEUTRAL_COLOR_NAME and view._paint_color().is_equal_approx(neutral_grey) and not view.show_wrong_mark), "Reset returns every query silhouette to neutral grey even after the truth was revealed")

	print("Level 23 Probability Bucket tests: %d failures" % failures)
	quit(1 if failures else 0)


func _all_other_colours_dimmed(candidate: String) -> bool:
	for piece in game.pieces:
		if not is_instance_valid(piece):
			return false
		if piece.piece_color_name != candidate and piece.dim_amount < 0.99:
			return false
	return true


func _distinct_positions(values: Array) -> Array:
	var unique: Array = []
	for value in values:
		if not value in unique:
			unique.append(value)
	return unique
