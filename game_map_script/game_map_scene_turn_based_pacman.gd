extends GameMapScene

## Wire-level calls player code may send in this level. Each accepted move is
## one turn; the enemy acts after a successful robot move.
const ALLOWED_CALLS: Array[String] = [
	"robot.get_state", "robot.scan",
	"robot.move_up", "robot.move_down", "robot.move_left", "robot.move_right",
]

## One page per mission-useful call for reading the turn and choosing a move.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "robot.get_state()",
		"rpc": "robot.get_state",
		"description": "Read the whole battle state: position and enemy_position as [x, y]; walkable_cells; power_items; power; power_required; can_defeat_enemy; and turn. The enemy takes its next move after each successful robot move, so call get_state() again before choosing the next step.",
		"returns": "A dictionary describing the robot, enemy and remaining Power Chips.",
	},
	{
		"signature": "robot.scan()",
		"rpc": "robot.scan",
		"description": "Inspect the current cell and its four neighbours. Returns position [x, y] and the names of the current, up, down, left and right cells. A cell name is wall, floor, power or enemy.",
		"returns": "A dictionary describing the local surroundings.",
	},
	{
		"signature": "robot.move_up()",
		"rpc": "robot.move_up",
		"description": "Attempt exactly one cell up. A blocked move returns False and does not let the enemy act; a successful move gives the enemy one turn.",
		"returns": "True if the robot entered the neighbouring cell; otherwise False.",
	},
	{
		"signature": "robot.move_down()",
		"rpc": "robot.move_down",
		"description": "Attempt exactly one cell down. A blocked move returns False and does not let the enemy act; a successful move gives the enemy one turn.",
		"returns": "True if the robot entered the neighbouring cell; otherwise False.",
	},
	{
		"signature": "robot.move_left()",
		"rpc": "robot.move_left",
		"description": "Attempt exactly one cell left. A blocked move returns False and does not let the enemy act; a successful move gives the enemy one turn.",
		"returns": "True if the robot entered the neighbouring cell; otherwise False.",
	},
	{
		"signature": "robot.move_right()",
		"rpc": "robot.move_right",
		"description": "Attempt exactly one cell right. A blocked move returns False and does not let the enemy act; a successful move gives the enemy one turn.",
		"returns": "True if the robot entered the neighbouring cell; otherwise False.",
	},
]

@onready var road_tiles: TileMapLayer = $RoadTileMapLayer

@onready var mc_body: mcBody = $MCBody
@onready var enemy_body: mcBody = $EnemyBody

@onready var items_container: Node2D = $Items
@onready var item_template: Sprite2D = $Items/ItemTemplate


const POWER_REQUIRED: int = 3

const MOVE_DIRECTIONS: Dictionary = {
	"robot.move_up": Vector2i.UP,
	"robot.move_down": Vector2i.DOWN,
	"robot.move_left": Vector2i.LEFT,
	"robot.move_right": Vector2i.RIGHT,
}

## When the enemy's BFS encounters paths of equal length, it selects one based on this order.
const ENEMY_DIRECTIONS: Array[Vector2i] = [
	Vector2i.UP,
	Vector2i.LEFT,
	Vector2i.DOWN,
	Vector2i.RIGHT,
]


## # = wall
## R = robot start
## E = enemy start
## P = Power Chip
## . = empty walkable cell
const ARENA_ROWS: Array[String] = [
	"###########",
	"#R..#...E.#",
	"#P#.#.#.#.#",
	"#P...P....#",
	"#.#.#.#.#.#",
	"#P.......P#",
	"###########",
]


var robot_start_cell: Vector2i = Vector2i.ZERO
var enemy_start_cell: Vector2i = Vector2i.ZERO

var power_cells: Array[Vector2i] = []
var power_item_nodes: Array[Sprite2D] = []

var power_collected: int = 0
var turn_number: int = 0

var enemy_alive: bool = true
var level_finished: bool = false

## Use one of the existing Road tiles from the scene as a map sample.
var road_source_id: int = -1
var road_atlas_coords: Vector2i = Vector2i.ZERO
var road_alternative: int = 0


