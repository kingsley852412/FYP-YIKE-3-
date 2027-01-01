## an implementation of [GameMapScene].
##
## This is for a level of finding Target in minimum step
## player should use target's location to find it in minimum step

extends GameMapScene

## Wire-level calls player code may send in this level.
const ALLOWED_CALLS: Array[String] = [
	"robot.can_move",
	"robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right",
	"robot.position", "robot.target_position", "robot.target_reached", "robot.rescue",
]

## One page per mission-useful function for planning the shortest route.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "robot.position",
		"rpc": "robot.position",
		"description": "Read the robot's current tile without spending a step.",
		"returns": "An (x, y) tuple.",
	},
	{
		"signature": "robot.target_position",
		"rpc": "robot.target_position",
		"description": "Read the target's tile without spending a step.",
		"returns": "An (x, y) tuple.",
	},
	{
		"signature": "robot.move_up(steps=1)",
		"rpc": "robot.move_up",
		"description": "Move up by steps tiles. Each tile moved uses one step from the minimum budget.",
	},
	{
		"signature": "robot.move_down(steps=1)",
		"rpc": "robot.move_down",
		"description": "Move down by steps tiles. Each tile moved uses one step from the minimum budget.",
	},
	{
		"signature": "robot.move_left(steps=1)",
		"rpc": "robot.move_left",
		"description": "Move left by steps tiles. Each tile moved uses one step from the minimum budget.",
	},
	{
		"signature": "robot.move_right(steps=1)",
		"rpc": "robot.move_right",
		"description": "Move right by steps tiles. Each tile moved uses one step from the minimum budget.",
	},
	{
		"signature": "robot.target_reached()",
		"rpc": "robot.target_reached",
		"description": "Check whether the robot is standing on the target tile.",
		"returns": "True if the robot is on the target; otherwise False.",
	},
	{
		"signature": "robot.rescue()",
		"rpc": "robot.rescue",
		"description": "Rescue the target after arriving on its tile.",
	},
]

## The player-controlled robot. Handles grid-locked movement by using roadTileMapLayer.
@onready var mc_body: mcBody = $MCBody

## The goal marker the player must move [member mc_body] onto.
@onready var target_body: mcBody = $TargetBody
@onready var steps_used_label: Label = %StepsUsedLabel
@onready var steps_remaining_label: Label = %StepsRemainingLabel

## Called when the node enters the scene tree.
## Intentionally empty — all setup is deferred to [method setup], which is
## called by the [Level] UI after this node is added as a child.
func _ready() -> void:
	super._ready()
	robot_api.body = mc_body
	robot_api.target_body = target_body
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)
	
	mc_body.bumped_into_wall.connect(_on_mc_bumped_wall)
	
# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	_refresh_step_readout()
	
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
			"Read (x, y) from robot.position and (tx, ty) from robot.target_position.",
			"Move abs(tx - x) tiles horizontally and abs(ty - y) vertically.",
			"Move left for a smaller x, and up for a smaller y. Avoid detours.",
			"Call robot.rescue() when you reach the target.",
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
	robot_api.begin_run()
	
	var mc_cell := Vector2i(5, 2)
	
	mc_body.snap_to_cell(mc_cell)
	var mc_animated_sprite: AnimatedSprite2D = $MCBody/AnimatedSprite2D
	mc_animated_sprite.play("default")
	
	var target_cell: Vector2i = target_body.get_cell()
	while not replaying_puzzle:
		target_cell = Vector2i(randi_range(0, 10), randi_range(0, 5))
		var dx: int = abs(target_cell.x - mc_cell.x)
		var dy: int = abs(target_cell.y - mc_cell.y)
		# Accept only if OUTSIDE the 3x3 block around mc_body.
		if dx > 1 or dy > 1:
			break

	target_body.snap_to_cell(target_cell)
	
	var min_steps: int = abs(target_cell.x - mc_cell.x) + abs(target_cell.y - mc_cell.y)
	robot_api.max_movement_steps = min_steps
	_refresh_step_readout()
	
	HintLabel.text = "Ready. Write Python code and press Submit."

func _refresh_step_readout() -> void:
	steps_used_label.text = "STEPS USED: %d / %d" % [
		robot_api.steps_used, robot_api.max_movement_steps
	]
	steps_remaining_label.text = "REMAINING: %d" % maxi(
		0, robot_api.max_movement_steps - robot_api.steps_used
	)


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
	compiler.run_code(code_text)

func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary = await robot_api.dispatch(method, args)
	
	if result.has("rescued"):
		if result["rescued"] == true:
			level_completed.emit()
		elif result["rescued"] == false:
			level_failed.emit("Target not Rescued!")
		else:
			assert(false, "unexpected value: non-bool value on result['rescued']")
			
		stop_code()

	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))
