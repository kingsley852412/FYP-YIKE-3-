extends RefCounted
## Only this adapter knows about Godot nodes. Replies contain JSON-compatible data.

signal array_get_item(index: int)
signal array_set_item(index: int, value)
signal array_swap_item(index_I: int, index_J: int)

const DIRECTIONS := {
	"up": Vector2i.UP, "down": Vector2i.DOWN,
	"left": Vector2i.LEFT, "right": Vector2i.RIGHT,
}

var max_movement_steps: int
var max_array_access: int		# this is for Limiting Max number of access to the array, including value assignment, for setting time complexity limit for Sorting/Searching
var max_array_swap: int		# this is for Limiting Max number of Swap to the array, including value assignment, for setting time complexity limit for Sorting/Searching

var body: mcBody
var target_body: mcBody

var hanoi_scene: Node2D = null
var board_scene: Node2D = null  # refers to "K-Queens" GameMapScene nodes

# when initializing robot_api for target_bodies, use the setter function, DO NOT directly set value for this!!!
var _target_bodies: Array[mcBody]
var _target_bodies_collected: Array[bool] = []

# this is an array for storing the answer
# which user uses robot.submit() to submit their answer
var answer: Array = []
# this is a REFERENCE variable, referring to array_values in GameMapScene
# ?! NOTE !? robot_api should never edit array_values, its read-only for robot_api.gd
var ARRAY_VALUES_REFERENCE: Array
# 记录每一面墙是否已被打破 (for level 15, min-subarray), use CLASS METHOD to set/reset this
var _wall_broken: Array[bool] = []


var array_access_used: int = 0
var array_swap_used: int = 0
var steps_used := 0
var _generation := 0

# Level 10 (mushroom boss) owns the authoritative awake schedule here.
var _sneak_configured: bool = false
var _sneak_awake: Array[bool] = []
var _sneak_best_start: int = -1
var _sneak_best_length: int = 0
var _sneak_attempted_this_run: bool = false


func _init(max_steps: int = 100, max_access: int = 1000) -> void:
	max_movement_steps = max_steps
	max_array_access = max_access
	
func set_target_bodies(input_target_bodies: Array[mcBody]):
	## Setting _target_bodies array in robot api.gd, and their "Collected" Boolean record
	_target_bodies = input_target_bodies
	_target_bodies_collected.resize(_target_bodies.size())
	_target_bodies_collected.fill(false)
	
	# they should have same size, 1-to-1 correspondence
	assert(_target_bodies.size() == _target_bodies_collected.size())

# 供 GameMapScene 调用来初始化墙的状态 (for min-subarray Level, which is level 15)
func setup_walls(num_walls: int) -> void:
	_wall_broken.resize(num_walls)
	_wall_broken.fill(false)

func begin_run() -> void:
	stop()
	steps_used = 0
	_sneak_attempted_this_run = false


func requires_manual_sort() -> bool:
	return SceneManager.selected_level in [13, 14]


## Stores a copy of the level-10 schedule plus its unique expected answer.
func setup_sneak_schedule(schedule: Array[bool], expected_start: int, expected_length: int) -> void:
	_sneak_awake.clear()
	_sneak_awake.assign(schedule)
	_sneak_best_start = expected_start
	_sneak_best_length = expected_length
	_sneak_attempted_this_run = false
	_sneak_configured = true

func stop() -> void:
	_generation += 1
	
	if body != null:
		body.cancel_pending_movement()
		
	if hanoi_scene != null:
		hanoi_scene.cancel_pending_animation()


