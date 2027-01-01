extends GameMapScene
## Level 19 — Hazard Bloom (multi-source BFS on a grid).
##
## The GameMapScene owns the grid, the reference answer and the replay layers.
## Python gets a copy of grid plus ONE pre-created empty CustomQueue named `q`.
## Queue operations are local to Python and never trigger animations.
##
## `robot.submit(minutes)` is the only game action from this level. A correct
## answer plays the contamination-wave replay and completes the level; a wrong
## integer loses immediately. The student may use q with BFS, another queue
## implementation, or any other correct method — the queue is optional.

# ---------------------------------------------------------------------------
# Random grid tuning — change these to adjust the generated puzzle.
# ---------------------------------------------------------------------------
## Wire-level calls player code may send in this level. robot.submit is the
## only action that reaches the scene.
const ALLOWED_CALLS: Array[String] = [
	"robot.submit",
]

## One page per mission-useful callable. Entries without an "rpc" key are
## Python-side queue helpers: they never animate the grid and therefore do
## not appear in ALLOWED_CALLS.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "q.enqueue(value)",
		"helper": true,
		"description": "Add a value to the back of the FIFO queue q. Use len(q) to see how many values it contains. Queue operations never change the grid on screen.",
	},
	{
		"signature": "q.dequeue()",
		"helper": true,
		"description": "Remove and return the value at the front of q. Call it only when len(q) > 0.",
		"returns": "The oldest value in the queue.",
	},
	{
		"signature": "q.front()",
		"helper": true,
		"description": "Read the value at the front of q without removing it.",
		"returns": "The oldest value in the queue.",
	},
	{
		"signature": "robot.submit(answer)",
		"rpc": "robot.submit",
		"description": "Submit one integer: the minimum number of minutes until every reachable safe cell is affected. Use -1 if some safe cell can never be reached.",
		"returns": "True if the answer is correct and completes the level; a wrong integer fails immediately.",
	},
]

const GRID_ROWS: int = 5
const GRID_COLS: int = 7
const WALL_CHANCE: float = 0.20
const MIN_SOURCE_COUNT: int = 2
const MAX_SOURCE_COUNT: int = 3

const CELL_WALL: int = 0
const CELL_SAFE: int = 1
const CELL_HAZARD: int = 2

const STATUS_READY := "READY"
const STATUS_SIMULATING := "SIMULATING"
const STATUS_COMPLETED := "COMPLETED"
const STATUS_INCORRECT := "INCORRECT"
const STATUS_INVALID := "INVALID ANSWER"

const HAZARD_CELL_SCENE = preload("res://hazard_cell.tscn")

@export_group("Contamination replay timing")
## Duration of the initial pulse on minute-0 sources.
@export var source_pulse_duration: float = 0.34
## Duration of the pop on cells newly affected in a later minute.
@export var cell_pulse_duration: float = 0.22
## Small pause after each minute's wave before the next minute starts.
@export var pause_between_minutes: float = 0.06
## Pulse used on safe cells that remain unreachable for a correct -1 answer.
@export var unreachable_pulse_duration: float = 0.42

@onready var road: TileMapLayer = $RoadTileMapLayer
@onready var status_label: Label = %StatusLabel
@onready var minutes_label: Label = %MinutesLabel

## Authoritative grid: grid[row][column] with values 0 wall / 1 safe / 2 hazard.
var grid: Array = []
## Expected `robot.submit` integer. Equals -1 when some safe cells are sealed off.
var expected_minutes: int = 0
## layers[0] is the initial sources (minute 0); layers[t] is the set of cells
## newly contaminated at minute t. `layers` contains only reachable layers.
var spread_layers: Array = []
var status_message: String = STATUS_READY

## Flattened row-major HazardCell overlays created in _ready(). Each overlay
## holds a small 0/1/2 label and a separate placeholder fire view.
var _cell_views: Array = []
## Incremented whenever a replay is cancelled (Reset/Stop), so awaited replay
## coroutines can stop before changing any more views or emitting a win.
var _animation_serial: int = 0
## PythonRunner ticket for the awaited robot.submit request.
var _active_request_ticket: int = -1


func _ready() -> void:
	super._ready()

	for index in range(GRID_ROWS * GRID_COLS):
		var cell_view = HAZARD_CELL_SCENE.instantiate()
		add_child(cell_view)
		var row: int = index / GRID_COLS
		var column: int = index % GRID_COLS
		# Centre the 64x84 number/fire overlay on the tile beneath it.
		cell_view.global_position = road.to_global(
			road.map_to_local(Vector2i(column, row))
		) - Vector2(32, 42)
		_cell_views.append(cell_view)

	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)


