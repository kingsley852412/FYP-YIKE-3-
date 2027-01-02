extends GameMapScene

## Level 23 demo — Probability Bucket (Naive Bayes).
##
## Training samples and query silhouettes are drawn at fixed positions.
## The probability API only reads the logical sample table; the dimming and
## lifting are scripted feedback, never part of the calculation. Python
## receives copies of:
##   samples -> 36 dictionaries with color, shape and size
##   queries -> 8 dictionaries with shape and size only
## Expected colours and ground truth stay on the Godot side.

const PIECE_SCRIPT = preload("res://probability_piece.gd")
const DATA_PATH := "res://data/ai/naive_bayes/probability_bucket.json"
const SAMPLE_COUNT: int = 36
const QUERY_COUNT: int = 10

const ALLOWED_CALLS: Array[String] = [
	"robot.prior_probability",
	"robot.conditional_probability",
	"robot.classify",
]

const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "robot.prior_probability(color)",
		"rpc": "robot.prior_probability",
		"description": "Return the prior probability P(color): how many training samples have this color, divided by all 36 samples. Other colors briefly turn grey and every sample of this color floats. A valid call changes no progress or samples.",
		"returns": "A float from 0 to 1. An unknown color counts zero.",
	},
	{
		"signature": "robot.conditional_probability(color, shape=None, size=None)",
		"rpc": "robot.conditional_probability",
		"description": "Return a likelihood P(feature | color). Give the candidate color and exactly one of shape or size. For example, with shape=\"triangle\" the denominator is all objects of that color, and the numerator is the triangles of that color. Other colors turn grey and matching objects float; the same-color non-matches stay grounded. Passing neither or both features is an error.",
		"returns": "A float from 0 to 1. A valid category combination that is absent counts zero.",
	},
	{
		"signature": "robot.classify(query_index, predicted_color)",
		"rpc": "robot.classify",
		"description": "Submit the Naive Bayes prediction for query_index (0 through 9). Compare prior(color) × conditional_probability(color, shape) × conditional_probability(color, size) for red, blue and yellow and choose the highest score. A wrong color ends the run. Invalid or duplicate calls return an error without counting.",
		"returns": "True when the prediction is accepted. Ten accepted predictions reveal the hidden ground truth.",
	},
]

const STATUS_READY := "READY"
const STATUS_SIMULATING := "SIMULATING"
const STATUS_REVEALING := "REVEALING TRUTH"
const STATUS_COMPLETED := "COMPLETED"
const STATUS_INCORRECT := "INCORRECT"
const NEUTRAL_COLOR_NAME := "unknown"
const CALCULATION_IDLE := "CALCULATING: —"

## Where the objects rest, in the level's local coordinates.
const BUCKET_RECT := Rect2(30.0, 136.0, 700.0, 441.0)
## The training set stays on the left; raised evidence hovers above it.
const TRAINING_CENTER_X: float = 208.0
const FLOAT_CENTER := Vector2(TRAINING_CENTER_X, 236.0)
## Fixed resting rows. Samples are drawn in their public order: red, blue,
## then yellow. Movement during an API call always returns to these positions.
const HOME_LAYOUT: Array[Dictionary] = [
	{"count": 8, "y": 350.0, "spacing": 48.0},
	{"count": 7, "y": 398.0, "spacing": 48.0},
	{"count": 6, "y": 446.0, "spacing": 48.0},
	{"count": 6, "y": 494.0, "spacing": 48.0},
	{"count": 9, "y": 542.0, "spacing": 42.0},
]
## The query set is on the right: odd-numbered (small) queries in the far-right
## column, even-numbered (large) queries in the column beside them.
const QUERY_SLOTS: Array[Vector2] = [
	Vector2(678.0, 200.0), Vector2(580.0, 200.0),
	Vector2(678.0, 280.0), Vector2(580.0, 280.0),
	Vector2(678.0, 360.0), Vector2(580.0, 360.0),
	Vector2(678.0, 440.0), Vector2(580.0, 440.0),
	Vector2(678.0, 520.0), Vector2(580.0, 520.0),
]

# All durations are scaled by GameSpeed.
@export_group("Probability bucket feedback")
@export var dim_duration: float = 0.16
@export var rise_duration: float = 0.45
@export var hold_duration: float = 0.38
@export var restore_duration: float = 0.24
@export var reveal_step_duration: float = 0.14