func dispatch(method: String, args: Array) -> Dictionary:	
	#=====================================================
	#section for general Functions
	
	# private function, should NOT be used by players
	if method == "_wait":
		var expected_num_of_param = [0, 1] # 0 or 1 argument is OK
		if not args.size() in expected_num_of_param:
			return _err_arg_count(args.size(), expected_num_of_param)
		
		if args.size() == 1:
			# when has input param for WAITING_TIME
			if not (typeof(args[0]) in [TYPE_INT, TYPE_FLOAT]):
				return {"error": "enter a number!"}
				
			if args[0] < 0:
				return {"error": "enter positive waiting Time!!!"}
				
			# the await here uses "body", but it can also use any Node in the game node tree
			await body.get_tree().create_timer(args[0]).timeout	
		else:
			# Bubble sort can read 110 elements in a single 60-second run.
			var wait_seconds := 0.1 if requires_manual_sort() else 1.0
			await body.get_tree().create_timer(wait_seconds).timeout
		
		return {"value": true}	

	#=====================================================
	# Route the method calls for each class
	# get prefix of method ("robot.move_right" → "robot")
	var dot := method.find(".")
	if dot == -1:
		return {"error": "Unknown game API: " + method}
	var prefix := method.substr(0, dot)
	
	match prefix:
		"robot":
			return await _dispatch_robot(method, args)
		"array":
			return await _dispatch_array(method, args)
		"tower":
			return await _dispatch_tower(method, args)
		"board":
			return await _dispatch_board(method, args)
		_:
			return {"error": "Unknown game API: " + method}
		
