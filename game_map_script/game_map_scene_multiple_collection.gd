## This script must be attached to the root node of
## [code]res://game_map_scenes/game_map_scene_level1.tscn[/code].
## If the script is missing or fails to parse, [method GameMapScene.execute_code]
## cannot be reached and casting the instance to [GameMapScene] will return
## null.
extends GameMapScene

## Wire-level calls player code may send in this level. position and move_*
## are listed because robot.goto() uses them internally while walking.
const ALLOWED_CALLS: Array[String] = [
	"robot.can_move", "robot.position", "robot.target_position", "robot.target_reached",
	"robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right",
	"robot.goto", "robot.collect",
]

## One page per mission-useful function for visiting every target in cords.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "robot.goto(position)",
		"rpc": "robot.goto",
		"description": "Move to a tile supplied as [x, y] or an (x, y) pair, such as one entry from cords. The robot walks one tile at a time.",
		"returns": "True on arrival; False if a step cannot be completed.",
	},
	{
		"signature": "robot.collect()",
		"rpc": "robot.collect",
		"description": "Collect the uncollected target under the robot. Call it after robot.goto() reaches each target's position.",
		"returns": "True if a target was collected; False if this tile has no uncollected target.",
	},
]

## The player-controlled robot. Handles grid-locked movement by using roadTileMapLayer.
@onready var mc_body: mcBody = $MCBody

## The goal marker the player must move [member mc_body] onto.
## in this level, target_body is used as a template to duplicate multiple target_bodies
## since this level has multiple target to collect
@onready var target_body: mcBody = $TargetBody
@onready var targets_collected_label: Label = %TargetsCollectedLabel
@onready var targets_remaining_label: Label = %TargetsRemainingLabel

## this array stores the multiple target bodies
@onready var target_bodies: Array[mcBody] = []

# num of targets to collect, (including the initial target_body, that is used as template for duplication
var num_of_targets: int = 10
# for storing Randomized Spawn Points of targets, used in execute code to initialize namespace
var target_coordinates: Array[Vector2] = []

## Called when the node enters the scene tree.
## Intentionally empty — all setup is deferred to [method setup], which is
## called by the [Level] UI after this node is added as a child.
func _ready() -> void:
	super._ready()
	
	# also uses the initial target_body that is used as template
	target_bodies.append(target_body)
	
	# add (num_of_targets - 1) duplicate of target_body and add them to the node tree
	for i in range(num_of_targets - 1):
		var new_target: mcBody = target_body.duplicate()
		new_target.name = "TargetBody_%d" % (i + 1)
		add_child(new_target)
		
		# Place all Humans in front of the MCBody.
		# When the Robot and Human have the same Y-position, the Robot will be drawn in front.
		move_child(new_target, mc_body.get_index())
		
		target_bodies.append(new_target)
	
	robot_api.body = mc_body
	# Any order of visits must fit, even if batteries alternate between corners.
	robot_api.max_movement_steps = maxi(robot_api.max_movement_steps, num_of_targets * (10 + 5))
	robot_api.target_body = target_body
	robot_api.set_target_bodies(target_bodies)
	
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)
	
	mc_body.bumped_into_wall.connect(_on_mc_bumped_wall)
	
# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	_refresh_collection_readout()
	
## Binds the UI hint label, extends the base hint list with hints specific for level-1,
## then resets the level.
##
## Called by [Level] (the UI scene) immediately after this scene is added
## to the tree. Must not be called before [method Node.add_child] — the
## @onready variables ([member mc_body], [member target_body])
## are null until then.
##
## [param hintLabelInput] The Label node owned by the UI that displays hints
## and status messages. Stored as [member GameMapScene.HintLabel].
func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)
	
	hints.append_array(
		[
			"`cords` is a list of all target positions. Visit every coordinate in it.",
			"Use a for loop: for c in cords.",
			"For each coordinate c, robot.goto(c) moves the robot there.",
			"After arriving, call robot.collect() to collect the target at that position.",
			"The level completes automatically after the last target is collected.",
		]
	)
	


## Restores the level to its starting state.
##
## Places the robot at cell (0, 0) and the target at (5, 4).
## Called on first entry via [method setup], and every
## time the player presses the Reset button in the UI.
##
## See [method mcBody.snap_to_cell] for the instant-teleport behaviour, which is used here
## (as opposed to the animated [method mcBody.tile_movement]).
func level_reset() -> void:
	compiler.cancel()
	robot_api.stop()
	
	var mc_body_spawn_point: Vector2i = Vector2i(5, 3)
	mc_body.snap_to_cell(mc_body_spawn_point)
	var mc_animated_sprite: AnimatedSprite2D = $MCBody/AnimatedSprite2D
	mc_animated_sprite.play("default")
	
	# Generating Random Spawn Points for the Targets, storing them in target_coordinates
	for t in target_bodies:
		t.visible = true		# make all Targets Visible, in case they are collected in prev Execution
	robot_api.set_target_bodies(target_bodies)	# this is called to reset "Collected" Boolean record in robot_api 
	if not replaying_puzzle:
		target_coordinates = []
		# generate a vec2 coordinate for each of target from (0, 0) to (10, 5)
		var all_cells: Array[Vector2i] = []
		for x in range(11):          # x: 0 ~ 10
			for y in range(6):       # y: 0 ~ 5
				if Vector2i(x, y) == mc_body_spawn_point:
					continue         # exclude spawn point of player
				all_cells.append(Vector2i(x, y))
		all_cells.shuffle()

		for i in range(len(target_bodies)):
			target_coordinates.append(all_cells[i])

	assert (len(target_bodies) == len(target_coordinates))
	
	for i in range(len(target_bodies)):
		var t = target_bodies[i]
		var pos = target_coordinates[i]
		t.snap_to_cell(pos)

	_refresh_collection_readout()
	
	HintLabel.text = "Ready. Write Python code and press Submit."

func _refresh_collection_readout() -> void:
	var collected: int = robot_api.get_collected_target_count()
	targets_collected_label.text = "TARGETS COLLECTED: %d / %d" % [
		collected, num_of_targets
	]
	targets_remaining_label.text = "REMAINING: %d" % (num_of_targets - collected)


## Compiles [param code_text] and performs each resulting action, one instruction at a time.
##
## This is a coroutine: it uses await internally on
## [method mcBody.tile_movement] so each tile move plays out over its
## animation time. Callers in the UI must await this
## method if they need to know when execution has finished — otherwise the
## call returns at the first await and any code after it runs
## prematurely (e.g. re-enabling buttons mid-run).
##
## Behaviour by instruction:
## - [constant Compiler.ErrorCode.EMPTY_CODE] — writes "empty Code!!!"
##   to [member GameMapScene.HintLabel].
## - [constant Compiler.Action.MOVE_UP] / [code]DOWN[/code] /
##   [code]LEFT[/code] / [code]RIGHT[/code] — moves [member mc_body] one
##   tile per count, awaiting each step.
## - Any other value trips an assert (indicates a compiler/level mismatch).
##
## [param code_text] The raw text from the UI code editor.
func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	robot_api.begin_run()
	HintLabel.text = "Running..."
	compiler.run_code(
		code_text, 
		{
			"cords" : _vector2_array_to_nested_array(target_coordinates),
		},
	)

func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary = await robot_api.dispatch(method, args)
	
	if not compiler.is_running or ticket != compiler.generation:
		return
	if result.has("collected"):
		_refresh_collection_readout()
		if not result.collected:
			level_failed.emit("Move onto an uncollected battery before using robot.collect().")
			stop_code()
			return
		if result.all_collected:
			level_completed.emit()
			stop_code()
			return
	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))
