extends GameMapSceneSearchSort

const NUMBER_TO_FIND = 42

## Wire-level calls player code may send in this level. The movement and status
## calls are inherited movement tools; _wait and array.__getitem__ are used
## automatically when player code reads array[i].
const ALLOWED_CALLS: Array[String] = [
	"robot.can_move",
	"robot.move_down",
	"robot.move_left",
	"robot.move_right",
	"robot.move_up",
	"robot.position",
	"robot.target_position",
	"robot.target_reached",
	"robot.submit",
	"_wait",
	"array.__getitem__",
]

## One page per mission-useful function for binary search.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "array[i]",
		"rpc": "array.__getitem__",
		"description": "Read the element at index i. The robot walks to that element and reveals it; every read is counted, so inspect the middle of the current range.",
		"returns": "The number stored at index i.",
	},
	{
		"signature": "robot.submit(index)",
		"rpc": "robot.submit",
		"description": "Submit the index of the value 42.",
		"returns": "True if the index is correct and completes the level; a wrong index fails.",
	},
]

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	num_of_targets = 33		# init this before calling super._ready()
	
	super._ready()

func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)
	hints.clear()
	hints.append_array(
		[
			"The array is sorted. Use binary search to find 42.",
			"Keep two indexes: low = 0 and high = len(array) - 1.",
			"While low <= high, check the middle: mid = (low + high) // 2 and guess = array[mid].",
			"If guess < target, set low = mid + 1. If guess > target, set high = mid - 1.",
			"When guess == target, return mid and call robot.submit(mid).",
		]
	)

func _generate_question_answer() -> void:
	array_values.clear()
	
	# 1. 生成一个 1 到 100 的数字池并打乱
	var pool: Array[int] = []
	pool.assign(range(1, 101))
	pool.shuffle()
	
	# 2. 从池中移除目标数字，避免随机生成的数字里出现重复的 42
	pool.erase(NUMBER_TO_FIND)
	
	# 3. 从池中取出 (num_of_targets - 1) 个不重复的数字
	array_values.assign(pool.slice(0, num_of_targets - 1))
	
	# 4. 把目标数字塞进去
	array_values.append(NUMBER_TO_FIND)
	
	# 5. 核心：sort the array（binary search的前提）
	array_values.sort()
	
	# -----------------------------------------------
	# 设置答案（目标数字所在的index）
	var answer_index: int = array_values.find(NUMBER_TO_FIND)
	robot_api.answer = [answer_index]
	
	robot_api.max_array_access = ceili(log(num_of_targets + 1) / log(2.0))
	# max number of Array Access Neeed for binary Search
	