func _dispatch_robot(method: String, args: Array) -> Dictionary:
	if method == "robot.sneak":
		if SceneManager.selected_level != 10:
			return _err_func_not_available(method)
		if not _sneak_configured or _sneak_awake.is_empty():
			return {"error": "robot.sneak is not available until the boss schedule is ready."}
		if args.size() != 2:
			return _err_arg_count(2, args.size())
		if not (args[0] is int or args[0] is float) or not (args[1] is int or args[1] is float):
			return {"error": "start and length must be integers"}
		if (args[0] is float and args[0] != floor(args[0])) or (args[1] is float and args[1] != floor(args[1])):
			return {"error": "start and length must be integers"}

		var sneak_start: int = int(args[0])
		var sneak_length: int = int(args[1])
		if sneak_start < 0:
			return {"error": "start must be at least 0"}
		if sneak_length <= 0:
			return {"error": "length must be at least 1"}
		if sneak_start + sneak_length > _sneak_awake.size():
			return {
				"error": "sneak window is out of range: start + length must be at most %d" % _sneak_awake.size()
			}
		if _sneak_attempted_this_run:
			return {"error": "robot.sneak can only be called once per run."}

		# This is a real, in-range attempt. It consumes the run's single attempt.
		_sneak_attempted_this_run = true
		for offset in range(sneak_length):
			var timestep := sneak_start + offset
			if _sneak_awake[timestep]:
				return {
					"value": false,
					"sneak_outcome": "awake",
					"sneak_start": sneak_start,
					"sneak_length": sneak_length,
					"required_length": _sneak_best_length,
					"awake_timestep": timestep,
					"message": "The mushroom woke at timestep %d and caught the robot!" % timestep,
				}

		if sneak_length == _sneak_best_length and sneak_start == _sneak_best_start:
			return {
				"value": true,
				"sneak_outcome": "success",
				"sneak_start": sneak_start,
				"sneak_length": sneak_length,
				"required_length": _sneak_best_length,
			}

		return {
			"value": false,
			"sneak_outcome": "too_short",
			"sneak_start": sneak_start,
			"sneak_length": sneak_length,
			"required_length": _sneak_best_length,
			"message": "Too short! The robot did not reach the exit before the mushroom woke up.",
		}

	# The boss level uses the dedicated one-shot sneak action only.
	if SceneManager.selected_level == 10:
		return _err_func_not_available(method)

	if body == null:
		return {"error": "Robot API is not available in the current level."}

	if SceneManager.selected_level == 8 and (method == "robot.target_reached" or method == "robot.target_position"):
		return _err_func_not_available(method)
	
	if method == "robot.target_reached" and args.is_empty():
		var expected_num_of_param = 0
		if args.size() != expected_num_of_param:
			return _err_arg_count(expected_num_of_param, args.size())
			
		return {"value": body.get_cell() == target_body.get_cell()}

	if method == "robot.position":
		var expected_num_of_param = 0
		if args.size() != expected_num_of_param:
			return _err_arg_count(expected_num_of_param, args.size())
			
		var cell := body.get_cell()
		return {"value": [cell.x, cell.y]}
		
	if method == "robot.target_position":
		var expected_num_of_param = 0
		if args.size() != expected_num_of_param:
			return _err_arg_count(expected_num_of_param, args.size())
		
		var cell := target_body.get_cell()
		return {"value": [cell.x, cell.y]}
		
	if method == "robot.can_move":
		var expected_num_of_param = 1
		if args.size() != expected_num_of_param:
			return _err_arg_count(expected_num_of_param, args.size())
			
		if not args[0] is String or not DIRECTIONS.has(args[0]):
			return {"error": "can_move expects up, down, left, or right"}
		return {"value": body.can_move(DIRECTIONS[args[0]])}
	
	
	## terminating functions:
	## calling these functions may complete/fail the level

	if method == "robot.rescue":
		var cur_level: int = SceneManager.selected_level
		if cur_level == 7 or cur_level == 10 or cur_level >= 11:
			return _err_func_not_available(method)
			
		var expected_num_of_param = 0
		if args.size() != expected_num_of_param:
			return _err_arg_count(expected_num_of_param, args.size())

		if cur_level == 8:
			for target in _target_bodies:
				if body.get_cell() == target.get_cell():
					body.rescue()
					return {"value": true, "rescued": true}
			return {"value": false, "rescued": false}

		if body.get_cell() != target_body.get_cell():
			return {"value": false, "rescued": false}
		body.rescue()
		return {"value": true, "rescued": true}

	if method == "robot.collect":
		# changed this to suit for multiple collection in target_bodies
		if SceneManager.selected_level != 7:
			# This function CAN ONLY be used in level 7, multiple collection level
			return _err_func_not_available(method)

		var expected_num_of_param = 0
		if args.size() != expected_num_of_param:
			return _err_arg_count(expected_num_of_param, args.size())
			
		assert (_target_bodies.size() == _target_bodies_collected.size())
		
		for i in range(_target_bodies.size()):
			var t = _target_bodies[i]
			
			if body.get_cell() == t.get_cell() and not _target_bodies_collected[i]:
				# if MC is standing on 1 of the Target Bodies,
				# and that target is NOT collected YET
				_target_bodies_collected[i] = true		# record
				_target_bodies[i].visible = false		# hide the target body after collection
				body.collect()
				return {
					"value": true, 
					"collected": true, 
					"all_collected": not _target_bodies_collected.has(false)
				}
		
		return {
			"value": false, 
			"collected": false, 
			"all_collected": not _target_bodies_collected.has(false)
		}

	if method == "robot.submit":
		# 1. 先检查当前关卡是否允许使用 robot.submit
		if not SceneManager.selected_level in [11, 12, 13, 14]:
			return _err_func_not_available(method)
			
		# 2. 检查玩家传入的参数数量是否与预期答案的长度一致
		if args.size() != answer.size():
			return _err_arg_count(answer.size(), args.size())
			
		# 3. 参数校验通过，执行判定逻辑
		var answer_is_correct: bool = _check_answer(args)
		if requires_manual_sort():
			# A sorted copy alone cannot complete a board that hasn't been sorted.
			if array_access_used == 0 or array_swap_used == 0:
				return {"error": "Read array[i] and sort the board with array.swap(i, j) before submitting."}
			answer_is_correct = answer_is_correct and _deep_equal(answer[0], ARRAY_VALUES_REFERENCE)
		return {"value": answer_is_correct}
		
	# this function is for level 15, player call this multiple times to break multiple walls
	if method == "robot.breakthrough":
		if not SceneManager.selected_level in [15, ]:
			return _err_func_not_available(method)
			
		var expected_num_of_param = 2
		if args.size() != expected_num_of_param:
			return _err_arg_count(args.size(), expected_num_of_param)
			
		# 1. 参数类型校验（JSON 传来的是 float）
		if not (args[0] is int or args[0] is float) or not (args[1] is int or args[1] is float):
			return {"error": "attack indices must be numbers"}
		if (args[0] is float and args[0] != floor(args[0])) or (args[1] is float and args[1] != floor(args[1])):
			return {"error": "attack indices must be integers"}
			
		var start_idx: int = int(args[0])
		var end_idx: int = int(args[1])
		
		# 2. 越界与区间合法性检查
		if start_idx < 0 or end_idx >= ARRAY_VALUES_REFERENCE.size() or start_idx > end_idx:
			return {"error": "Invalid attack range [%d, %d]" % [start_idx, end_idx]}
			
		# 3. 计算墙的高度并确认玩家有没有跨墙攻击, (start, end) range should stay inside ONLY 1 Wall
		# 因为 answer 存了每面墙的最小和，所以 answer 的长度就是墙的数量
		assert(ARRAY_VALUES_REFERENCE.size() % answer.size() == 0)
		var wall_height: int = ARRAY_VALUES_REFERENCE.size() / answer.size()
		var start_wall: int = start_idx / wall_height
		var end_wall: int = end_idx / wall_height
		
		if start_wall != end_wall:
			return {"error": "Attack cannot cross multiple walls!"}
			
		var wall_idx: int = start_wall
		
		# 4. 检查这面墙是否已经被打破
		if wall_idx >= _wall_broken.size() or _wall_broken[wall_idx]:
			return {"error": "This wall is already broken!"}
			
		# 5. 计算玩家攻击区间的实际和
		var current_sum: int = 0
		for i in range(start_idx, end_idx + 1):
			current_sum += ARRAY_VALUES_REFERENCE[i]
			
		# 6. 判定是否击中弱点
		if current_sum == answer[wall_idx]:
			_wall_broken[wall_idx] = true
			return {
				"value": true,		# indicate breaking wall is Success
				"wall_broken": wall_idx,
				"all_broken": not _wall_broken.has(false)
			}
		else:
			return {
				"value": false,		# indicate losing
				"error": "Weak point missed! Your sum is %d" % current_sum
			}
			
	#=====================================================
	# Section Below is for robot.move_xxxx()
	var direction_name := method.trim_prefix("robot.move_")
	
	if not method.begins_with("robot.move_") or not DIRECTIONS.has(direction_name):
		return {"error": "Unknown game API: " + method}
	
	var expected_num_of_param = 1
	if args.size() != expected_num_of_param:
		return _err_arg_count(args.size(), expected_num_of_param)

	if not (args[0] is int or args[0] is float):
		return {"error": "steps must be an integer"}
	
	var count := float(args[0])
	
	if not is_finite(count) or count != floor(count) or count < 0 or count > 100:
		return {"error": "steps must be an integer between 0 and 100"}
		
	
	var ticket := _generation
	
	for index in range(int(count)):
		if ticket != _generation:
			return {"error": "Execution cancelled"}
	
		if steps_used >= max_movement_steps:
			return {"error": "Movement limit exceeded ({0} steps per run)".format([max_movement_steps])}
	
		steps_used += 1
	
		var moved := await body.tile_movement(Vector2(DIRECTIONS[direction_name]))
	
		if ticket != _generation:
			return {"error": "Execution cancelled"}
	
		if not moved:
			return {"value": false}

	return {"value": true}
	
	return {"error": "Unknown robot API: " + method}


