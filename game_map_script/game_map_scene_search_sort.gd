## this class is the base class for script in Level about Sorting And Searching.
## specific level's script is child class of this class
class_name GameMapSceneSearchSort
extends GameMapScene

## The player-controlled robot. Handles grid-locked movement by using roadTileMapLayer.
@onready var mc_body: mcBody = $MCBody

## The goal marker the player must move [member mc_body] onto.
## in this level, target_body is used as a template to duplicate multiple target_bodies
## since this level has multiple target to collect
@onready var target_body: mcBody = $TargetBody

## this array stores the multiple target bodies
@onready var target_bodies: Array[mcBody] = []

# num of targets to collect, (including the initial target_body, that is used as template for duplication
var num_of_targets: int
# for storing Randomized Spawn Points of targets, used in execute code to initialize namespace
var target_coordinates: Array[Vector2] = []
# for storing array values to be used by player
var array_values: Array[int] = []
var _initial_values: Array[int] = []
# for storing list of coordinate the robot should goto, when it Get/Set an Array Element
var goto_coordinates: Array[Vector2] = []

## Called when the node enters the scene tree.
## all setup is deferred to [method setup], which is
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
	robot_api.target_body = target_body
	# Leave time for worst-case scans and sorting within the worker deadline.
	mc_body.movement_delay = 0.075 if robot_api.requires_manual_sort() else 0.13
	# Moving to an array element is animation only here; algorithm limits are
	# enforced by max_array_access / max_array_swap instead.
	robot_api.max_movement_steps = 1_000_000_000
	robot_api.set_target_bodies(target_bodies)
	robot_api.array_get_item.connect(_on_array_get_item)
	robot_api.array_swap_item.connect(_on_array_swap_item)
	
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)
	
	mc_body.bumped_into_wall.connect(_on_mc_bumped_wall)
	
# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
	
## Reroll on entry or explicit Reset, and undo any previous swaps on Retry.
func level_reset() -> void:
	compiler.cancel()
	robot_api.stop()
	
	# Search/sort levels: Linear Search 11, Bubble Sort 12, Binary Search 13, Quick Sort 15.
	var mc_body_spawn_point: Vector2i = Vector2i(5, 3) if SceneManager.selected_level in [11, 12, 13, 15] else Vector2i(1, 3)
	mc_body.snap_to_cell(mc_body_spawn_point)
	var mc_animated_sprite: AnimatedSprite2D = $MCBody/AnimatedSprite2D
	mc_animated_sprite.play("default")
	
	robot_api.set_target_bodies(target_bodies)	# this is called to reset "Collected" Boolean record in robot_api 

	if replaying_puzzle:
		array_values.assign(_initial_values)
	else:
		_generate_question_answer()
		if robot_api.requires_manual_sort() and array_values == robot_api.answer[0]:
			array_values.reverse()
		_initial_values = array_values.duplicate()
	robot_api.ARRAY_VALUES_REFERENCE = array_values
	if SceneManager.selected_level == 16:
		robot_api.setup_walls(robot_api.answer.size())
	_generate_target_coordinate()		
	_generate_goto_coordinate()		# set goto_coordinate, now Robot knows which grid to go, when it Get/Set array element	

	assert (len(target_bodies) == len(target_coordinates))
	assert (len(target_bodies) == len(array_values))
	
	# move all targets to their position
	for i in range(len(target_bodies)):
		var t = target_bodies[i]
		var pos = target_coordinates[i]
		t.snap_to_cell(pos)
		t.visible = true
			
		# get TargetBody's NumberTag node's Text Label
		var number_tag_label: Label = t.get_node("NumberTag/TextureRect/Label")
		
		# change numberTag number
		number_tag_label.text = "?" if SceneManager.selected_level in [11, 13] else str(array_values[i])

	# reset the limit and record of operations used.
	robot_api.array_access_used = 0
	robot_api.array_swap_used = 0
	
	HintLabel.text = "Ready. Write Python code and press Submit."