@onready var pieces_layer: Node2D = $PiecesLayer
@onready var queries_layer: Node2D = $QueriesLayer
@onready var classified_label: Label = %ClassifiedLabel
@onready var correct_predictions_label: Label = %CorrectPredictionsLabel
@onready var calculation_label: Label = %CalculationLabel

var colors: Array[String] = []
var shapes: Array[String] = []
var sizes: Array[String] = []
var samples: Array = []
## queries[i] = {"shape", "size", "ground_truth", "prediction"}.
var queries: Array = []
var pieces: Array = []
var _query_views: Array = []

var accepted: Array[bool] = []
var accepted_count: int = 0
var matches_truth: int = 0
var truth_revealed: bool = false
var revealed_queries: int = 0
var status_message: String = STATUS_READY

var _animation_serial: int = 0
var _feedback_tween: Tween = null
var _lifted_pieces: Array = []
var _active_request_ticket: int = -1
var _active_query_index: int = -1


func _ready() -> void:
	super._ready()
	_load_dataset()
	accepted.resize(QUERY_COUNT)
	accepted.fill(false)
	_build_query_views()
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)


func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)
	hints.append_array([
		"samples contains 36 labelled objects with keys color, shape and size. Colors are red, blue, yellow; shapes are triangle, square, circle; sizes are small and large.",
		"robot.prior_probability(color) returns P(color). robot.conditional_probability(color, shape=None, size=None) returns P(evidence | color): supply exactly one of shape or size. Both methods show their matching objects floating.",
		"Naive Bayes scores a query by P(color) * P(shape | color) * P(size | color). Compare all three candidate colors; do not divide by the common evidence probability to pick the largest score.",
		"Call robot.classify(query_index, predicted_color) once per query. A wrong color fails. Invalid or duplicate calls return an error without counting.",
		"The numbered grey shapes on the right are the queries: small queries in the far-right column, large queries beside them. Shape and size show their features; grey hides the colour. Accepted queries take their predicted colour. The hidden ground truth, including two objects the model gets wrong, is revealed only after all 10 are accepted.",
	])


func play_area() -> Rect2:
	# The pieces, readout and query silhouettes are one non-tilemap scene. Report the
	# complete designed area so camera fitting and campaign layout tests see it.
	return Rect2(13.0, 10.0, 739.0, 600.0)


# ---------------------------------------------------------------------------
# Data, placement and query silhouettes
# ---------------------------------------------------------------------------

func _load_dataset() -> void:
	colors.clear()
	shapes.clear()
	sizes.clear()
	samples.clear()
	queries.clear()
	if not FileAccess.file_exists(DATA_PATH):
		push_error("Probability Bucket data is missing: " + DATA_PATH)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if not parsed is Dictionary:
		push_error("Probability Bucket data is not a JSON object.")
		return
	for value in parsed.get("colors", []):
		colors.append(str(value))
	for value in parsed.get("shapes", []):
		shapes.append(str(value))
	for value in parsed.get("sizes", []):
		sizes.append(str(value))
	var raw_samples = parsed.get("samples", [])
	var raw_queries = parsed.get("queries", [])
	if not raw_samples is Array or not raw_queries is Array:
		push_error("Probability Bucket samples/queries must be arrays.")
		return
	for raw in raw_samples:
		if not raw is Dictionary:
			continue
		var color_name := str(raw.get("color", ""))
		var shape_name := str(raw.get("shape", ""))
		var size_name := str(raw.get("size", ""))
		if color_name in colors and shape_name in shapes and size_name in sizes:
			samples.append({"color": color_name, "shape": shape_name, "size": size_name})
	if samples.size() != SAMPLE_COUNT or raw_queries.size() != QUERY_COUNT:
		push_error("Probability Bucket needs 36 valid samples and 10 queries.")
		samples.clear()
		return
	for raw in raw_queries:
		if not raw is Dictionary:
			continue
		var shape_name := str(raw.get("shape", ""))
		var size_name := str(raw.get("size", ""))
		var truth := str(raw.get("ground_truth", ""))
		if shape_name not in shapes or size_name not in sizes or truth not in colors:
			continue
		var prediction := _naive_bayes_prediction(shape_name, size_name)
		queries.append({
			"shape": shape_name,
			"size": size_name,
			"ground_truth": truth,
			"prediction": prediction,
		})
	if queries.size() != QUERY_COUNT:
		push_error("Probability Bucket has an invalid query.")
		queries.clear()


