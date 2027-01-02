extends GameMapScene
## Level 18 — Power Cell Merge (optimal merge pattern / min-heap practice).
##
## The GameMapScene owns all gameplay state: the active cell powers, each cell's
## fixed slot, the power spent, and the optimal cost. Python only holds a local
## CustomMinHeap copy for choosing which values to merge.
##
## `robot.merge(a, b)` is the only action from this level that changes the map:
## it validates the pair, plays the replaceable animation hook sequence, then
## updates gameplay state and lets Python continue. Heap operations never cause
## animations or state changes on this side.

## Wire-level calls player code may send in this level. robot.merge is the
## only action that changes cells.
const ALLOWED_CALLS: Array[String] = [
	"robot.merge",
]

## One page per mission-useful callable. Entries without an "rpc" key are
## Python-side helpers: they change only power_heap in player code and never
## appear in ALLOWED_CALLS or animate the board.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "robot.merge(power_a, power_b)",
		"rpc": "robot.merge",
		"description": "Fuse two power cells currently on the board. Their values must match the two arguments. After the animation, the two cells become one cell with power_a + power_b and the total cost increases by that sum.",
		"returns": "The new power, power_a + power_b. Invalid pairs return an error; spending more than the minimum possible total fails.",
	},
	{
		"signature": "power_heap.pop()",
		"helper": true,
		"description": "Remove and return the smallest power in your Python-side min-heap. Use len(power_heap) to see how many values it contains.",
		"returns": "The smallest power as an integer.",
	},
	{
		"signature": "power_heap.push(value)",
		"helper": true,
		"description": "Add a positive whole number to your Python-side min-heap. Push the power returned by robot.merge() back into the heap after each merge.",
	},
]

const POWER_CELL_SCENE = preload("res://power_cell.tscn")

const MIN_CELL_COUNT: int = 8
const MAX_CELL_COUNT: int = 11
const MAX_CELL_POWER: int = 30
const ROBOT_START_CELL := Vector2i(5, 1)

const STATUS_READY := "READY"
const STATUS_MERGING := "MERGING…"
const STATUS_COMPLETED := "COMPLETED"
const STATUS_LIMIT_EXCEEDED := "POWER LIMIT EXCEEDED"
const STATUS_INVALID := "INVALID MERGE"

@export_group("Merge animation timing")
## Pause after reaching each cell, before continuing to the next step.
@export var pause_at_cell: float = 0.16
## Time for both cells to travel from their slots to MergePoint.
@export var cell_to_merge_point_duration: float = 0.32
## Time for the merged cell to travel from MergePoint back to its slot.
@export var cell_to_slot_duration: float = 0.26

@onready var mc_body: mcBody = $MCBody
@onready var road: TileMapLayer = $RoadTileMapLayer
@onready var merge_point: Marker2D = $MergePoint
@onready var total_power_spent_label: Label = %TotalPowerSpentLabel
@onready var cells_left_label: Label = %CellsLeftLabel
@onready var status_label: Label = %StatusLabel

## Slot-indexed authoritative powers. 0 means the slot has been consumed.
## Cells start in consecutive slots, and after a merge the lower-index slot
## survives, so active slots can have gaps.
var cell_values: Array[int] = []
## Stable view node per slot. The lower-index view survives a merge.
var cell_nodes: Array = []

var cells_left: int = 0
var total_power_spent: int = 0
var optimal_cost: int = 0
var status_message: String = ""

## Incremented whenever an animation is interrupted (Stop/Reset). Any awaited
## animation checks this before changing gameplay state.
var _animation_serial: int = 0
## PythonRunner ticket for the currently awaited robot.merge call.
var _active_request_ticket: int = -1


func _ready() -> void:
	super._ready()

	cell_values.resize(MAX_CELL_COUNT)
	cell_values.fill(0)
	for index in range(MAX_CELL_COUNT):
		var cell = POWER_CELL_SCENE.instantiate()
		add_child(cell)
		cell.visible = false
		cell_nodes.append(cell)

	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)


