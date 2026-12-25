extends GameMapScene

@onready var road_tiles: TileMapLayer = $RoadTileMapLayer

@onready var mc_body: mcBody = $MCBody
@onready var enemy_bodies: Array[mcBody] = [
	$EnemyBody as mcBody,
	$EnemyBody2 as mcBody,
]

@onready var items_container: Node2D = $Items
@onready var item_template: Sprite2D = $Items/ItemTemplate


const POWER_REQUIRED: int = 1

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
	"#P...PE...#",
	"#.#.#.#.#.#",
	"#P.......P#",
	"###########",
]


var robot_start_cell: Vector2i = Vector2i.ZERO
var enemy_start_cells: Array[Vector2i] = []

var power_cells: Array[Vector2i] = []
var power_item_nodes: Array[Sprite2D] = []

var has_power_chip: bool = false
var turn_number: int = 0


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
	enemy_start_cells.clear()
	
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
					enemy_start_cells.append(cell)
				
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
	
	_cache_road_sample()
	_build_arena()
	
	assert(
		enemy_start_cells.size() == enemy_bodies.size(),
		"The number of E markers must match the number of enemy nodes."
	)
	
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
		"Each live enemy moves once after every successful robot move.",
		"Enemies use BFS to chase the robot.",
		"Carry one Power Chip at a time. Defeating an enemy spends it.",
		"Enemies attack first on occupied tiles. Any Power Chip on that tile stays on the floor.",
		"Use robot.get_state() to inspect the arena.",
		"Find another Power Chip after each defeat. Uncollected chips stay on the map.",
	])
	
func level_reset() -> void:
	compiler.cancel()
	robot_api.stop()

	level_finished = false
	has_power_chip = false
	turn_number = 0

	mc_body.show()
	mc_body.snap_to_cell(robot_start_cell)
	$MCBody/AnimatedSprite2D.play(&"default")

	for index in range(enemy_bodies.size()):
		var enemy: mcBody = enemy_bodies[index]
		enemy.snap_to_cell(enemy_start_cells[index])
		enemy.show()

		var sprite := enemy.get_node("AnimatedSprite2D") as AnimatedSprite2D
		sprite.play(&"default")

	for item in power_item_nodes:
		item.show()

	_set_power_item_positions()
	_update_status()
	

## For grid collision and scan()
func _enemy_at(cell: Vector2i) -> mcBody:
	for enemy in enemy_bodies:
		if enemy.visible and enemy.get_cell() == cell:
			return enemy
		
	return null


## For victory conditions and on-screen text
func _enemies_remaining() -> int:
	var count: int = 0
	
	for enemy in enemy_bodies:
		if enemy.visible:
			count += 1
		
	return count
	
	
func _update_status(message: String = "") -> void:
	if HintLabel == null:
		return
		
	var charged_text := "NO"
	
	if has_power_chip:
		charged_text = "YES"
	
	HintLabel.text = (
		"Turn: %d | Enemies left: %d | Power: %d/%d | Charged: %s"
		% [
			turn_number,
			_enemies_remaining(),
			int(has_power_chip),
			POWER_REQUIRED,
			charged_text,
		]
	)
	
	if message.is_empty():
		message = "Ready to defeat one enemy." if has_power_chip else "Find a Power Chip before touching an enemy."
	HintLabel.text += "\n" + message
		

## Leave the chip on the map if the robot is already charged.
func _collect_power_at(cell: Vector2i) -> void:
	if has_power_chip:
		return

	for index in range(power_cells.size()):
		var item: Sprite2D = power_item_nodes[index]
		if power_cells[index] == cell and item.visible:
			item.hide()
			has_power_chip = true
			mc_body.collect()
			return


func _can_defeat_enemy() -> bool:
	return has_power_chip


## Resolve contact using the chip the robot was already carrying.
func _resolve_robot_enemy_collision(enemy: mcBody) -> void:
	if not _can_defeat_enemy():
		_finish_level_failure()
		return

	has_power_chip = false
	enemy.hide()

	if _enemies_remaining() == 0:
		_finish_level_success()


func _finish_level_success() -> void:
	if level_finished:
		return
	
	level_finished = true
	
	var robot_sprite := (
		$MCBody/AnimatedSprite2D as AnimatedSprite2D
	)
	
	if robot_sprite.sprite_frames.has_animation(&"happy"):
		robot_sprite.play(&"happy")
	
	HintLabel.text = "All enemies defeated in %d turns!" % turn_number
	
	level_completed.emit()
	stop_code()