func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)

	hints.append_array(
		[
			"`grid` is a 2D list: 0 is a wall, 1 is a safe sector, and 2 is a hazard source. Every minute, affected cells spread to their four orthogonal neighbours.",
			"`q` is an empty FIFO queue for your calculation. Use q.enqueue(value), q.dequeue(), q.front() and len(q). Queue operations never animate the board.",
			"Start by enqueueing EVERY source. BFS works minute by minute: enqueue a cell together with its minute, or process one full queue layer at a time.",
			"Mark a safe cell as affected when you enqueue it, not when you dequeue it — otherwise different paths may enqueue it twice.",
			"If the queue becomes empty while any 1 remains, the answer is -1. If no safe cell needs spreading, the answer is 0. Submit your final integer with robot.submit(answer).",
		]
	)


func level_reset() -> void:
	compiler.cancel()
	_cancel_replay(false)
	robot_api.stop()

	grid = _generate_grid()
	_paint_tiles()
	var solved: Dictionary = _solve_grid(grid)
	expected_minutes = int(solved["minutes"])
	spread_layers = solved["layers"]

	for row in range(GRID_ROWS):
		for column in range(GRID_COLS):
			_view_at(row, column).reset_view(int(grid[row][column]))

	_set_status(STATUS_READY)
	minutes_label.text = "MINUTES: —"
	HintLabel.text = "Ready. Find how many minutes until every reachable safe sector is affected."


func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	HintLabel.text = "Running..."
	# Python gets only the grid and the pre-created q. Returning a new nested
	# structure is unnecessary because JSON serialization copies it anyway.
	compiler.run_code(code_text, {"grid": grid})


func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	if method == "robot.submit":
		result = await _handle_submit(args, ticket)
	else:
		# Level 19 has no other robot actions. The generic API reports them
		# unavailable because no physical robot body is registered here.
		result = await robot_api.dispatch(method, args)

	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))


## Handles robot.submit(answer): one integer, wrong answer fails immediately,
## correct answer plays the replay and only then completes the level.
func _handle_submit(args: Array, ticket: int) -> Dictionary:
	if args.size() != 1:
		return _invalid_answer("robot.submit expects 1 integer: minutes or -1")
	var raw_answer = args[0]
	if not (raw_answer is int or raw_answer is float):
		return _invalid_answer("robot.submit expects 1 integer: minutes or -1")
	if raw_answer is float and raw_answer != floor(raw_answer):
		return _invalid_answer("robot.submit expects 1 integer: minutes or -1")

	var answer: int = int(raw_answer)
	_active_request_ticket = ticket

	if answer != expected_minutes:
		_set_status(STATUS_INCORRECT)
		level_failed.emit("Incorrect answer! Check the minute count and whether any safe cells are unreachable.")
		stop_code()
		return {"value": false}

	var replay_finished: bool = await play_spread_replay(answer)
	if not replay_finished:
		return {"error": "Replay animation was interrupted."}

	_set_status(STATUS_COMPLETED)
	minutes_label.text = "MINUTES: %d" % answer
	level_completed.emit()
	stop_code()
	return {"value": true}


func _invalid_answer(message: String) -> Dictionary:
	_set_status(STATUS_INVALID)
	return {"error": message}


func _set_status(new_status: String) -> void:
	status_message = new_status
	status_label.text = "STATUS: " + status_message


func _view_at(row: int, column: int):
	return _cell_views[row * GRID_COLS + column]


## Draws the level's existing terrain tiles from the logical grid. Only non-wall
## cells get a tile; walls stay empty (their 0 label remains as an overlay).
## The tilemap is reused from the other levels' tile set, so no custom coloured
## tile is drawn by HazardCell.
func _paint_tiles() -> void:
	road.clear()
	for row in range(GRID_ROWS):
		for column in range(GRID_COLS):
			if int(grid[row][column]) != CELL_WALL:
				road.set_cell(Vector2i(column, row), 1, Vector2i(0, 0), 0)


# ---------------------------------------------------------------------------
# Random generation and reference BFS.
# ---------------------------------------------------------------------------

## Builds a fresh rectangular grid with walls + 2..3 distinct sources.
## The retry loop simply protects the RNG from creating too few walkable cells
## (practically impossible at 20% walls on 5x7, but keeps the generator safe).
func _generate_grid() -> Array:
	var board: Array = []
	var open_cells: Array[Vector2i] = []
	while true:
		board = []
		open_cells = []
		for row in range(GRID_ROWS):
			var values: Array[int] = []
			for column in range(GRID_COLS):
				if randf() < WALL_CHANCE:
					values.append(CELL_WALL)
				else:
					values.append(CELL_SAFE)
					open_cells.append(Vector2i(column, row))
			board.append(values)
		if open_cells.size() > MAX_SOURCE_COUNT:
			break

	open_cells.shuffle()
	var source_count: int = randi_range(MIN_SOURCE_COUNT, MAX_SOURCE_COUNT)
	for index in range(source_count):
		var source: Vector2i = open_cells[index]
		board[source.y][source.x] = CELL_HAZARD
	return board