func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)

	hints.append_array(
		[
			"`power_heap` is a min-heap holding the powers currently in your Python-side calculation. Use len(power_heap), power_heap.pop() and power_heap.push(value).",
			"Minimum total power comes from always merging the two smallest powers. This is the same greedy idea used to build a Huffman tree.",
			"`robot.merge(a, b)` needs two powers that exist on the board. It removes those two cells, returns a+b after its animation, and adds a+b to the total power spent.",
			"After robot.merge returns the new power, push it back: power_heap.push(merged_power). Heap operations only affect your calculation; only robot.merge animates.",
			"Total power spent may reach the optimum before the last cell, but it must never exceed it. If it exceeds the optimum, the run ends immediately.",
		]
	)


func level_reset() -> void:
	compiler.cancel()
	# The running_changed handler may already have restored cells after cancel;
	# invalidate again in case no execution was running at the time.
	_cancel_active_animation(false)
	robot_api.stop()
	mc_body.cancel_pending_movement()

	mc_body.snap_to_cell(ROBOT_START_CELL)
	var mc_sprite: AnimatedSprite2D = $MCBody/AnimatedSprite2D
	mc_sprite.play("default")

	cells_left = randi_range(MIN_CELL_COUNT, MAX_CELL_COUNT)
	cell_values.fill(0)
	for index in range(MAX_CELL_COUNT):
		var cell = cell_nodes[index]
		if index < cells_left:
			var power := randi_range(1, MAX_CELL_POWER)
			cell_values[index] = power
			cell.reset_view(_slot_home_position(index), power, index)
		else:
			cell.cancel_movement()
			cell.visible = false

	total_power_spent = 0
	optimal_cost = _calculate_optimal_cost(cell_values.slice(0, cells_left))
	_set_status(STATUS_READY)
	_refresh_payment_readout()
	HintLabel.text = "Ready. Fuse every power cell with the minimum total power spent."


func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	HintLabel.text = "Running..."

	# The player gets only the heap object (named power_heap in Python), not the
	# raw init_data list. CustomMinHeap is created by python_worker.execute().
	var initial_powers: Array[int] = []
	for index in range(cells_left):
		if cell_values[index] > 0:
			initial_powers.append(cell_values[index])
	compiler.run_code(code_text, {"power_cells": initial_powers})


func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	if method == "robot.merge":
		result = await _handle_merge(args, ticket)
	else:
		# Level 18 intentionally has no other robot actions. The generic API
		# reports them unavailable without needing a physical body.
		result = await robot_api.dispatch(method, args)

	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))


## Validates a robot.merge call, plays its animation, then commits its state.
## Returning the merged power to Python is what lets the player push it back
## into power_heap. Gameplay validation lives here, not in the animation hooks.
func _handle_merge(args: Array, ticket: int) -> Dictionary:
	if args.size() != 2:
		return _invalid_merge("robot.merge expects 2 arguments: power_a, power_b")

	var powers: Array[int] = []
	for raw_value in args:
		if not (raw_value is int or raw_value is float):
			return _invalid_merge("robot.merge powers must be positive whole numbers")
		if raw_value is float and raw_value != floor(raw_value):
			return _invalid_merge("robot.merge powers must be positive whole numbers")
		var value: int = int(raw_value)
		if value <= 0:
			return _invalid_merge("robot.merge powers must be positive whole numbers")
		powers.append(value)

	var cell_pair: Array[int] = _find_cells_for_merge(powers[0], powers[1])
	if cell_pair.is_empty():
		return _invalid_merge(
			"No two remaining cells have powers %d and %d." % [powers[0], powers[1]]
		)

	var first_index: int = cell_pair[0]
	var second_index: int = cell_pair[1]
	var merged_value: int = powers[0] + powers[1]
	var proposed_total: int = total_power_spent + merged_value

	if proposed_total > optimal_cost:
		# This move is never merged and no cell is changed.
		_set_status(STATUS_LIMIT_EXCEEDED)
		_refresh_payment_readout()
		level_failed.emit(
			"Power limit exceeded! Total spent cannot be more than the minimum possible."
		)
		stop_code()
		return {"value": merged_value}

	_active_request_ticket = ticket
	var animation_finished: bool = await play_merge_animation(
		cell_nodes[first_index], cell_nodes[second_index], merged_value
	)
	if not animation_finished:
		return {"error": "Merge animation was interrupted."}

	# Commit only after the animation has finished. The lower-index cell node is
	# the one kept and returned to its original slot by play_merge_animation().
	var keep_index: int = mini(first_index, second_index)
	var consumed_index: int = maxi(first_index, second_index)
	cell_values[keep_index] = merged_value
	cell_values[consumed_index] = 0
	cells_left -= 1
	total_power_spent = proposed_total

	if cells_left == 1:
		_set_status(STATUS_COMPLETED)
		_refresh_payment_readout()
		level_completed.emit()
		stop_code()
	else:
		_set_status(STATUS_READY)
		_refresh_payment_readout()

	return {"value": merged_value}


