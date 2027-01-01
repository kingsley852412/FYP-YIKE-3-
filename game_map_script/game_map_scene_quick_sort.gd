extends GameMapSceneSearchSort

## Wire-level calls player code may send in this level. The movement and status
## calls are inherited movement tools; _wait and array.__getitem__ are used
## automatically when player code reads array[i]. array.swap changes the board.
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
	"array.swap",
	"_wait",
	"array.__getitem__",
]

## One page per mission-useful function for quick sort.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "array[i]",
		"rpc": "array.__getitem__",
		"description": "Read the element at index i. The robot walks to that element and reveals it; one array read is counted.",
		"returns": "The number stored at index i.",
	},
	{
		"signature": "array.swap(i, j)",
		"rpc": "array.swap",
		"description": "Exchange the elements at indexes i and j on the game board. This is the only swap that changes the array used for grading.",
		"returns": "True when the swap is performed.",
	},
	{
		"signature": "robot.submit(array)",
		"rpc": "robot.submit",
		"description": "Submit the original array object after sorting it into ascending order with array.swap().",
		"returns": "True if the board is sorted and completes the level; otherwise False.",
	},
]

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	num_of_targets = 11
	super._ready()

func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)
	hints.clear()
	hints.append_array(
		[
			"Quick sort chooses a pivot, puts smaller values on its left and larger values on its right, then sorts both sides.",
			"Choose the last element as the pivot: pivot = array[high].",
			"Partition with an index i starting at low - 1. For each j from low to high - 1, if array[j] <= pivot: increase i and call array.swap(i, j).",
			"After the loop, call array.swap(i + 1, high) and return i + 1 as the pivot index.",
			"Recursively sort the two sides, then call robot.submit(array).",
		]
	)

func _generate_question_answer() -> void:
	# randomize random values in range (1, 100) inclusive
	# for array_values to be used by players
	
	array_values.clear()
	var pool: Array[int] = []
	pool.assign(range(1, 101))   # 1..100 inclusive
	pool.shuffle()
	array_values.assign(pool.slice(0, num_of_targets))
	# -----------------------------------------------
	# setting Answer
	# the correct answer is the sorted version of array_values
	var sorted_answer: Array = array_values.duplicate()
	sorted_answer.sort()
	robot_api.answer = [sorted_answer]
	
	# ==========================================
	# 动态计算 max_array_access 和 max_array_swap
	# ==========================================
	var n := float(num_of_targets)
	var log2_n := log(n) / log(2.0) # GDScript 的 log 默认是自然对数，需要转换为 log2
	
	# 1. 读取（比较）次数限制
	# 快排平均比较次数约为 1.4 * N * log2(N)。
	# 为了宽容一点，防止极端坏运气（比如选到不好的 Pivot），给到 2.5 倍系数 + 常数项
	robot_api.max_array_access = int(n * log2_n * 2.5) + 10
	
	# 2. 交换（swap）次数限制
	# 快排平均交换次数约为 0.35 * N * log2(N)。
	# 为了拦截冒泡排序（平均 N^2 / 4），给到 0.8 倍系数 + 常数项
	robot_api.max_array_swap = int(n * log2_n * 0.8) + 5