## Computes the correct answer and replay layers without mutating `source_grid`.
## Values: minutes (int, possibly -1), layers (Array of Array[Vector2i]).
func _solve_grid(source_grid: Array) -> Dictionary:
	var work: Array = []
	for row in range(GRID_ROWS):
		work.append((source_grid[row] as Array).duplicate())

	var first_layer: Array[Vector2i] = []
	var safe_left: int = 0
	for row in range(GRID_ROWS):
		for column in range(GRID_COLS):
			var value: int = work[row][column]
			if value == CELL_HAZARD:
				first_layer.append(Vector2i(column, row))
			elif value == CELL_SAFE:
				safe_left += 1

	var layers: Array = [first_layer]
	var minutes: int = 0
	var frontier: Array[Vector2i] = first_layer.duplicate()
	var directions: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)
	]

	while safe_left > 0 and not frontier.is_empty():
		var next_layer: Array[Vector2i] = []
		for cell in frontier:
			for direction in directions:
				var next: Vector2i = cell + direction
				if (
					next.x >= 0 and next.x < GRID_COLS
					and next.y >= 0 and next.y < GRID_ROWS
					and work[next.y][next.x] == CELL_SAFE
				):
					# Mark as soon as enqueued so two parents cannot enqueue it.
					work[next.y][next.x] = CELL_HAZARD
					safe_left -= 1
					next_layer.append(next)
		if next_layer.is_empty():
			break
		minutes += 1
		layers.append(next_layer)
		frontier = next_layer

	return {
		"minutes": minutes if safe_left == 0 else -1,
		"layers": layers,
	}


# ============================================================================
# REPLAY ANIMATION API
# ----------------------------------------------------------------------------
# Gameplay code calls only play_spread_replay(answer). The animation teammate
# can replace the lower-level hooks / hazard_cell.tscn without touching grid
# generation, answer checking or submit handling.
# ============================================================================

## Replays the contamination wave using the BFS layers from reset.
## Returns false if Stop/Reset interrupted the replay.
func play_spread_replay(answer: int) -> bool:
	var animation_token: int = _animation_serial
	_set_status(STATUS_SIMULATING)
	minutes_label.text = "MINUTE: 0"

	if not spread_layers.is_empty():
		for cell in spread_layers[0]:
			# Sources already have their fire visible at reset; ignite() pops
			# the fire again to mark minute 0 of the replay.
			_view_at(cell.y, cell.x).ignite(GameSpeed.get_scaled_duration(source_pulse_duration))
	await get_tree().create_timer(GameSpeed.get_scaled_duration(source_pulse_duration)).timeout
	if not _replay_is_current(animation_token):
		return false

	for minute in range(1, spread_layers.size()):
		minutes_label.text = "MINUTE: %d" % minute
		for cell in spread_layers[minute]:
			var view = _view_at(cell.y, cell.x)
			# `grid` stays the reset-time snapshot; the view shows the simulated
			# contamination state during this replay.
			reveal_contaminated_cell(view)
		await get_tree().create_timer(
			GameSpeed.get_scaled_duration(cell_pulse_duration + pause_between_minutes)
		).timeout
		if not _replay_is_current(animation_token):
			return false

	if answer == -1:
		# Reached layers now have visible fires; anything originally 1 is the
		# set BFS could not reach. Pulse those number labels so unreachable is
		# visible, not conveyed by colour alone.
		for row in range(GRID_ROWS):
			for column in range(GRID_COLS):
				if grid[row][column] == CELL_SAFE:
					_view_at(row, column).play_pulse(
						GameSpeed.get_scaled_duration(unreachable_pulse_duration)
					)
		await get_tree().create_timer(GameSpeed.get_scaled_duration(unreachable_pulse_duration)).timeout
		if not _replay_is_current(animation_token):
			return false

	minutes_label.text = "MINUTES: %d" % answer
	return true


## Changes one safe placeholder cell to the affected state and lights its fire.
## Replace the fire visual inside hazard_fire.tscn without touching this call.
func reveal_contaminated_cell(cell) -> void:
	cell.ignite(GameSpeed.get_scaled_duration(cell_pulse_duration))


func _replay_is_current(animation_token: int) -> bool:
	return (
		animation_token == _animation_serial
		and compiler.is_running
		and _active_request_ticket == compiler.generation
	)


## Cancels any pulses. With restore_visuals=true, the labels and fire views are
## also restored to the authoritative reset-time grid (Stop during replay).
func _cancel_replay(restore_visuals: bool) -> void:
	_animation_serial += 1
	for view in _cell_views:
		view.cancel_pulse()
	if restore_visuals:
		for row in range(GRID_ROWS):
			for column in range(GRID_COLS):
				_view_at(row, column).reset_view(int(grid[row][column]))


func _on_running_changed(running: bool) -> void:
	super._on_running_changed(running)
	if not running:
		# Stop during a replay: undo the partial visual wave and go back to the
		# reset-time board. A completed run keeps its fully revealed board; a
		# wrong submit never changed any visual state.
		if status_message == STATUS_SIMULATING:
			_cancel_replay(true)
			_set_status(STATUS_READY)
		else:
			_cancel_replay(false)