## Create an Open Map
func _cache_road_sample() -> void:
	var used_cells: Array[Vector2i] = road_tiles.get_used_cells()
	
	assert(
		not used_cells.is_empty(),
		"RoadTileMapLayer needs at least one sample tile."
	)
	
	var sample_cell: Vector2i = used_cells[0]
	
	road_source_id = road_tiles.get_cell_source_id(sample_cell)
	road_atlas_coords = road_tiles.get_cell_atlas_coords(sample_cell)
	road_alternative = road_tiles.get_cell_alternative_tile(sample_cell)


func _build_arena() -> void:
	road_tiles.clear()
	power_cells.clear()
	
	for y in range(ARENA_ROWS.size()):
		var row: String = ARENA_ROWS[y]
		
		assert(
			row.length() == 11,
			"Arena row %d must contain exactly 11 characters." % y
		)
		
		for x in range(row.length()):
			var symbol: String = row.substr(x, 1)
			var cell := Vector2i(x, y)
			
			## # Indicates the absence of a road tile; therefore, it is impassable.
			if symbol == "#":
				continue
			
			road_tiles.set_cell(
				cell,
				road_source_id,
				road_atlas_coords,
				road_alternative
			)
			
			match symbol:
				"R":
					robot_start_cell = cell
				
				"E":
					enemy_start_cell = cell
				
				"P":
					power_cells.append(cell)


## Create Power Chips
func _create_power_items() -> void:
	item_template.visible = false
	power_item_nodes.clear()

	for index in range(power_cells.size()):
		var item := item_template.duplicate() as Sprite2D

		item.name = "PowerChip_%02d" % (index + 1)
		item.visible = true

		items_container.add_child(item)
		power_item_nodes.append(item)

	_set_power_item_positions()


func _set_power_item_positions() -> void:
	assert(
		power_item_nodes.size() == power_cells.size(),
		"Power item node count does not match power cells."
	)

	for index in range(power_cells.size()):
		var cell: Vector2i = power_cells[index]

		power_item_nodes[index].global_position = (
			road_tiles.to_global(
				road_tiles.map_to_local(cell)
			)
		)
		
## Initialize
func _ready() -> void:
	super._ready()
	
	robot_api.body = mc_body
	robot_api.target_body = enemy_body
	
	_cache_road_sample()
	_build_arena()
	_create_power_items()
	
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)
	
	mc_body.bumped_into_wall.connect(_on_mc_bumped_wall)


func setup(hint_label_input: Label) -> void:
	super.setup(hint_label_input)
	
	hints.append_array([
		"Every successful robot move gives the enemy one turn.",
		"The enemy uses BFS to follow the shortest path.",
		"Collect 3 Power Chips before touching the enemy.",
		"Use robot.get_state() to inspect the arena.",
		"Recalculate your route after every turn because the enemy moves.",
	])
	
func level_reset() -> void:
	compiler.cancel()
	robot_api.stop()
	enemy_body.cancel_pending_movement()

	level_finished = false
	enemy_alive = true

	power_collected = 0
	turn_number = 0

	mc_body.visible = true
	enemy_body.visible = true

	mc_body.snap_to_cell(robot_start_cell)
	enemy_body.snap_to_cell(enemy_start_cell)

	var robot_sprite := $MCBody/AnimatedSprite2D as AnimatedSprite2D

	var enemy_sprite := $EnemyBody/AnimatedSprite2D as AnimatedSprite2D

	robot_sprite.play("default")
	enemy_sprite.play("default")

	for item in power_item_nodes:
		item.visible = true

	_set_power_item_positions()
	_update_status("Collect 3 Power Chips, then defeat the enemy.")
	
	
func _update_status(message: String = "") -> void:
	if HintLabel == null:
		return
		
	var charged_text := "NO"
	
	if power_collected >= POWER_REQUIRED:
		charged_text = "YES"
	
	HintLabel.text = (
		"Turn: %d | Power: %d/%d | Charged: %s"
		% [
			turn_number,
			power_collected,
			POWER_REQUIRED,
			charged_text,
		]
	)
	
	if not message.is_empty():
		HintLabel.text += "\n" + message
		

##  Collect Power Chips
func _collect_power_at(cell: Vector2i) -> void:
	for index in range(power_cells.size()):
		if power_cells[index] != cell:
			continue
		
		var item: Sprite2D = power_item_nodes[index]
		
		if not item.visible:
			return
		
		item.visible = false
		power_collected += 1
		mc_body.collect()
		
		if power_collected >= POWER_REQUIRED:
			_update_status(
				"Power ready! Touch the enemy to defeat it."
			)
		else:
			_update_status(
				"Power Chip collected."
			)
		
		return
		