## Returns the two distinct slot indices to animate for these powers.
## For duplicate values the lowest-index cells win. For different values the
## lowest-index cell of each requested value is chosen. Indices are returned in
## argument order so the robot visits the first requested cell first.
func _find_cells_for_merge(first_power: int, second_power: int) -> Array[int]:
	if first_power == second_power:
		var duplicates: Array[int] = []
		for index in range(MAX_CELL_COUNT):
			if cell_values[index] == first_power:
				duplicates.append(index)
				if duplicates.size() == 2:
					return duplicates
		return []

	var first_index: int = -1
	var second_index: int = -1
	for index in range(MAX_CELL_COUNT):
		if first_index == -1 and cell_values[index] == first_power:
			first_index = index
		elif second_index == -1 and cell_values[index] == second_power:
			second_index = index
	if first_index == -1 or second_index == -1:
		return []
	return [first_index, second_index]


func _invalid_merge(message: String) -> Dictionary:
	_set_status(STATUS_INVALID)
	_refresh_payment_readout()
	return {"error": message}


func _set_status(new_status: String) -> void:
	status_message = new_status


func _refresh_payment_readout() -> void:
	total_power_spent_label.text = "TOTAL POWER SPENT: %d" % total_power_spent
	cells_left_label.text = "CELLS LEFT: %d" % cells_left
	status_label.text = "STATUS: " + status_message


func _slot_home_position(slot_index: int) -> Vector2:
	return road.to_global(road.map_to_local(Vector2i(slot_index, 0)))


## Greedy reference answer used only to decide when a run has overspent.
## n <= 11, so repeatedly keeping this small list sorted is clearer than adding
## a second heap implementation in GDScript.
func _calculate_optimal_cost(values: Array) -> int:
	var work: Array[int] = []
	for value in values:
		work.append(int(value))
	var total: int = 0
	while work.size() > 1:
		work.sort()
		var a: int = work.pop_front()
		var b: int = work.pop_front()
		var merged: int = a + b
		total += merged
		var insertion_index: int = work.bsearch(merged)
		work.insert(insertion_index, merged)
	return total


# ============================================================================
# ANIMATION API
# ----------------------------------------------------------------------------
# Gameplay code only calls play_merge_animation(). The animation teammate can
# replace the bodies of these lower-level hooks and the PowerCell view without
# touching validation, power_spent accounting, or win/lose logic.
# All methods must keep returning/awaiting normally so the caller can finish.
# ============================================================================

