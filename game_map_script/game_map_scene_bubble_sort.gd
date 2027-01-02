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

## One page per mission-useful function for bubble sort.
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
			"Bubble sort compares neighbouring elements and swaps them when they are out of order.",
			"Use nested loops. In each pass, compare array[j] with array[j + 1].",
			"When array[j] > array[j + 1], call array.swap(j, j + 1).",
			"If a whole pass makes no swaps, the array is sorted and you can break early.",
			"After sorting, call robot.submit(array).",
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
	
	robot_api.max_array_access = 10000 		# No limit in practice
	robot_api.max_array_swap = 10000		# No limit in practice