## Computes only the public training-table counts. The stored ground truth is
## never consulted here; it is used solely by the final reveal.
func _naive_bayes_prediction(shape_name: String, size_name: String) -> String:
	var best_color := ""
	var best_score: float = -1.0
	for color_name in colors:
		var score: float = _prior_value(color_name)
		score *= _conditional_value(color_name, "shape", shape_name)
		score *= _conditional_value(color_name, "size", size_name)
		if score > best_score:
			best_score = score
			best_color = color_name
	return best_color


func _build_query_views() -> void:
	for child in queries_layer.get_children():
		queries_layer.remove_child(child)
		child.queue_free()
	_query_views.clear()
	for index in range(QUERY_COUNT):
		var query: Dictionary = queries[index]
		var view = PIECE_SCRIPT.new()
		view.name = "Query%d" % (index + 1)
		view.query_number = index + 1
		view.home_position = QUERY_SLOTS[index]
		view.position = view.home_position
		view.configure(NEUTRAL_COLOR_NAME, str(query["shape"]), str(query["size"]))
		queries_layer.add_child(view)
		_query_views.append(view)
	_refresh_query_views()


func _refresh_query_views() -> void:
	for index in range(_query_views.size()):
		_refresh_query_view(index)


func _refresh_query_view(index: int) -> void:
	if index < 0 or index >= _query_views.size() or index >= queries.size():
		return
	var query: Dictionary = queries[index]
	var view = _query_views[index]
	var color_name := NEUTRAL_COLOR_NAME
	view.show_wrong_mark = false
	if index < revealed_queries:
		var truth := str(query["ground_truth"])
		var was_wrong: bool = str(query["prediction"]) != truth
		view.show_wrong_mark = was_wrong
		color_name = truth
	elif accepted[index]:
		color_name = str(query["prediction"])
	view.configure(color_name, str(query["shape"]), str(query["size"]))


func _update_counts() -> void:
	classified_label.text = "CLASSIFIED: %d / %d" % [accepted_count, QUERY_COUNT]
	if truth_revealed:
		correct_predictions_label.text = "CORRECT PREDICTIONS: %d / %d" % [matches_truth, QUERY_COUNT]
	else:
		correct_predictions_label.text = "CORRECT PREDICTIONS: — / %d" % QUERY_COUNT


func _probability_call_text(color_name: String, feature_name: String, feature_value: String) -> String:
	if feature_name.is_empty():
		return "robot.prior_probability(%s)" % JSON.stringify(color_name)
	return "robot.conditional_probability(%s, %s=%s)" % [
		JSON.stringify(color_name), feature_name, JSON.stringify(feature_value)
	]


# ---------------------------------------------------------------------------
# Scripted layout, reset and Run/Stop state
# ---------------------------------------------------------------------------

func level_reset() -> void:
	compiler.cancel()
	_cancel_feedback()
	robot_api.stop()
	accepted.clear()
	for _index in range(QUERY_COUNT):
		accepted.append(false)
	accepted_count = 0
	matches_truth = 0
	truth_revealed = false
	revealed_queries = 0
	_active_query_index = -1
	_active_request_ticket = -1
	status_message = STATUS_READY
	_spawn_pieces()
	_refresh_query_views()
	_update_counts()
	if HintLabel != null:
		HintLabel.text = "Ready. Ask for a prior or a conditional probability, then classify every query."


func _spawn_pieces() -> void:
	for piece in pieces:
		if is_instance_valid(piece):
			pieces_layer.remove_child(piece)
			piece.queue_free()
	pieces.clear()
	if samples.size() != SAMPLE_COUNT:
		return

	var slots: Array[Vector2] = []
	for row in HOME_LAYOUT:
		var count: int = int(row["count"])
		var spacing: float = float(row["spacing"])
		var row_start: float = TRAINING_CENTER_X - float(count - 1) * spacing * 0.5
		for column in range(count):
			slots.append(Vector2(row_start + float(column) * spacing, float(row["y"])))
	for index in range(mini(SAMPLE_COUNT, slots.size())):
		var sample: Dictionary = samples[index]
		var piece = PIECE_SCRIPT.new()
		piece.configure(str(sample["color"]), str(sample["shape"]), str(sample["size"]))
		piece.position = slots[index]
		piece.home_position = slots[index]
		pieces_layer.add_child(piece)
		pieces.append(piece)