## High-level animation sequence for one accepted robot.merge call.
## Returns false if Stop/Reset interrupted it; in that case no state is committed.
func play_merge_animation(first_cell, second_cell, merged_value: int) -> bool:
	var animation_token: int = _animation_serial
	_set_status(STATUS_MERGING)
	_refresh_payment_readout()

	if not await walk_robot_to_cell(first_cell):
		return false
	await wait_at_cell()
	if not _animation_is_current(animation_token):
		return false

	if not await walk_robot_to_cell(second_cell):
		return false
	await wait_at_cell()
	if not _animation_is_current(animation_token):
		return false

	move_cell_to_merge_point(first_cell)
	move_cell_to_merge_point(second_cell)
	await get_tree().create_timer(
		GameSpeed.get_scaled_duration(cell_to_merge_point_duration)
	).timeout
	if not _animation_is_current(animation_token):
		return false

	var keep_cell
	var consumed_cell
	if first_cell.slot_index < second_cell.slot_index:
		keep_cell = first_cell
		consumed_cell = second_cell
	else:
		keep_cell = second_cell
		consumed_cell = first_cell

	reveal_merged_cell(keep_cell, merged_value)
	consumed_cell.visible = false
	return_cell_to_slot(keep_cell, keep_cell.home_position)
	await get_tree().create_timer(
		GameSpeed.get_scaled_duration(cell_to_slot_duration)
	).timeout
	if not _animation_is_current(animation_token):
		return false

	# Snap exactly onto the slot in case a tween was cut short by rounding.
	keep_cell.global_position = keep_cell.home_position
	return true


## Walks the robot horizontally along row 1 to the tile below [param cell].
## Returns false when the movement was cancelled (Reset/Stop/bumped).
func walk_robot_to_cell(cell) -> bool:
	var target_column: int = cell.slot_index
	while mc_body.get_cell().x != target_column:
		var direction: Vector2 = (
			Vector2.RIGHT if target_column > mc_body.get_cell().x else Vector2.LEFT
		)
		var moved: bool = await mc_body.tile_movement(direction)
		if not moved:
			return false
	return true


## Pause after the robot reaches a cell. Kept separate so an animation
## teammate can change the timing or add a little "examining" effect.
func wait_at_cell() -> void:
	await get_tree().create_timer(GameSpeed.get_scaled_duration(pause_at_cell)).timeout


## Starts the cell's travel to the shared merge point and returns its Tween,
## allowing the caller to start both cells in the same frame.
func move_cell_to_merge_point(cell) -> Tween:
	return cell.move_to(
		merge_point.global_position,
		GameSpeed.get_scaled_duration(cell_to_merge_point_duration)
	)


## Makes the surviving cell display the new power at MergePoint.
## Replace with a pop/flash/swap animation later without changing merge rules.
func reveal_merged_cell(cell, merged_value: int) -> void:
	cell.set_power(merged_value)
	cell.visible = true


## Starts the merged cell's travel back to the lower-index slot.
func return_cell_to_slot(cell, slot_position: Vector2) -> Tween:
	return cell.move_to(
		slot_position, GameSpeed.get_scaled_duration(cell_to_slot_duration)
	)


func _animation_is_current(animation_token: int) -> bool:
	return (
		animation_token == _animation_serial
		and compiler.is_running
		and _active_request_ticket == compiler.generation
	)


## Stops any cell tween and optionally puts active cells back on their current
## authoritative values. Called on Stop/Reset, never after a committed merge.
func _cancel_active_animation(restore_cells: bool) -> void:
	_animation_serial += 1
	for cell in cell_nodes:
		cell.cancel_movement()
	if restore_cells:
		for index in range(MAX_CELL_COUNT):
			var cell = cell_nodes[index]
			if cell_values[index] > 0:
				cell.reset_view(cell.home_position, cell_values[index], index)
			else:
				cell.visible = false


func _on_running_changed(running: bool) -> void:
	super._on_running_changed(running)
	if not running:
		mc_body.cancel_pending_movement()
		_cancel_active_animation(true)
		# If the player pressed Stop while a merge was being animated, the
		# uncommitted merge is abandoned and the level is ready to edit again.
		if status_message == STATUS_MERGING:
			_set_status(STATUS_READY)
			_refresh_payment_readout()