func _dispatch_array(method: String, args: Array) -> Dictionary:
	#=====================================================
	#section for "array"
	
	if method == "array.__getitem__":
		var expected_num_of_param = 1
		if args.size() != expected_num_of_param:
			return _err_arg_count(args.size(), expected_num_of_param)
			
		# 1. check if index is int OR float,
		# since Json Parsing will parse Interger Index to be float
		if not (args[0] is int or args[0] is float):
			return {"error": "index of array can only be int!"}
			
		# 2. check if index is a whole number, (can it be turned into INT safely???)
		if args[0] is float and args[0] != floor(args[0]):
			return {"error": "index of array can only be an integer!"}
		
		if array_access_used >= max_array_access:
			return {"error": "Max array Access Exceeded, make ur code more Efficient!"}
		
		# 3. covert to index to INT
		array_access_used += 1
		var index: int = int(args[0])
		
		array_get_item.emit(args[0])
		return {"value": true}
	
	if method == "array.__setitem__":
		if requires_manual_sort():
			return {"error": "Use array.swap(i, j) to change the array."}
		var expected_num_of_param = 2
		if args.size() != expected_num_of_param:
			return _err_arg_count(args.size(), expected_num_of_param)
			
		# 1. check if index is int OR float,
		# since Json Parsing will parse Interger Index to be float
		if not (args[0] is int or args[0] is float):
			return {"error": "index of array can only be int!"}
			
		# 2. check if index is a whole number, (can it be turned into INT safely???)
		if args[0] is float and args[0] != floor(args[0]):
			return {"error": "index of array can only be an integer!"}
			
		if array_access_used >= max_array_access:
			return {"error": "Max array Access Exceeded, make ur code more Efficient!"}
			
		# the validation checking is finished
		# we actually do things now
		
		# 3. covert to index to INT
		array_access_used += 1
		var index: int = int(args[0])
		var value = args[1]			# this stores the value to be SET into the array
		
		array_set_item.emit(index, value)
		return {"value": true}
		
	if method == "array.swap":
		var expected_num_of_param = 2
		if args.size() != expected_num_of_param:
			return _err_arg_count(args.size(), expected_num_of_param)

		for index in args:
			if not (index is int or index is float) or index != floor(index):
				return {"error": "Swap indices must be integers."}
			if index < -ARRAY_VALUES_REFERENCE.size() or index >= ARRAY_VALUES_REFERENCE.size():
				return {"error": "Swap index out of range."}

		if array_swap_used >= max_array_swap:
			return {"error": "Max array SWAP Exceeded, make ur code more Efficient!"}
		
		var idx1 = int(args[0])
		var idx2 = int(args[1])
		
		# 发出信号，让关卡去更新数据并播放动画
		array_swap_used += 1
		array_swap_item.emit(idx1, idx2)
		return {"value": true}
		
	return {"error": "Unknown robot API: " + method}