## Determine whether it is charged
func _can_defeat_enemy() -> bool:
	return power_collected >= POWER_REQUIRED
	

## Collision Outcome
## Collision checks must be performed in two scenarios:
## 1. The Robot moves onto the tile occupied by the Enemy.
## 2. The Enemy moves onto the tile occupied by the Robot.
## Returns `true` if the level is completed or failed.
func _resolve_robot_enemy_collision() -> bool:
	if not enemy_alive:
		return false
	
	if mc_body.get_cell() != enemy_body.get_cell():
		return false
	
	if _can_defeat_enemy():
		_finish_level_success()
	else:
		_finish_level_failure()
	
	return true


func _finish_level_success() -> void:
	if level_finished:
		return
	
	level_finished = true
	enemy_alive = false
	enemy_body.visible = false
	
	var robot_sprite := (
		$MCBody/AnimatedSprite2D as AnimatedSprite2D
	)
	
	if robot_sprite.sprite_frames.has_animation(&"happy"):
		robot_sprite.play(&"happy")
	
	HintLabel.text = (
		"Enemy defeated! "
		+ "The robot used %d Power Chips in %d turns."
		% [power_collected, turn_number]
	)
	
	level_completed.emit()
	stop_code()


func _finish_level_failure() -> void:
	if level_finished:
		return
	
	level_finished = true
	
	HintLabel.text = (
		"The enemy caught the robot before it was charged."
	)
	
	level_failed.emit(
		"Collect at least %d Power Chips before touching the enemy."
		% POWER_REQUIRED
	)
	
	stop_code()
	
