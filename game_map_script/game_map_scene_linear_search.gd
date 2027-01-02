extends GameMapSceneSearchSort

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

## One page per mission-useful function for linear search.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "array[i]",
		"rpc": "array.__getitem__",
		"description": "Read the element at index i. The robot walks to that element and reveals it; one array read is counted. Start at index 0 and check values in order.",
		"returns": "The number stored at index i.",
	},
	{
		"signature": "robot.submit(index)",
		"rpc": "robot.submit",
		"description": "Submit the index of the value 1.",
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
			"Linear search checks every element from the start until it finds the value 1.",
			"Use `for i in range(len(array)):` to try every index in order.",
			"Read the value with array[i]. Reading an element moves the robot there.",
			"When array[i] == 1, call robot.submit(i).",
		]
	)

func _generate_question_answer() -> void:
	# randomize random values in range (1, 100) inclusive
	# for array_values to be used by players
	
	array_values.clear()
	var pool: Array[int] = []
	pool.assign(range(1, num_of_targets + 1))   # 1..num_of_targets inclusive
	pool.shuffle()
	array_values.assign(pool.slice(0, num_of_targets))
	# -----------------------------------------------
	# setting Answer
	# the correct answer is the array index of the "number_to_find"
	const number_to_find := 1
	
	var answer_index: int = array_values.find(number_to_find)
	
	robot_api.answer = [answer_index]
	
	robot_api.max_array_access = num_of_targets