func _finish_level_failure() -> void:
	if level_finished:
		return
	
	level_finished = true
	
	HintLabel.text = (
		"The enemy caught the robot before it was charged."
	)
	
	level_failed.emit("You need one Power Chip for each enemy. Find another chip before contact.")
	
	stop_code()
	
## Enemy BFS
func _find_shortest_path(start: Vector2i, goal: Vector2i, blocked_cells: Array[Vector2i]) -> Array[Vector2i]:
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
				
			if blocked_cells.has(next_cell):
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
	
func _run_enemy_phase(run_generation: int) -> void:
	for enemy in enemy_bodies:
		if level_finished or compiler.generation != run_generation:
			return

		if not enemy.visible:
			continue

		var blocked_cells: Array[Vector2i] = []
		for other_enemy in enemy_bodies:
			if other_enemy != enemy and other_enemy.visible:
				blocked_cells.append(other_enemy.get_cell())

		var from_cell: Vector2i = enemy.get_cell()
		var goal: Vector2i = mc_body.get_cell()
		var path: Array[Vector2i] = _find_shortest_path(
			from_cell, goal, blocked_cells
		)

		var direction: Vector2i = Vector2i.ZERO

		if path.size() >= 2:
			direction = path[1] - from_cell
		else:
			# 如果另一個敵人堵住通往 Robot 的路，先走一格空路。
			for fallback_direction in ENEMY_DIRECTIONS:
				var next_cell: Vector2i = from_cell + fallback_direction

				if road_tiles.get_cell_source_id(next_cell) == -1:
					continue
				if blocked_cells.has(next_cell):
					continue

				direction = fallback_direction
				break

		if direction == Vector2i.ZERO:
			continue

		var moved: bool = await enemy.tile_movement(Vector2(direction))

		if compiler.generation != run_generation:
			return

		if moved and enemy.get_cell() == goal:
			_resolve_robot_enemy_collision(enemy)


## Create a complete Robot round
func _execute_player_turn(method: String, args: Array, run_generation: int) -> Dictionary:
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
	
	if not mc_body.can_move(direction):
		_on_mc_bumped_wall()
		return {"value": false}
	
	var moved: bool = await mc_body.tile_movement(Vector2(direction))
	if not moved or compiler.generation != run_generation:
		return {"value": false}
	
	turn_number += 1
	var arrival_cell: Vector2i = mc_body.get_cell()
	var enemy: mcBody = _enemy_at(arrival_cell)

	# An occupied tile is an encounter. Its chip stays on the floor.
	if enemy != null:
		_resolve_robot_enemy_collision(enemy)
	else:
		_collect_power_at(arrival_cell)
	
	if not level_finished:
		await _run_enemy_phase(run_generation)
	
	if compiler.generation == run_generation and not level_finished:
		_update_status()
	
	return {"value": true}
	
## After the robot steps, resolve contact or pick up a chip. Then run the enemy phase before replying to Python.


## Working with Python APIs
func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	
	if MOVE_DIRECTIONS.has(method):
		result = await _execute_player_turn(method, args, ticket)
	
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
	var enemy_positions: Array = []
	
	for enemy in enemy_bodies:
		if enemy.visible:
			var cell: Vector2i = enemy.get_cell()
			enemy_positions.append([cell.x, cell.y])
	
	return {
		"position": [robot_cell.x, robot_cell.y],
		"enemy_positions": enemy_positions,
		"enemies_remaining": enemy_positions.size(),
		"enemy_position": enemy_positions[0] if not enemy_positions.is_empty() else null,
		"walkable_cells": walkable_cells,
		"power_items": remaining_items,
		"power": int(has_power_chip),
		"power_required": POWER_REQUIRED,
		"can_defeat_enemy": _can_defeat_enemy(),
		"turn": turn_number,
	}
	

func _describe_cell(cell: Vector2i) -> String:
	if road_tiles.get_cell_source_id(cell) == -1:
		return "wall"
	
	if _enemy_at(cell) != null:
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


func _on_running_changed(running: bool) -> void:
	if running:
		return
	
	robot_api.stop()
	
	for enemy in enemy_bodies:
		enemy.cancel_pending_movement()


func _on_execution_finished() -> void:
	if not level_finished:
		_update_status(
			"Program finished before the enemy was defeated."
		)


func _on_execution_cancelled() -> void:
	
	if not level_finished:
		_update_status("Execution stopped.")