func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	HintLabel.text = "Running..."
	var public_samples: Array = []
	for sample in samples:
		public_samples.append({
			"color": str(sample["color"]),
			"shape": str(sample["shape"]),
			"size": str(sample["size"]),
		})
	# Deliberately omit ground_truth and the expected Naive Bayes prediction.
	var public_queries: Array = []
	for query in queries:
		public_queries.append({
			"shape": str(query["shape"]),
			"size": str(query["size"]),
		})
	compiler.run_code(code_text, {"samples": public_samples, "queries": public_queries})


func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	match method:
		"robot.prior_probability":
			result = await _handle_prior(args, ticket)
		"robot.conditional_probability":
			result = await _handle_conditional(args, ticket)
		"robot.classify":
			result = await _handle_classify(args, ticket)
		_:
			result = {
				"error": "Only robot.prior_probability, robot.conditional_probability, and robot.classify are available in this level."
			}
	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))


func _whole_number(value):
	if value is bool:
		return null
	if value is int:
		return int(value)
	if value is float and value == floor(value):
		return int(value)
	return null


# ---------------------------------------------------------------------------
# Probability calculations and RPC validation
# ---------------------------------------------------------------------------

func _prior_value(color_name: String) -> float:
	var count: int = 0
	for sample in samples:
		if str(sample["color"]) == color_name:
			count += 1
	if samples.is_empty():
		return 0.0
	return float(count) / float(samples.size())


func _conditional_value(color_name: String, feature_name: String, feature_value: String) -> float:
	var in_color: int = 0
	var matching: int = 0
	for sample in samples:
		if str(sample["color"]) != color_name:
			continue
		in_color += 1
		if str(sample.get(feature_name, "")) == feature_value:
			matching += 1
	if in_color == 0:
		return 0.0
	return float(matching) / float(in_color)


func _handle_prior(args: Array, ticket: int) -> Dictionary:
	if args.size() != 1:
		return {"error": "robot.prior_probability: expected one argument, color."}
	if not args[0] is String:
		return {"error": "robot.prior_probability: color must be a string."}
	var color_name: String = args[0]
	var value: float = _prior_value(color_name)
	_active_request_ticket = ticket
	_active_query_index = -1
	status_message = STATUS_SIMULATING
	var finished: bool = await play_probability_feedback(color_name)
	if not finished:
		if _owns_request(ticket, -1):
			_active_query_index = -1
			_active_request_ticket = -1
			status_message = STATUS_READY
		return {"error": "Evaluation was interrupted."}
	if not compiler.is_running or ticket != compiler.generation:
		return {"error": "Evaluation was interrupted."}
	_active_query_index = -1
	_active_request_ticket = -1
	status_message = STATUS_READY
	return {"value": value}


func _handle_conditional(args: Array, ticket: int) -> Dictionary:
	if args.size() != 3:
		return {"error": "robot.conditional_probability: expected color, shape=None, size=None."}
	if not args[0] is String:
		return {"error": "robot.conditional_probability: color must be a string."}
	var shape_given: bool = args[1] != null
	var size_given: bool = args[2] != null
	if shape_given and not args[1] is String:
		return {"error": "robot.conditional_probability: shape must be a string or None."}
	if size_given and not args[2] is String:
		return {"error": "robot.conditional_probability: size must be a string or None."}
	if shape_given == size_given:
		return {"error": "robot.conditional_probability: provide exactly one of shape or size."}
	var color_name: String = args[0]
	var feature_name := "shape" if shape_given else "size"
	var feature_value: String = str(args[1] if shape_given else args[2])
	var value: float = _conditional_value(color_name, feature_name, feature_value)
	_active_request_ticket = ticket
	_active_query_index = -1
	status_message = STATUS_SIMULATING
	var finished: bool = await play_probability_feedback(color_name, feature_name, feature_value)
	if not finished:
		if _owns_request(ticket, -1):
			_active_query_index = -1
			_active_request_ticket = -1
			status_message = STATUS_READY
		return {"error": "Evaluation was interrupted."}
	if not compiler.is_running or ticket != compiler.generation:
		return {"error": "Evaluation was interrupted."}
	_active_query_index = -1
	_active_request_ticket = -1
	status_message = STATUS_READY
	return {"value": value}


func _invalid_classify(message: String) -> Dictionary:
	return {"error": "robot.classify: " + message}


