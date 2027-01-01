extends GameMapScene

## Wire-level calls player code may send in this level. position and move_*
## are also used internally while robot.goto() walks.
const ALLOWED_CALLS: Array[String] = [
	"robot.can_move", "robot.position",
	"robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right",
	"robot.goto", "robot.rescue",
]

## One page per mission-useful function for finding and reaching the nearest pillar.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "robot.position",
		"rpc": "robot.position",
		"description": "Read the robot's current tile for comparing Manhattan distances to pillars.",
		"returns": "An (x, y) tuple.",
	},
	{
		"signature": "robot.move_up(steps=1)",
		"rpc": "robot.move_up",
		"description": "Move up by steps tiles. Every tile moved spends the step budget.",
	},
	{
		"signature": "robot.move_down(steps=1)",
		"rpc": "robot.move_down",
		"description": "Move down by steps tiles. Every tile moved spends the step budget.",
	},
	{
		"signature": "robot.move_left(steps=1)",
		"rpc": "robot.move_left",
		"description": "Move left by steps tiles. Every tile moved spends the step budget.",
	},
	{
		"signature": "robot.move_right(steps=1)",
		"rpc": "robot.move_right",
		"description": "Move right by steps tiles. Every tile moved spends the step budget.",
	},
	{
		"signature": "robot.goto(position)",
		"rpc": "robot.goto",
		"description": "Walk to a pillar position from pillars. Every tile moved spends the same step budget as robot.move_*().",
		"returns": "True on arrival; False if a step cannot be completed.",
	},
	{
		"signature": "robot.rescue()",
		"rpc": "robot.rescue",
		"description": "Rescue the charging pillar. The robot must be standing on a pillar; rescue fails on an ordinary tile.",
	},
]

## Level 8: reach the closest charging pillar using Manhattan distance.
##
## Multiple target bodies are only temporary pillar visuals. They are
## duplicated from TargetBody the same way as the multiple-collection level.

@onready var mc_body: mcBody = $MCBody
@onready var target_body: mcBody = $TargetBody
@onready var target_bodies: Array[mcBody] = []

var num_of_pillars: int = 5
var pillar_coordinates: Array[Vector2] = []
var start_cell: Vector2i = Vector2i(5, 2)


func _ready() -> void:
	super._ready()

	target_bodies.append(target_body)
	for i in range(num_of_pillars - 1):
		var new_target: mcBody = target_body.duplicate()
		new_target.name = "Pillar_%d" % (i + 1)
		add_child(new_target)
		move_child(new_target, mc_body.get_index())
		target_bodies.append(new_target)

	robot_api.body = mc_body
	robot_api.target_body = target_body
	robot_api.set_target_bodies(target_bodies)

	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)

	mc_body.bumped_into_wall.connect(_on_mc_bumped_wall)


func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)

	hints.append_array(
		[
			"`pillars` is a list of [x, y] positions for all charging pillars.",
			"The Manhattan distance from (x, y) to (px, py) is abs(x - px) + abs(y - py).",
			"Use robot.position to get the robot's current [x, y].",
			"Loop over `pillars`, calculate every distance, and remember the closest coordinate.",
			"You have exactly enough movement steps to reach the closest pillar. Tied closest pillars are all allowed.",
			"Use robot.move_* or robot.goto to reach it, then call robot.rescue().",
			"robot.target_position and robot.target_reached() are not available in this level.",
		]
	)


func level_reset() -> void:
	compiler.cancel()
	robot_api.stop()

	mc_body.snap_to_cell(start_cell)
	var mc_animated_sprite: AnimatedSprite2D = $MCBody/AnimatedSprite2D
	mc_animated_sprite.play("default")

	for t in target_bodies:
		t.visible = true
	robot_api.set_target_bodies(target_bodies)

	if not replaying_puzzle:
		pillar_coordinates = []
		var all_cells: Array[Vector2i] = []
		for x in range(11):
			for y in range(6):
				if Vector2i(x, y) == start_cell:
					continue
				all_cells.append(Vector2i(x, y))
		all_cells.shuffle()

		for i in range(len(target_bodies)):
			pillar_coordinates.append(Vector2(all_cells[i]))

	assert(len(target_bodies) == len(pillar_coordinates))

	var min_distance: int = 999
	for i in range(len(target_bodies)):
		var t: mcBody = target_bodies[i]
		var pos: Vector2i = Vector2i(pillar_coordinates[i])
		t.snap_to_cell(pos)
		min_distance = min(min_distance, abs(pos.x - start_cell.x) + abs(pos.y - start_cell.y))

	robot_api.max_movement_steps = min_distance
	HintLabel.text = "Ready. Find the nearest charging pillar, reach it and call robot.rescue()."


func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	robot_api.begin_run()
	HintLabel.text = "Running..."
	compiler.run_code(
		code_text,
		{
			"pillars": _vector2_array_to_nested_array(pillar_coordinates),
		},
	)


func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	if (method == "robot.target_reached" or method == "robot.target_position"):
		result = {'error': 'function not available in this Level!'}
	else:
		result = await robot_api.dispatch(method, args)

	if result.has("rescued"):
		if result["rescued"]:
			level_completed.emit()
		elif not result["rescued"]:
			level_failed.emit("The robot is not at a charging pillar!")
		else:
			assert(false, "unexpected value: non-bool value on result['rescued']")

		stop_code()

	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))