func _dispatch_tower(method: String, args: Array) -> Dictionary:
	if hanoi_scene == null:
		return {"error": "Tower API is not available in the current level."}
	
	if method == "tower.move":
		if args.size() != 2:
			return _err_arg_count(2, args.size())
		if not (args[0] is int or args[0] is float) or not (args[1] is int or args[1] is float):
			return {"error": "Peg indices must be numbers"}
		if (args[0] is float and args[0] != floor(args[0])) or (args[1] is float and args[1] != floor(args[1])):
			return {"error": "Peg indices must be integers"}
		
		#const valid_peg_indices := [0, 1, 2]
		#if (not args[0] in valid_peg_indices or not args[0] in valid_peg_indices):
			#return {"error": "Peg indices must be 0, 1, or 2"}
		
		var ticket := _generation
		var result: Dictionary = await hanoi_scene.move_disk(int(args[0]), int(args[1]))
		
		if ticket != _generation:
			return {"error": "Execution cancelled"}
		return result
	
	return {"error": "Unknown tower API: " + method}

func _dispatch_board(method: String, args: Array) -> Dictionary:
	if board_scene == null:
		return {"error": "Board API not available."}
		
	if method == "board.place":
		if args.size() != 2: return {"error": "place expects 2 arguments"}
		return await board_scene.board_place(int(args[0]), int(args[1]))
		
	elif method == "board.revert":
		if not args.is_empty(): return {"error": "revert expects no arguments"}
		return await board_scene.board_revert()
		
	elif method == "board.has_conflict":
		if not args.is_empty(): return {"error": "has_conflict expects no arguments"}
		return {"value": board_scene.board_has_conflict()}
		
	elif method == "board.submit":
		if not args.is_empty(): return {"error": "submit expects no arguments"}
		return board_scene.board_submit()
		
	return {"error": "Unknown board API: " + method}