func _handle_classify(args: Array, ticket: int) -> Dictionary:
	if args.size() != 2:
		return _invalid_classify("expected two arguments, query_index and predicted_color.")
	var raw_index = _whole_number(args[0])
	if raw_index == null or not args[1] is String:
		return _invalid_classify("query_index must be a whole number and predicted_color must be a string.")
	var query_index: int = int(raw_index)
	if query_index < 0 or query_index >= QUERY_COUNT:
		return _invalid_classify("query_index must be between 0 and %d." % (QUERY_COUNT - 1))
	var predicted_color: String = args[1]
	if predicted_color not in colors:
		return _invalid_classify("predicted_color must be red, blue, or yellow.")
	if accepted[query_index]:
		return _invalid_classify("query %d was already accepted in this run." % query_index)

	var query: Dictionary = queries[query_index]
	var expected_color := str(query["prediction"])
	if predicted_color != expected_color:
		var fail_message := "Incorrect colour for query %d. Compare prior × conditional probabilities for red, blue, and yellow." % query_index
		status_message = STATUS_INCORRECT
		level_failed.emit(fail_message)
		stop_code()
		return {"error": fail_message}

	_active_request_ticket = ticket
	_active_query_index = query_index
	accepted[query_index] = true
	accepted_count += 1
	_refresh_query_view(query_index)
	_update_counts()
	if accepted_count < QUERY_COUNT:
		_active_query_index = -1
		_active_request_ticket = -1
		return {"value": true}

	status_message = STATUS_REVEALING
	var reveal_finished: bool = await play_final_reveal()
	if not reveal_finished:
		if _owns_request(ticket, query_index):
			accepted[query_index] = false
			accepted_count = maxi(0, accepted_count - 1)
			truth_revealed = false
			revealed_queries = 0
			matches_truth = 0
			_refresh_query_views()
			status_message = STATUS_READY
			_update_counts()
			_active_query_index = -1
			_active_request_ticket = -1
		return {"error": "Reveal was interrupted."}

	truth_revealed = true
	_update_counts()
	status_message = STATUS_COMPLETED
	HintLabel.text = "All queries revealed. Naive Bayes accepted 8 predictions; check the two coloured tokens marked ! against the hidden truth."
	level_completed.emit()
	stop_code()
	_active_query_index = -1
	_active_request_ticket = -1
	return {"value": true}


# ---------------------------------------------------------------------------
# Replaceable API feedback: dim -> lift -> hold -> restore -> settle
# ---------------------------------------------------------------------------

func _piece_has_evidence(piece, feature_name: String, feature_value: String) -> bool:
	if feature_name == "shape":
		return piece.piece_shape == feature_value
	if feature_name == "size":
		return piece.piece_size == feature_value
	return true


func _levitation_targets(count: int) -> Array[Vector2]:
	var targets: Array[Vector2] = []
	if count <= 0:
		return targets
	var columns: int
	var rows: int
	if count <= 6:
		columns = count
		rows = 1
	elif count <= 12:
		columns = int((count + 1) / 2)
		rows = 2
	else:
		columns = 7
		rows = int(ceil(float(count) / float(columns)))
	var spacing := Vector2(50.0, 56.0)
	var top_y: float = FLOAT_CENTER.y - float(rows - 1) * spacing.y * 0.5
	for index in range(count):
		var row: int = int(index / columns)
		var column: int = index % columns
		var in_row: int = mini(columns, count - row * columns)
		var row_start: float = FLOAT_CENTER.x - float(in_row - 1) * spacing.x * 0.5
		targets.append(Vector2(row_start + float(column) * spacing.x, top_y + float(row) * spacing.y))
	return targets