func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	robot_api.begin_run()
	HintLabel.text = "Running..."
	compiler.run_code(
		code_text, 
		{
			"array": array_values,
			"_manual_sort": robot_api.requires_manual_sort(),
			"_goto_coordinates" : _vector2_array_to_nested_array(goto_coordinates)	# NOT FOR PLAYER, this is for calculating which grid should the robot goto, when set/get array items
		},
	)

func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary = await robot_api.dispatch(method, args)
	
	if not compiler.is_running or ticket != compiler.generation:
		return
	if method == "robot.submit" and not result.has("error"):
		if result.value:
			level_completed.emit()
		else:
			level_failed.emit("Incorrect answer. Check the index or the order of the array.")
		stop_code()
		return
	elif method == "robot.breakthrough" and not result.has("error"):
		if result["value"] == true:
			# --- 1. 成功打破一面墙 ---
			var broken_idx: int = result["wall_broken"]
			
			# 动态计算每面墙的高度 (calculate, instead of Hard-Coding wall height)
			var wall_height: int = target_bodies.size() / robot_api.answer.size()
			
			# 隐藏这面墙对应的所有 target_bodies (模拟墙体碎裂消失)
			for i in range(broken_idx * wall_height, (broken_idx + 1) * wall_height):
				if i < target_bodies.size():
					target_bodies[i].visible = false
			
			# --- 2. 检查是否所有墙都被打破了 ---
			if result.get("all_broken") == true:
				level_completed.emit() # 通关
				stop_code()
				
		else:
			# --- 3. 打偏了，没有击中弱点 ---
			level_failed.emit("Weak point missed!\nThe sum is not the minimum.")
			stop_code() # 立即终止 Python 代码运行
			
	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))

func _on_array_get_item(index: int) -> void:
	var label: Label = target_bodies[index].get_node("NumberTag/TextureRect/Label")
	label.text = str(array_values[index])


func _on_array_swap_item(index_I: int, index_J: int) -> void:
	
	# swapping the values
	var temp = array_values[index_I]
	array_values[index_I] = array_values[index_J]
	array_values[index_J] = temp
	
	#TODO: maybe put swapping animation here???
	
	# Changing the number on UI, to show the Change	
	for index in [index_I, index_J]:
		var value_label: Label = target_bodies[index].get_node("NumberTag/TextureRect/Label")
		value_label.text = str(array_values[index])
	
	mc_body.swap_array_element()
	
	
## this **ABSTRACT** function is for generating random arrays for the level,
## putting target/ mcbody to their spawn points,

## things to Do when Implementing this Func:
## randomize array value,
## set correct answer in robot_api, send array_values to robot_api by REFERENCE
## set max number of array access (if needed) 
## anything else that are Necessary etc.
func _generate_question_answer() -> void:
	assert(false, "Function Not Implemented!")
	
## generates coordinate the robot should Go to, when it get/set an Array Element
## can OVERRIDE this func in subclass
func _generate_goto_coordinate() -> void:
	# 1. uses duplicate(), to avoid accidentally editing target_coordinates
	goto_coordinates = target_coordinates.duplicate()
	
	for i in range(goto_coordinates.size()):
		goto_coordinates[i].y += 1	# DEFAULT IMEPLEMENTATION: when get/set, goto the grid Below the array item

## generates target coordinates, will be used in level_reset()
## can OVERRIDE this func in subclass
func _generate_target_coordinate() -> void:
	target_coordinates = []
	# generate a vec2 coordinate for each target
	const start_row = 0
	const row_margin = 1
	const board_width = 11

	for i in range(num_of_targets):
		var row_group: int = i / board_width          # int division in GDScript 4
		var col:       int = i % board_width
		var box_row:   int = start_row + row_group * (row_margin + 1)
		target_coordinates.append(Vector2(col, box_row))