#=====================================================
# Section for "robot.submit" — answer checking

# Deep-compare `expected` (the authoritative Godot-side answer) with
# `actual` (the user's answer, arriving through JSON where every number
# has been turned into a float).
func _deep_equal(expected, actual) -> bool:
	var e_type := typeof(expected)
	var a_type := typeof(actual)

	# Both arrays → element-wise recursive comparison (handles 2D arrays,
	# and arrays containing mixed scalar/array elements).
	if e_type == TYPE_ARRAY and a_type == TYPE_ARRAY:
		if expected.size() != actual.size():
			return false
		for i in range(expected.size()):
			if not _deep_equal(expected[i], actual[i]):
				return false
		return true

	# One is an array, the other isn't → not equal.
	if e_type == TYPE_ARRAY or a_type == TYPE_ARRAY:
		return false

	# Bools must match bools exactly.
	# We must NOT let `true == 1` slip through (GDScript's == coerces),
	# so this branch is handled explicitly before the numeric one.
	if e_type == TYPE_BOOL or a_type == TYPE_BOOL:
		return e_type == TYPE_BOOL and a_type == TYPE_BOOL and expected == actual

	# Numbers: compare numerically so an int in `answer` (e.g. 5) still
	# matches a float coming out of JSON (5.0).
	var e_is_num := e_type == TYPE_INT or e_type == TYPE_FLOAT
	var a_is_num := a_type == TYPE_INT or a_type == TYPE_FLOAT
	if e_is_num and a_is_num:
		return float(expected) == float(actual)

	# Mixed number / non-number → not equal.
	if e_is_num != a_is_num:
		return false

	# Fallback for strings / other value types.
	return expected == actual

# Takes the user-submitted answer as `args` (a flat array whose items can be
# bool / int / float / Array / nested Array) and compares it with `answer`.
# Returns true iff the two match structurally and by value.
func _check_answer(user_args: Array) -> bool:
	return _deep_equal(answer, user_args)


# ==================================================
# Helper Functions for Standardized Error Returns

## 返回：函数在当前关卡不可用的错误
func _err_func_not_available(method_name: String) -> Dictionary:
	return {"error": "%s NOT available in this Level" % method_name}

## 返回：参数数量不匹配的错误
## expected 可以是单个整数 (如 2)，也可以是一个数组 (如 [0, 1] 表示允许 0 个或 1 个参数)
func _err_arg_count(expected: Variant, received: int) -> Dictionary:
	var expected_arr: Array = []
	
	# 兼容传入单个 int 的情况
	if expected is int:
		expected_arr.append(expected)
	elif expected is Array:
		expected_arr = expected
	else:
		return {"error": "Internal error: invalid expected args format"}
	
	# 拼接美观的错误提示字符串
	var expected_str := ""
	if expected_arr.size() == 1:
		expected_str = str(expected_arr[0])
	elif expected_arr.size() == 2:
		expected_str = "%s or %s" % [expected_arr[0], expected_arr[1]]
	else:
		for i in range(expected_arr.size() - 1):
			expected_str += str(expected_arr[i]) + ", "
		expected_str += "or " + str(expected_arr[-1])
		
	# 单复数处理（如果是要求 1 个，用 argument，否则用 arguments）
	var word := "argument" if expected_arr.size() == 1 and expected_arr[0] == 1 else "arguments"
	
	return {"error": "expected %s %s, received %d" % [expected_str, word, received]}