## Shows the evidence for a prior (empty feature name) or a conditional call.
## Returns false when Stop/Reset interrupted the demonstration.
func play_probability_feedback(
	color_name: String, feature_name: String = "", feature_value: String = ""
) -> bool:
	_cancel_feedback()
	calculation_label.text = "CALCULATING: " + _probability_call_text(color_name, feature_name, feature_value)
	var token: int = _animation_serial
	for piece in pieces:
		if not is_instance_valid(piece):
			continue
		var same_color: bool = piece.piece_color_name == color_name
		var evidence_match: bool = feature_name.is_empty() or _piece_has_evidence(piece, feature_name, feature_value)
		if same_color and evidence_match:
			_lifted_pieces.append(piece)
	for piece in _lifted_pieces:
		piece.z_index = 2
	var targets: Array[Vector2] = _levitation_targets(_lifted_pieces.size())
	var scaled_dim: float = GameSpeed.get_scaled_duration(dim_duration)
	var scaled_rise: float = GameSpeed.get_scaled_duration(rise_duration)
	_feedback_tween = create_tween().set_parallel(true)
	for piece in pieces:
		if is_instance_valid(piece) and not piece in _lifted_pieces and piece.piece_color_name != color_name:
			_feedback_tween.tween_property(piece, "dim_amount", 1.0, scaled_dim)
	for index in range(_lifted_pieces.size()):
		_feedback_tween.tween_property(_lifted_pieces[index], "position", targets[index], scaled_rise) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await get_tree().create_timer(
		GameSpeed.get_scaled_duration(dim_duration + rise_duration + hold_duration)
	).timeout
	if not _is_animation_current(token):
		return false

	# Put the evidence back into its scripted resting rows and restore colour.
	_feedback_tween = create_tween().set_parallel(true)
	var scaled_restore: float = GameSpeed.get_scaled_duration(restore_duration)
	for piece in pieces:
		if is_instance_valid(piece):
			_feedback_tween.tween_property(piece, "dim_amount", 0.0, scaled_restore)
	for piece in _lifted_pieces:
		_feedback_tween.tween_property(piece, "position", piece.home_position, scaled_restore) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await get_tree().create_timer(scaled_restore).timeout
	if not _is_animation_current(token):
		return false
	for piece in pieces:
		if is_instance_valid(piece):
			piece.dim_amount = 0.0
			piece.position = piece.home_position
			piece.z_index = 0
	_lifted_pieces.clear()
	calculation_label.text = CALCULATION_IDLE
	return true


func _snap_lifted_pieces_home() -> void:
	for piece in _lifted_pieces:
		if not is_instance_valid(piece):
			continue
		piece.position = piece.home_position
		piece.z_index = 0
	_lifted_pieces.clear()


func _is_animation_current(animation_token: int) -> bool:
	return (
		animation_token == _animation_serial
		and compiler.is_running
		and _active_request_ticket == compiler.generation
	)


func _owns_request(ticket: int, query_index: int) -> bool:
	return _active_request_ticket == ticket and _active_query_index == query_index


## Stops any in-flight visual and immediately returns every toy to its scripted
## position and original colour. Authoritative counters are left to the caller.
func _cancel_feedback() -> void:
	_animation_serial += 1
	calculation_label.text = CALCULATION_IDLE
	if _feedback_tween != null and _feedback_tween.is_valid():
		_feedback_tween.kill()
	_feedback_tween = null
	_snap_lifted_pieces_home()
	for piece in pieces:
		if is_instance_valid(piece):
			piece.dim_amount = 0.0
			piece.z_index = 0


func play_final_reveal() -> bool:
	_cancel_feedback()
	var animation_token: int = _animation_serial
	truth_revealed = false
	revealed_queries = 0
	matches_truth = 0
	status_message = STATUS_REVEALING
	_update_counts()
	for query_index in range(QUERY_COUNT):
		if not _is_animation_current(animation_token):
			return false
		var query: Dictionary = queries[query_index]
		if str(query["prediction"]) == str(query["ground_truth"]):
			matches_truth += 1
		revealed_queries = query_index + 1
		_refresh_query_view(query_index)
		_update_counts()
		await get_tree().create_timer(GameSpeed.get_scaled_duration(reveal_step_duration)).timeout
		if not _is_animation_current(animation_token):
			return false
	truth_revealed = true
	return true


func _on_running_changed(running: bool) -> void:
	super._on_running_changed(running)
	if running:
		return
	_cancel_feedback()
	if status_message == STATUS_SIMULATING:
		status_message = STATUS_READY
		_active_query_index = -1
		_active_request_ticket = -1
	elif status_message == STATUS_REVEALING:
		# The final acceptance is tentative until the truth reveal completes.
		# Roll it back immediately on Stop/Reset; the suspended handler will
		# wake later, fail its ownership check and leave the new run untouched.
		if _active_query_index >= 0 and _active_query_index < QUERY_COUNT:
			accepted[_active_query_index] = false
			accepted_count = maxi(0, accepted_count - 1)
		truth_revealed = false
		revealed_queries = 0
		matches_truth = 0
		_refresh_query_views()
		_update_counts()
		status_message = STATUS_READY
		_active_query_index = -1
		_active_request_ticket = -1