## Enemy BFS
func _find_shortest_path(start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var frontier: Array[Vector2i] = [start]
	var frontier_index: int = 0
	
	var came_from: Dictionary = {}
	came_from[start] = start
	
	while frontier_index < frontier.size():
		var current: Vector2i = frontier[frontier_index]
		frontier_index += 1
		
		if current == goal:
			break
		
		for direction in ENEMY_DIRECTIONS:
			var next_cell: Vector2i = current + direction
			
			if road_tiles.get_cell_source_id(next_cell) == -1:
				continue
			
			if came_from.has(next_cell):
				continue
			
			came_from[next_cell] = current
			frontier.append(next_cell)
	
	if not came_from.has(goal):
		return []
	
	var path: Array[Vector2i] = []
	var path_cell: Vector2i = goal
	
	while path_cell != start:
		path.push_front(path_cell)
		path_cell = came_from[path_cell]
	
	path.push_front(start)
	
	return path
	
func _enemy_turn() -> void:
	if level_finished or not enemy_alive:
		return
	
	var enemy_cell: Vector2i = enemy_body.get_cell()
	var robot_cell: Vector2i = mc_body.get_cell()
	
	var path: Array[Vector2i] = _find_shortest_path(enemy_cell, robot_cell)
	
	## path[0] is the enemy's current position.
	## path[1] is the next cell calculated by BFS.
	if path.size() < 2:
		return
	
	## The enemy only takes `path[1]` at each step,
	## moving just one square at a time,
	## rather than traversing the entire BFS path in a single move.
	var next_cell: Vector2i = path[1]
	var direction: Vector2i = next_cell - enemy_cell
	
	if await enemy_body.tile_movement(Vector2(direction)):
		_resolve_robot_enemy_collision()


## Create a complete Robot round
func _execute_player_turn(method: String, args: Array) -> Dictionary:
	if level_finished:
		return {
			"error": "The level has already ended."
		}
		
	if args.size() != 1:
		return {
			"error": "Movement expects exactly one steps argument."
		}
	
	if not (args[0] is int or args[0] is float):
		return {
			"error": "Steps must be a number."
		}
	
	var requested_steps: float = float(args[0])
	
	## In turn-based levels, you can only move one space at a time.
	if requested_steps != 1.0:
		return {
			"error": (
				"Move exactly one cell per turn. "
				+ "Use robot.move_up(), move_down(), "
				+ "move_left(), or move_right()."
			)
		}
	
	var direction: Vector2i = MOVE_DIRECTIONS[method]
	
	var moved: bool = await mc_body.tile_movement(Vector2(direction))
	
	## Hitting a wall does not grant the enemy a turn.
	if not moved:
		return {"value": false}
	
	turn_number += 1
	_collect_power_at(mc_body.get_cell())

	## The robot moves into an enemy square.
	if _resolve_robot_enemy_collision():
		return {"value": true}
	
	## It is the enemy's turn only after the Robot has successfully completed one square.
	var ticket := compiler.generation
	await _enemy_turn()
	if ticket != compiler.generation:
		return {"error": "Execution cancelled"}

	if not level_finished:
		_update_status()
	
	return {"value": true}
	
## The turn order is now: Player calls move-> Robot completes an animation for one tile
## -> Turn + 1 -> Collect the Power Chip -> Check collision
## -> Enemy moves one tile using BFS -> Check if the Enemy has collided with the Robot
## -> Respond to the Python worker -> Player’s next line of Python code begins
## This prevents the Robot and the Enemy from running around randomly at the same time.


## Working with Python APIs
func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	
	if MOVE_DIRECTIONS.has(method):
		result = await _execute_player_turn(method, args)
	
	else:
		match method:
			"robot.get_state":
				if not args.is_empty():
					result = {
						"error": "get_state() does not accept arguments."
					}
				else:
					result = {
						"value": _get_game_state()
					}
			
			"robot.scan":
				if not args.is_empty():
					result = {
						"error": "scan() does not accept arguments."
					}
				else:
					result = {
						"value": _get_local_scan()
					}
			
			"robot.goto", \
			"robot.rescue", \
			"robot.collect", \
			"robot.target_position":
				result = {
					"error": (
						"%s is unavailable in this turn-based level."
						% method
					)
				}
			
			_:
				result = await robot_api.dispatch(method, args)
		
	compiler.reply(
		request_id,
		ticket,
		result.get("value"),
		result.get("error", "")
	)


## Provide complete game state
func _get_game_state() -> Dictionary:
	var walkable_cells: Array = []
	
	for cell in road_tiles.get_used_cells():
		walkable_cells.append([cell.x, cell.y])
	
	var remaining_items: Array = []
	
	for index in range(power_cells.size()):
		if power_item_nodes[index].visible:
			var item_cell: Vector2i = power_cells[index]
			remaining_items.append([
				item_cell.x,
				item_cell.y,
			])
	
	var robot_cell: Vector2i = mc_body.get_cell()
	var enemy_cell: Vector2i = enemy_body.get_cell()
	
	return {
		"position": [robot_cell.x, robot_cell.y],
		"enemy_position": [enemy_cell.x, enemy_cell.y],
		"walkable_cells": walkable_cells,
		"power_items": remaining_items,
		"power": power_collected,
		"power_required": POWER_REQUIRED,
		"can_defeat_enemy": _can_defeat_enemy(),
		"turn": turn_number,
	}
	

func _describe_cell(cell: Vector2i) -> String:
	if road_tiles.get_cell_source_id(cell) == -1:
		return "wall"
	
	if enemy_alive and cell == enemy_body.get_cell():
		return "enemy"
	
	for index in range(power_cells.size()):
		if (
			power_cells[index] == cell
			and power_item_nodes[index].visible
		):
			return "power"
	
	return "floor"


func _get_local_scan() -> Dictionary:
	var current: Vector2i = mc_body.get_cell()
	
	return {
		"position": [current.x, current.y],
		"current": _describe_cell(current),
		"up": _describe_cell(current + Vector2i.UP),
		"down": _describe_cell(current + Vector2i.DOWN),
		"left": _describe_cell(current + Vector2i.LEFT),
		"right": _describe_cell(current + Vector2i.RIGHT),
	}
	
	
func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	
	robot_api.begin_run()
	HintLabel.text = "Running turn-based battle..."
	
	compiler.run_code(code_text)


func stop_code() -> void:
	enemy_body.cancel_pending_movement()
	super.stop_code()


func _on_running_changed(running: bool) -> void:
	if not running:
		robot_api.stop()
		enemy_body.cancel_pending_movement()


func _on_execution_finished() -> void:
	if not level_finished:
		_update_status(
			"Program finished before the enemy was defeated."
		)


func _on_execution_cancelled() -> void:
	enemy_body.cancel_pending_movement()
	
	if not level_finished:
		_update_status("Execution stopped.")
