## The main gameplay screen.
##
## Owns the UI (code editor, buttons, hint label) and hosts a single
## [GameMapScene] inside [member panel].
## All player interaction with the level flows through this script:
## button presses are wired to [GameMapScene] methods here.
##
## Responsibilities:
## [br]- Instantiate the level scene and embed it in [member panel].
## [br]- Pass [member hint_label] to the level (gameMapScene) via [method GameMapScene.setup].
## [br]- Wire Submit / Reset / Hint buttons to the level's methods.
## [br]- Lock the Submit and Reset buttons while code is executing.
extends Control

## title label of this level
@onready var title_label: Label = %TitleLabel

## Runs the player's code. Disabled during execution to prevent double-submit.
@onready var submit_button: Button = %SubmitButton

## Resets the level to its starting state. Disabled during execution.
@onready var reset_button: Button = %ResetButton

## reset code entry box's content to default text
@onready var reset_code_button: Button = %ResetCodeButton


## Shows the next hint in the level's hint list.
@onready var hint_button: Button = %HintButton
@onready var stop_button: Button = %StopButton
@onready var output_text: TextEdit = %OutputText

@onready var exit_button: Button = %ExitButton
@onready var speed_button: Button = %SpeedButton

# these button are for Toggling Visibility of the Windows
@onready var toggle_code_button: Button = %ToggleCodeButton
@onready var toggle_hint_button: Button = %ToggleHintButton
@onready var toggle_output_button: Button = %ToggleOutputButton
@onready var toggle_all_button: Button = %ToggleAllButton

## The embedded level instance. Created in [method _ready]; do not access before then.
@onready var game_map_scene: GameMapScene

## The player's code input box.
@onready var code_text_edit: CodeEdit = %CodeTextEdit

## Placeholder container that reserves screen space for the level scene.
## The level is added as its child, so the Panel's layout determines where the level appears.
@onready var panel: Panel = %Panel
const MAP_PANEL_PADDING := 20.0
@onready var hint_scroll: ScrollContainer = %HintScroll
var _board_bounds: Rect2
var _board_width: float

## Displays hints and code-error / status messages.
## Passed to the level via [method GameMapScene.setup].
@onready var hint_label: Label = %HintLabel

@onready var confirm_modal: ConfirmationModal = %ConfirmationModal
@onready var retry_modal: RetryModal = %RetryModal

@onready var code_window: Control = %CodeWindow
@onready var hint_window: Control = %HintWindow
@onready var output_window: Control = %OutputWindow
@onready var mission_drawer = %MissionDrawer
@onready var api_guide_drawer = %ApiGuideDrawer

## Displays clouds transition while pressing the Reset button.
@onready var cloud_transition: Control = %CloudTransition
@onready var cloud_mover: Control = %CloudMover

var reset_clouds: Array[TextureRect] = []

## Load three Cloud images
const CLOUD_TEXTURES := [
	preload("res://asset/Cloud1.png"),
	preload("res://asset/Cloud2.png"),
	preload("res://asset/Cloud3.png"),
]

## Use AtlasTexture to crop out most of the transparent space of clouds.
const CLOUD_REGIONS := [
	Rect2(0, 240, 1920, 560),   # Cloud1
	Rect2(80, 20, 1840, 860),   # Cloud2
	Rect2(0, 260, 1660, 520),   # Cloud3
]

const CLOUD_ROWS: int = 6
const CLOUD_COLUMNS: int = 5

# The size of each Cloud, relative to the Map.

const CLOUD_HEIGHT_RATIO: float = 0.36

# The distance between clouds.
# The distance is smaller than the size of the cloud, so they will have a small amount of overlap.
const CLOUD_HORIZONTAL_STEP: float = 0.24
const CLOUD_VERTICAL_STEP: float = 0.16

const CLOUD_MOVE_TIME: float = 0.7
const CLOUD_COVER_HOLD_TIME: float = 0.12

# ==========================================
# Settings of 'moving GameMapScene with Keys'
# ==========================================
const PAN_SPEED := 600.0      # WASD 移动速度（像素/秒）
const ZOOM_SPEED := 1.5       # Q/E 缩放速度（倍率/秒）
const MIN_ZOOM := 0.5
const MAX_ZOOM := 2.0

var initial_map_position := Vector2.ZERO
var initial_map_scale := Vector2.ONE
var is_resetting_camera := false  # while using 'reset' key to reset scaling/positon, dont let other interrupt
var is_submitting := false


# time to wait after level completion, for showing Animation
const LEVEL_COMPLETED_WAIT_TIME: float = 1
const LEVEL_FAILED_WAIT_TIME: float = 1

## To prevent players from pressing Reset repeatedly.
var reset_transition_running: bool = false

const Catalog = preload("res://level_catalog.gd")
var level_number: int
var _result_id := 0

## default text in code entry box for each level
const DEFAULT_CODE_TEXT: Dictionary = {
	1: """# TODO: reach the target, then rescue it.
robot.move_right()
robot.move_down()
robot.move_left()
robot.move_up()
robot.rescue()
""",

	2: """# TODO: adjust the movement so the robot reaches the target.
a = 4
print("a is now " + str(a))

a = a + 3
print("a is now " + str(a))

robot.move_right(a)
robot.move_down(2)
robot.move_left(1)
robot.move_up(1)
robot.rescue()
""",

	3: """# TODO: fix the code.
robot.move_left(2)

if not robot.target_reached():
	print("im NOT standing on target")
    robot.rescue()
else:
	print("im standing on target")
    robot.move_up()
""",

	4: """# TODO: explore the room, Search Every Grid, and rescue Rescue Target.
robot.move_right(2)
robot.move_down(3)

if robot.target_reached():
    robot.rescue()
""",

	5: """# TODO: reach the target using the minimum number of moves.
goal = robot.target_position
print("target position is " + str(goal))

while goal[0] < robot.position[0]:
    robot.move_left()
while goal[0] > robot.position[0]:
    robot.move_right()

robot.rescue()
""",

	6: """# TODO: use robot.goto() to reach the pressure plate and open the tunnel.
# Then goto the power pillar and call robot.charge().
""",

	7: """for c in cords:
    # TODO: move to c and collect the target.
    pass
""",

	8: """# TODO: find the nearest charging pillar, reach it and connect to it.
""",

	9: """# TODO: pay the POWER FEE using the fewest Charge Tokens.
remaining = target
for coin in coins:
    # use the largest coin that still fits, then continue with the next value
    print("coin =", coin)
""",

	10: """# TODO: find the longest asleep run and call robot.sneak(start, length) once.
best_start = 0
best_length = 0

robot.sneak(best_start, best_length)
""",

	11: """print(array)    # find "1" in this list of numbers
for i in range(len(array)):
    # TODO: check array[i] and submit the correct index.
    robot.submit(i)    # submit index of "1" in the Array
""",

	12: """# TODO: write bubble sort, then submit the sorted array.
print(array)    # sort this list of numbers
robot.submit(array)    # submit the array after sorting
""",

	13: """# TODO: write binary_search(target) and submit the answer index.
print(array)    # find "1" in this list of numbers

index = None
robot.submit(index)    # submit index of "42" in the Array
""",

	14: """def hanoi(n, source, target, auxiliary):
    print('moving top ' + str(n) + ' disks from tower ' + str(source) + ' to tower ' + str(target))
    if n == 0:
        return
    # TODO: write recursion!

tower.move(0, 1)
""",

	15: """# TODO: write quick sort, then submit the sorted array.
print(array)    # sort this list of numbers
robot.submit(array)    # submit the array after sorting
""",

	16: """num_of_walls = 4
wall_height = len(array) // num_of_walls

# TODO: break all four walls with robot.breakthrough(start, end).
""",

	17: """# TODO: solve the board row by row with backtracking.
board.place(0, 1)
board.revert()
board.submit
""",

	18: """# TODO: merge all power cells with the minimum total power spent.
# power_heap.pop() removes the smallest power.
# power_heap.push(value) adds a new power.
# robot.merge(a, b) returns the new power after animating the merge.
while len(power_heap) > 1:
    # replace this with the min-heap merging process
    break
""",

	19: """# TODO: Simulate Spread of Fire with q, one minute at a time.
# grid values: 0 = wall, 1 = safe, 2 = hazard source.
# Submit the number of minutes, or -1 if some safe cell cannot be reached.

print(grid)

print('length of queue =', len(q))
q.enqueue((1, 2))
q.enqueue((3, 4))
print('length of queue =', len(q))
print(q.dequeue())
print(q.dequeue())
print('length of queue =', len(q))

answer = None
robot.submit(answer)

""",

	20: """# MEDIUM FINAL — MAZE EXPLORATION
# The robot can only observe its current cell
# and the four neighbouring cells.
#
# Objective:
# 1. Explore the unknown maze.
# 2. Collect every Data Fragment.
# 3. Return to the starting cell after the exit unlocks.

visited = set()


def explore():
    position = robot.position

    # TODO:
    # Add position to visited.
    # Scan nearby cells.
    # Explore every unvisited walkable neighbour.
    # Backtrack after exploring each branch.


explore()
""",

	21: """# HARD 01 — TURN-BASED ENEMY

# Every successful Robot move gives the enemy one turn.
# Collect 3 Power Chips before touching the enemy.
# The enemy follows the shortest path using BFS.

state = robot.get_state()

print("Robot:", state["position"])
print("Enemy:", state["enemy_position"])
print("Power:", state["power"], "/", state["power_required"])

# TODO:
# 1. Find a route to the Power Chips.
# 2. Recalculate after every enemy move.
# 3. Avoid the enemy until can_defeat_enemy is True.
# 4. Move onto the enemy's cell to defeat it.
""",

	22: """# Compute the k-nearest-neighbour vote for each unlabelled query.
k = 3
for query_index, query in enumerate(queries):
    prediction = None
    
    # write your Code here!

    print("Query", query_index, "votes", votes, "->", prediction)
    robot.classify(query_index, prediction)
""",

	23: """# TODO: classify all 10 queries with Naive Bayes.
for query_index in range(10):
    query = queries[query_index]
    # TODO: choose the most likely colour
    pass
""",
}

## Full working answer code, shown only when SceneManager.debug_mode is on.
## Levels 20 and 21 are intentionally left to their own starter code.
const DEBUG_CODE_TEXT: Dictionary = {
	1: """robot.move_down(4)
robot.move_right(5)
robot.rescue()
""",

	2: """a = 2 + 2
b = 4 - 1
print("a is", a)
print("b is", b)
robot.move_right(a)
robot.move_down(b)
robot.rescue()
""",

	3: """robot.move_right(4)

if robot.target_reached():
	print("im standing on target")
    robot.rescue()
else:
	print("im NOT standing on target")
""",

	4: """goal = robot.target_position

while robot.position[1] < 3:
    robot.move_down()
while robot.position[0] < goal[0]:
    robot.move_right()

while robot.position[1] > goal[1]:
    robot.move_up()
while robot.position[1] < goal[1]:
    robot.move_down()

if robot.target_reached():
    robot.rescue()
""",

	5: """goal = robot.target_position
while robot.position[0] < goal[0]:
    robot.move_right()
while robot.position[0] > goal[0]:
    robot.move_left()
while robot.position[1] < goal[1]:
    robot.move_down()
while robot.position[1] > goal[1]:
    robot.move_up()
if robot.target_reached():
    robot.rescue()
""",

	6: """robot.goto([1, 4])
robot.goto([1, 3])
robot.goto([7, 3])
robot.goto([7, 4])
robot.charge()
""",

	7: """for c in cords:
    robot.goto(c)
    robot.collect()
""",

	8: """here = robot.position
best = pillars[0]
best_dist = abs(best[0] - here[0]) + abs(best[1] - here[1])
for pillar in pillars:
    dist = abs(pillar[0] - here[0]) + abs(pillar[1] - here[1])
    if dist < best_dist:
        best_dist = dist
        best = pillar
robot.goto(best)
robot.rescue()
""",

	9: """remaining = target
for coin in coins:
    while remaining >= coin:
        robot.insert_coin(coin)
        remaining -= coin
""",

	10: """best_start = 0
best_length = 0
run_start = 0
run_length = 0
for i in range(len(awake)):
    if not awake[i]:
        if run_length == 0:
            run_start = i
        run_length += 1
        if run_length > best_length:
            best_length = run_length
            best_start = run_start
    else:
        run_length = 0
robot.sneak(best_start, best_length)
""",

	11: """for i in range(len(array)):
    if array[i] == 1:
        robot.submit(i)
        break
""",

	12: """def bubble_sort(array):
    n = len(array)
    for i in range(n):
        swapped = False
        for j in range(0, n - i - 1):
            if array[j] > array[j + 1]:
                array.swap(j, j + 1)
                swapped = True
        if not swapped:
            break
    return array

bubble_sort(array)
robot.submit(array)
""",

	13: """def binary_search(target):
    low = 0
    high = len(array) - 1

    while low <= high:
        mid = (low + high) // 2
        guess = array[mid]

        if guess == target:
            return mid
        elif guess < target:
            low = mid + 1
        else:
            high = mid - 1

robot.submit(binary_search(42))
""",

	14: """def hanoi(n, source, target, auxiliary):
    if n == 0:
        return
    hanoi(n - 1, source, auxiliary, target)
    tower.move(source, target)
    hanoi(n - 1, auxiliary, target, source)

hanoi(num_disks, 0, 2, 1)
""",

	15: """def quick_sort(array, low=0, high=None):
    if high is None:
        high = len(array) - 1

    if low < high:
        pi = partition(array, low, high)
        quick_sort(array, low, pi - 1)
        quick_sort(array, pi + 1, high)

def partition(array, low, high):
    pivot = array[high]
    i = low - 1

    for j in range(low, high):
        if array[j] <= pivot:
            i += 1
            array.swap(i, j)

    array.swap(i + 1, high)
    return i + 1

quick_sort(array)
robot.submit(array)
""",

	16: """# Break the Walls!
num_of_walls = 4
wall_height = len(array) // num_of_walls

for w in range(num_of_walls):
    wall_start = w * wall_height
    wall_end = wall_start + wall_height - 1

    min_sum = 99999999
    current_sum = 0
    current_start = wall_start
    best_start = wall_start
    best_end = wall_start

    for i in range(wall_start, wall_end + 1):
        current_sum += array[i]

        if current_sum < min_sum:
            min_sum = current_sum
            best_start = current_start
            best_end = i

        if current_sum > 0:
            current_sum = 0
            current_start = i + 1

    print(f"Wall {w}: Weak point from index {best_start} to {best_end}, Sum: {min_sum}")
    robot.breakthrough(best_start, best_end)
""",

	17: """def solve(row):
    if row == N:
        board.submit()
        return

    for col in range(N):
        board.place(row, col)
        if not board.has_conflict():
            solve(row + 1)
        board.revert()

solve(0)
""",

	18: """while len(power_heap) > 1:
    a = power_heap.pop()
    b = power_heap.pop()
    power_heap.push(robot.merge(a, b))
""",

	19: """rows = len(grid)
cols = len(grid[0])
safe = 0
answer = 0

for row in range(rows):
    for col in range(cols):
        if grid[row][col] == 2:
            q.enqueue((row, col, 0))
        elif grid[row][col] == 1:
            safe += 1

while len(q) > 0:
    row, col, minute = q.dequeue()
    for dr, dc in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        nr = row + dr
        nc = col + dc
        if 0 <= nr < rows and 0 <= nc < cols and grid[nr][nc] == 1:
            grid[nr][nc] = 2
            safe -= 1
            answer = max(answer, minute + 1)
            q.enqueue((nr, nc, minute + 1))

if safe > 0:
    answer = -1
robot.submit(answer)
""",

	22: """# Compute the k-nearest-neighbour vote for each unlabelled query.
k = 3
for query_index, query in enumerate(queries):
    ranked = sorted(
        samples,
        key=lambda sample: (
            l2_distance(sample, query), sample["label"], sample["x"], sample["y"],
        ),
    )
    votes = [0, 0]
    for sample in ranked[:k]:
        votes[sample["label"]] += 1
    prediction = 0 if votes[0] > votes[1] else 1
    print("Query", query_index, "votes", votes, "->", prediction)
    robot.classify(query_index, prediction)
""",

	23: """# Naive Bayes: P(colour) * P(shape | colour) * P(size | colour)
colours = ("red", "blue", "yellow")
shape_names = ("triangle", "square", "circle")
size_names = ("small", "large")

priors = {}
for colour in colours:
    priors[colour] = robot.prior_probability(colour)

shape_likelihoods = {}
for colour in colours:
    for shape_name in shape_names:
        shape_likelihoods[(colour, shape_name)] = robot.conditional_probability(
            colour, shape=shape_name
        )

size_likelihoods = {}
for colour in colours:
    for size_name in size_names:
        size_likelihoods[(colour, size_name)] = robot.conditional_probability(
            colour, size=size_name
        )

for query_index in range(10):
    query = queries[query_index]
    best_colour = colours[0]
    best_score = -1.0
    for colour in colours:
        score = priors[colour]
        score *= shape_likelihoods[(colour, query["shape"])]
        score *= size_likelihoods[(colour, query["size"])]
        print("Query", query_index, colour, "score", round(score, 6))
        if score > best_score:
            best_score = score
            best_colour = colour
    print("Query", query_index, "predict", best_colour)
    robot.classify(query_index, best_colour)
""",
}

## Mission briefing text shown in the Level-level MissionDrawer.
## `title` appears in the always-visible bar; `body` is BBCode for the drawer.
const MISSION_TEXT: Dictionary = {
	1: {
		"title": "First Rescue",
		"body": """[b]Objective[/b]
Move the robot onto the target, then call [code]robot.rescue()[/code].

[b]Movement commands[/b]
[code]robot.move_up()[/code]  [code]robot.move_down()[/code]
[code]robot.move_left()[/code]  [code]robot.move_right()[/code]

[b]Tip[/b]
You can pass a number of tiles, e.g. [code]robot.move_right(3)[/code].""",
	},
	2: {
		"title": "Variable Arithmetic",
		"body": """[b]Objective[/b]
Use variables and arithmetic to plan the movement, reach the target, and call [code]robot.rescue()[/code].

[b]Try this[/b]
Store a number in a variable, change it with [code]+ - * /[/code], then pass it to a move command such as [code]robot.move_right(a)[/code].

[b]Remember[/b]
The starter values do not reach the target yet. Change the numbers!""",
	},
	3: {
		"title": "Fix the Wrong Code",
		"body": """[b]Objective[/b]
Fix the starter code so the robot reaches the target and calls [code]robot.rescue()[/code].

[b]Check[/b]
[code]robot.target_reached()[/code] tells you whether the robot is on the target. Use it in your [code]if / else[/code].

[b]Tip[/b]
Use consistent indentation, and check that each branch does the right thing.""",
	},
	4: {
		"title": "Find the Target",
		"body": """[b]Objective[/b]
The target appears somewhere in the bottom-right 3x3 area (x = 4..6, y = 2..4) each reset. Use [code]robot.target_reached()[/code] to detect it, explore the room, then call [code]robot.rescue()[/code].

[b]Tip[/b]
Plan a path that checks the possible target cells. Moving onto the target is not enough — you must rescue it.""",
	},
	5: {
		"title": "Minimum Steps",
		"body": """[b]Objective[/b]
Reach the random target using the smallest possible number of moves, then call [code]robot.rescue()[/code].

[b]Useful properties[/b]
[code]robot.position[/code] and [code]robot.target_position[/code] both return an (x, y) pair.

[b]Step limit[/b]
Your step budget equals the Manhattan distance to the target. Each tile moved costs one step, so do not waste moves.""",
	},
	6: {
		"title": "Exploding Wall",
		"body": """[b]Objective[/b]
Reach the power pillar and call [code]robot.charge()[/code] to charge it. The tunnel is blocked at first.

[b]Try robot.goto[/b]
[code]robot.goto([x, y])[/code] walks to that tile and returns [code]True[/code] on arrival. It returns [code]False[/code] if the next step is blocked. [code]robot.target_position[/code] gives the power pillar's tile.

[b]Open the tunnel[/b]
The blue tile is a pressure plate at [code][1, 4][/code]. Stepping on it opens the tunnel. After it opens, continue to the power pillar and call [code]robot.charge()[/code] while standing on its tile. Charging is this level's version of rescuing.""",
	},
	7: {
		"title": "Multiple Collection",
		"body": """[b]Objective[/b]
Collect every target. [code]cords[/code] is a list of (x, y) target positions supplied to your code.

[b]Commands[/b]
[code]robot.goto(position)[/code] moves to that position.
[code]robot.collect()[/code] collects the target under the robot.

Use a loop over [code]cords[/code]. The level completes automatically after the last target is collected.""",
	},
	8: {
		"title": "Nearest Charging Pillar",
		"body": """[b]Objective[/b]
The robot's battery is low. Find the closest charging pillar, reach it, then call [code]robot.rescue()[/code].

[b]You receive[/b]
[code]pillars[/code] — a list of (x, y) positions for every pillar.

[b]Manhattan distance[/b]
distance = [code]abs(x - px) + abs(y - py)[/code]. Find the pillar with the smallest distance.

[b]Movement[/b]
You have exactly enough steps to reach the closest pillar. [code]robot.move_*[/code] and [code]robot.goto[/code] both use this budget. Tied closest pillars are all allowed.

[code]robot.target_position[/code] and [code]robot.target_reached()[/code] are not available in this level.""",
	},
	9: {
		"title": "Power for a Price",
		"body": """[b]Objective[/b]
The rescue robot found an emergency charging terminal. Its last power cell will be released only after the POWER FEE is paid exactly in Charge Tokens. Pay with the fewest tokens possible.

[b]You receive[/b]
[code]target[/code] — the POWER FEE, a whole number from 10 to 99.
[code]coins[/code] — the accepted Charge Token values, largest first: 10, 5, 2 and 1.

[b]Paying[/b]
Call [code]robot.insert_coin(value)[/code] for each token you want to insert. A token larger than the amount still due is rejected and changes nothing. A valid token returns True; a rejected one returns False.

[b]To win[/b]
Pay exactly the POWER FEE with the minimum number of Charge Tokens. Paying the exact amount with too many tokens fails.""",
	},
	10: {
		"title": "The Sleeping Mushroom",
		"body": """[b]Objective[/b]
The giant mushroom is blocking the path. Cross from START to EXIT while it sleeps.

[b]You receive[/b]
[code]awake[/code] — a normal list of 30 booleans. At timestep i, the mushroom is awake when [code]awake[lb]i[rb][/code] is True and asleep when it is False.

[b]What to do[/b]
Find the single longest consecutive run of asleep timesteps, then call [code]robot.sneak(start, length)[/code] once. The window covers start through start + length - 1.

[b]Careful[/b]
The window must be entirely asleep. Touching an awake timestep loses. A safe but shorter window is too short to reach the exit and also loses. You only get one sneak attempt per run.""",
	},
	11: {
		"title": "Linear Search",
		"body": """[b]Objective[/b]
[code]array[/code] contains 33 numbers. Find the index of the value 1, then call [code]robot.submit(index)[/code].

[b]How the array works[/b]
Reading an element with [code]array[lb]i[rb][/code] makes the robot walk there and reveal it. Use a loop to check the elements from the beginning.

[b]Limit[/b]
You may read at most 33 elements.""",
	},
	12: {
		"title": "Bubble Sort",
		"body": """[b]Objective[/b]
Sort [code]array[/code] into ascending order with bubble sort, then call [code]robot.submit(array)[/code].

[b]How it works[/b]
Compare neighbouring elements. If they are out of order, call [code]array.swap(j, j + 1)[/code]. Repeat passes until a full pass makes no swaps.

Only [code]array.swap(i, j)[/code] changes the game's array — a normal Python swap does not count.""",
	},
	13: {
		"title": "Binary Search",
		"body": """[b]Objective[/b]
[code]array[/code] is a sorted list of numbers. Find the index of 42 using binary search, then call [code]robot.submit(index)[/code].

[b]Binary search[/b]
Keep a low and high boundary. Check the middle element, then discard the half that cannot contain 42.

[b]Limit[/b]
Every array read is counted — a correct binary search needs only about 6 reads.""",
	},
	14: {
		"title": "Tower of Hanoi",
		"body": """[b]Objective[/b]
Move every disk from the left pillar (0) to the right pillar (2).

[b]Commands[/b]
[code]tower.move(from_pillar, to_pillar)[/code] moves the top disk between pillars 0, 1 and 2. Never place a larger disk on a smaller one. [code]num_disks[/code] is provided.

[b]Hint[/b]
Solve n disks recursively: move n-1 disks out of the way, move the largest disk, then move the n-1 disks onto it.""",
	},
	15: {
		"title": "Quick Sort",
		"body": """[b]Objective[/b]
Sort [code]array[/code] into ascending order with quick sort, then call [code]robot.submit(array)[/code].

[b]How it works[/b]
Choose a pivot. Partition smaller values to its left and larger values to its right, then recursively sort both sides. Use [code]array.swap(i, j)[/code] to swap elements.

[b]Limits[/b]
Write the sort yourself. [code]sorted()[/code] and [code].sort()[/code] are disabled. Reads and swaps are limited. The board must be in ascending order when you submit the original [code]array[/code].""",
	},
	16: {
		"title": "Break the Walls",
		"body": """[b]Objective[/b]
[code]array[/code] contains 32 values arranged as 4 walls of 8 values each. For every wall, find its minimum-sum contiguous subarray, then call [code]robot.breakthrough(start_index, end_index)[/code] with inclusive indexes.

[b]Good to know[/b]
Values may be negative. For each wall separately, remember the running sum and the best start/end found so far. The attack must match the wall's minimum sum to break it.""",
	},
	17: {
		"title": "K-Queens · Signal Relays",
		"body": """[b]Objective[/b]
Place N signal relays on the N×N grid. Relays in the same row, column or diagonal interfere with each other and turn red.

[b]Commands[/b]
[code]board.place(row, col)[/code] installs a relay.
[code]board.has_conflict()[/code] returns True if any signals interfere.
[code]board.revert()[/code] removes the last relay.
[code]board.submit()[/code] checks the completed network.

[b]Hint[/b]
Try one row at a time. If a relay causes interference, remove it and try the next column.""",
	},
	18: {
		"title": "Power Cell Merge",
		"body": """[b]Objective[/b]
The robot found a rack of unstable power cells. Fuse all of them into one cell while spending the minimum total power.

[b]The rule[/b]
Merging cells with powers a and b costs a+b power and produces one cell with power a+b. Keep merging until only one cell remains.

[b]You receive[/b]
[code]power_heap[/code] — a min-heap of the cells' starting powers. Use [code]len(power_heap)[/code], [code]power_heap.pop()[/code], and [code]power_heap.push(value)[/code].

[b]Merging[/b]
Call [code]robot.merge(a, b)[/code] with two powers that are currently on the board. It returns the merged power a+b. Remember to push that value back into power_heap. Heap operations only change your Python-side data; they do not move or animate the cells.

[b]To win[/b]
Each merge adds a+b to the total power spent. The run fails as soon as total spent is greater than the smallest possible total. Reaching one remaining cell within the optimal total completes the level.""",
	},
	19: {
		"title": "Hazard Bloom",
		"body": """[b]Objective[/b]
An unstable energy leak is spreading through an abandoned district. Find the minimum number of minutes until every reachable safe sector is affected.

[b]The grid[/b]
[code]grid[/code] is a 2D list of rows. In each cell, 0 is a wall, 1 is safe, and 2 is a hazard source.

Every minute, every affected cell spreads to its four orthogonal neighbours: up, down, left and right. Wall cells block the spread.

[b]Your tool[/b]
[code]q[/code] is an empty FIFO queue for your calculation. Use [code]q.enqueue(value)[/code], [code]q.dequeue()[/code], [code]q.front()[/code] and [code]len(q)[/code]. Queue operations only change your Python-side data; they never animate the board.

[b]Submitting[/b]
Call [code]robot.submit(answer)[/code] with the number of minutes. Return -1 if some safe cells can never be reached. The answer is 0 if no safe cells need spreading. A wrong integer fails immediately.""",
	},
	20: {
		"title": "Maze Exploration",
		"body": """[b]Objective[/b]
The robot can only observe its current position and its four neighbouring cells. Explore the unknown maze and collect every Data Fragment.

[b]Rules[/b]
The maze layout is hidden. Use your exploration state and the robot's scanning tools. The exit unlocks only after the required items are collected. Return to the starting cell to finish.

[b]Starter[/b]
The starter includes a [code]visited[/code] set and an [code]explore()[/code] outline. Build your traversal step by step.""",
	},
	21: {
		"title": "Turn-Based Enemy",
		"body": """[b]Objective[/b]
Collect 3 Power Chips before touching the enemy. Once [code]can_defeat_enemy[/code] is True, move onto the enemy's cell to defeat it.

[b]Rules[/b]
Every successful robot move gives the enemy one turn. The enemy follows the shortest path toward the robot. Read the game state with [code]robot.get_state()[/code] and plan around every enemy move.

[b]Starter[/b]
The starter includes a state outline. Find a route to the Power Chips, recalculate after every enemy move, and avoid the enemy until you are strong enough.""",
	},

	22: {
		"title": "Nearest Echoes · K-Nearest Neighbours",
		"body": """[b]Objective[/b]
Classify all 8 unlabelled query points and see how your K-nearest-neighbour vote compares with the hidden ground truth.

[b]Read the field[/b]
The 15 × 15 field contains 32 labelled samples. [color=#40ebd4]Teal circles[/color] are class [code]0[/code]: real survivor echoes. [color=#f76ddb]Magenta diamonds[/color] are class [code]1[/code]: corrupted decoys. Shape and colour both identify the label. Query points appear as neutral outlines with a [code]?[/code] until you classify them.

[b]The data[/b]
Your Python namespace contains [code]samples[/code]: a list of 32 dictionaries with keys [code]"x"[/code], [code]"y"[/code] and [code]"label"[/code]. [code]queries[/code] is a list of 8 dictionaries with keys [code]"x"[/code] and [code]"y"[/code], indexed from 0. The field is shuffled and rotated/reflected on every reset, so do not hard-code coordinates. Compute distances from the visible positions instead.

[b]Distance helper[/b]
Use [code]l2_distance(point_a, point_b)[/code] to calculate the Euclidean (L2) distance between two point dictionaries with keys [code]"x"[/code] and [code]"y"[/code]. It returns a float: sqrt((x2 - x1)^2 + (y2 - y1)^2). For example, [code]l2_distance(query, sample)[/code] gives the distance from a query to a sample. You can also calculate distance yourself; ranking by L2 distance or squared L2 distance gives the same neighbour order.

[b]Your instrument — K = 3[/b]
For each query, take the 3 closest labelled samples and count their labels. The class with more votes is the KNN prediction. Then call [code]robot.classify(query_index, prediction_class)[/code] once per query. The prediction is [code]0[/code] or [code]1[/code]. An invalid or duplicate call returns an error without animating or counting. A wrong prediction first previews its class and neighbours, then changes to the ground-truth colour before failing; a correct prediction locks in that query.

[b]No peeking[/b]
The classifier never sees the ground-truth labels for the queries. The readout shows only [code]CLASSIFIED[/code] and [code]CORRECT PREDICTIONS[/code]. Correct predictions stay hidden as [code]— / 8[/code] until all 8 predictions have been accepted, then the game reveals the truth one query at a time: markers show the true class and highlight any mismatch. [b]You complete the level with 8 / 8 accepted regardless of accuracy.[/b] The final CORRECT PREDICTIONS count is diagnostic feedback, not a pass mark.""",
	},

	23: {
		"title": "Probability Bucket · Naive Bayes",
		"body": """[b]Objective[/b]
The scene contains 36 labelled training objects placed at fixed positions. Use its probability tools to predict the colour of all 10 query objects with Naive Bayes, then submit each prediction. Valid probability calls briefly dim non-evidence objects and lift the evidence, then return everything to its original place.

[b]The data[/b]
[code]samples[/code] is a list of 36 dictionaries with keys [code]"color"[/code], [code]"shape"[/code] and [code]"size"[/code]. There are three colours: [code]"red"[/code], [code]"blue"[/code], [code]"yellow"[/code]. Shapes are [code]"triangle"[/code], [code]"square"[/code], [code]"circle"[/code]; sizes are [code]"small"[/code] and [code]"large"[/code]. [code]queries[/code] is a list of 10 dictionaries with only [code]"shape"[/code] and [code]"size"[/code]. Its true colour is withheld. The training objects are grouped on the left. The queries are the numbered grey silhouettes on the right: odd-numbered (small) queries form the far-right column and even-numbered (large) queries form the column beside them. Their shapes and sizes give you the features; grey hides the colour class. Read the counts from [code]samples[/code]; do not hard-code the probabilities.

[b]Your probability tools[/b]
[code]robot.prior_probability(color)[/code] returns P(color): the number of training objects with that colour divided by 36. Its colour argument is required.

[code]robot.conditional_probability(color, shape=None, size=None)[/code] returns the likelihood P(evidence | color). Give the candidate colour and [b]exactly one[/b] of [code]shape[/code] or [code]size[/code]. For example:
• [code]robot.conditional_probability("red", shape="triangle")[/code] = P(triangle | red) = red triangles ÷ all red objects.
• [code]robot.conditional_probability("red", size="large")[/code] = P(large | red) = large red objects ÷ all red objects.
The colour is always the condition; the shape or size is the evidence. Passing neither feature or both is an error. An unknown colour or a valid feature value that has no matching objects returns 0.0. These are read-only probability questions, not votes or extra samples.

[b]Naive Bayes[/b]
For each candidate colour c, calculate:
[code]score(c) = P(c) × P(shape | c) × P(size | c)[/code]
using the query's shape and size. Compare the scores for red, blue and yellow. The highest score is your prediction; you do not need to divide by the common evidence probability. You can cache repeated probability calls in a dictionary.

[b]Submit — robot.classify[/b]
Call [code]robot.classify(query_index, predicted_color)[/code] with query_index from 0 to 9 and predicted_color [code]"red"[/code], [code]"blue"[/code] or [code]"yellow"[/code]. You may classify in any order, but each query accepts only one valid call. An invalid or duplicate call returns an error without counting; a wrong colour fails the run. [code]CLASSIFIED[/code] counts accepted predictions.

[b]Reading the result[/b]
The objects visibly float or dim to illustrate each probability call. Prior → matching colour floats, other colours dim. Conditional → only objects matching both colour and feature float, other colours dim, same-colour non-matches stay bright in place. Once a call finishes, all colours recover and every lifted object returns to its original position. This scripted animation is illustrative only; probabilities come from the training table.

Complete predictions are still best-effort guesses: after all 10 are accepted the hidden ground truth is revealed. [code]CORRECT PREDICTIONS[/code] stays hidden as [code]— / 10[/code] until then. Two ground-truth colours disagree with the model's highest score; you still complete the demo by submitting the Naive Bayes prediction for every query. An accepted query takes its predicted colour; the final reveal recolours every query with ground truth. Misclassified query pieces receive an exclamation mark next to their number once truth is revealed.""",
	},
}

## Builds the level UI: instantiates the level scene, embeds it, and connects
## the three buttons.
##
## Order matters:
## [br]1. Instantiate the level's [code].tscn[/code] (its root already carries the level script).
## [br]2. [method Node.add_child] into [member panel] — this triggers the level's [code]_ready[/code]
##    and resolves its @onready variables.
## [br]3. Call [method GameMapScene.setup] with parameter [member hint_label].
## [br]4. Connect the buttons.
func _ready() -> void:
	level_number = SceneManager.selected_level
	if not Catalog.LEVELS.has(level_number):
		SceneManager.goto_level_select.call_deferred()
		return

	var dialogue: DialogueResource = load("res://dialogues/main_dialogue.dialogue")
	var cue := "level_%d" % level_number
	if dialogue.cues.has(cue):
		DialogueManager.show_dialogue_balloon_scene("res://dialogues/balloon.tscn", dialogue, cue)

	_create_reset_clouds()
	cloud_transition.hide()

	var current_level := level_number

	title_label.text = "Level %d%s" % [current_level, " [debug]" if SceneManager.debug_mode else ""]

	var mission: Dictionary = MISSION_TEXT.get(current_level, {})
	if mission.is_empty():
		mission_drawer.visible = false
	else:
		mission_drawer.visible = true
		mission_drawer.set_mission(str(mission.get("title", "")), str(mission.get("body", "")))
	
	var entry: Dictionary = Catalog.LEVELS[current_level]
	var scene := load(entry.scene) as PackedScene
	var logic := load(entry.script) as Script
	if scene == null or logic == null or not logic.can_instantiate():
		push_error("Could not load level %d." % current_level)
		SceneManager.goto_level_select.call_deferred()
		return
	var inst := scene.instantiate()
	inst.set_script(logic)

	# set up the GameMapScene node
	game_map_scene = inst as GameMapScene
	panel.add_child(game_map_scene)
	api_guide_drawer.set_guide(game_map_scene.get_api_guide())
	mission_drawer.opened.connect(api_guide_drawer.close)
	api_guide_drawer.opened.connect(mission_drawer.close)
	
	game_map_scene.setup(hint_label)
	_board_bounds = game_map_scene.play_area()
	# Reserve the default floating windows' space without moving them on resize.
	_board_width = minf(code_window.position.x, output_window.position.x)
	
	# Waiting for the Container to calculate the actual size of the Panel.
	await get_tree().process_frame
	_fit_game_map_to_panel()
	
	# When players change the window size, readjust the map.
	panel.resized.connect(_fit_game_map_to_panel)
	
	game_map_scene.level_completed.connect(_on_level_completed)
	game_map_scene.level_failed.connect(_on_level_failed)
	game_map_scene.execution_state_changed.connect(_on_execution_state_changed)
	game_map_scene.code_output.connect(_on_code_output)
	game_map_scene.code_error.connect(_on_code_error)
	game_map_scene.warning_raised.connect(_on_warning_raised)
	
	stop_button.disabled = true
	stop_button.pressed.connect(game_map_scene.stop_code)
	speed_button.pressed.connect(_on_speed_button_pressed)
	_update_speed_button_label()

	# initializing code input box to default text content
	reset_code_input(current_level)

	submit_button.pressed.connect(_submit_code)
	## Reset handler. Restores the level to its start state.
	reset_button.pressed.connect(
		_play_reset_transition
	)
	
	reset_code_button.pressed.connect(
		reset_code_input.bind(SceneManager.selected_level)
	)
	
	## Hint handler. Cycles the level's hint list and shows the next hint entry.
	hint_button.pressed.connect(func():
		game_map_scene.refresh_hint()
		hint_scroll.scroll_vertical = 0
	)
	
	toggle_code_button.pressed.connect(_on_toggle_code_button_pressed)
	toggle_hint_button.pressed.connect(_on_toggle_hint_button_pressed)
	toggle_output_button.pressed.connect(_on_toggle_output_button_pressed)
	toggle_all_button.pressed.connect(_on_toggle_all_button_pressed)
	
	exit_button.pressed.connect(_leave_level)
	
	confirm_modal.confirmed.connect(_on_confirmation_modal_confirmed)
	retry_modal.confirmed.connect(_on_retry_modal_confirmed)
	


func _process(delta: float) -> void:
	# 1. GameMapScene position/size resetting Tween, ignore player input
	if is_resetting_camera or is_submitting or not is_instance_valid(game_map_scene):
		return

	# Keep gameplay animations, which tween global positions, aligned with
	# their tiles while the camera is locked during execution.
	if game_map_scene.compiler.is_running:
		return

	# 2. Ignore player input while writing code or answering a modal.
	if code_text_edit.has_focus() or confirm_modal.visible or retry_modal.visible:
		return
		
	# 4. get Panel's centre point, GameMapScene size change is with-respect-to Panel Center
	var panel_center := panel.size / 2.0

	# ==========================================
	# a. use WASD key to move GameMapScene
	# ==========================================
	var pan_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): pan_dir.y += 1
	if Input.is_key_pressed(KEY_S): pan_dir.y -= 1
	if Input.is_key_pressed(KEY_A): pan_dir.x += 1
	if Input.is_key_pressed(KEY_D): pan_dir.x -= 1
	
	if pan_dir != Vector2.ZERO:
		game_map_scene.position += pan_dir.normalized() * PAN_SPEED * delta

	# ==========================================
	# B. Q/E zooms out/in (with respect to Panel's Centre point)
	# ==========================================
	var zoom_dir := 0.0
	if Input.is_key_pressed(KEY_E): zoom_dir += 1.0  # zoom In
	if Input.is_key_pressed(KEY_Q): zoom_dir -= 1.0  # zoom Out
	
	if zoom_dir != 0.0:
		var old_scale = game_map_scene.scale.x
		var target_scale = clampf(old_scale + zoom_dir * ZOOM_SPEED * delta, MIN_ZOOM, MAX_ZOOM)
		
		# 计算缩放差量
		var scale_ratio = target_scale / old_scale
		if old_scale != target_scale:
			# 核心数学公式：保证在 Panel 中心点缩放时，画面不动
			game_map_scene.position = panel_center - (panel_center - game_map_scene.position) * scale_ratio
			game_map_scene.scale = Vector2(target_scale, target_scale)

	# ==========================================
	# C. press 'R' key to reset GameMapScene position/scaling
	# ==========================================
	if Input.is_key_pressed(KEY_R):
		_reset_camera()

func _reset_camera() -> void:
	if (
		game_map_scene.position.is_equal_approx(initial_map_position)
		and game_map_scene.scale.is_equal_approx(initial_map_scale)
	):
		return

	is_resetting_camera = true  # avoid WASD/QE interrupting resetting Tween
	
	var tween := create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	
	# position/scaling is reset to initial values
	tween.tween_property(game_map_scene, "position", initial_map_position, 0.4)
	tween.tween_property(game_map_scene, "scale", initial_map_scale, 0.4)
	
	# wait for Animation Tween end, then allow player inputs again
	await tween.finished
	is_resetting_camera = false

func _create_reset_clouds() -> void:
	# Prevent duplicate creation.
	if not reset_clouds.is_empty():
		return
	
	var grid_cloud_count: int = CLOUD_ROWS * CLOUD_COLUMNS
	# Create another Cloud instance specifically to fill the top left corner.
	var cloud_count: int = grid_cloud_count + 1
	
	for index in range(cloud_count):
		var texture_index: int
		
		if index == grid_cloud_count:
			# Additional top-left corner fill Cloud using Cloud2.
			texture_index = 1
		else:
			texture_index = index % CLOUD_TEXTURES.size()
	
		# AtlasTexture only displays the area of ​​the cloud that is actually present in the PNG, 
		# avoiding the appearance of a huge cloud due to a lot of transparent space.
		var atlas_texture := AtlasTexture.new()
		atlas_texture.atlas = CLOUD_TEXTURES[texture_index]
		atlas_texture.region = CLOUD_REGIONS[texture_index]
	
		var cloud := TextureRect.new()
		cloud.name = "ResetCloud_%02d" % index
		cloud.texture = atlas_texture
	
		cloud.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cloud.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		cloud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
		cloud_mover.add_child(cloud)
		reset_clouds.append(cloud)
	
# Set the position of each cloud
func _layout_reset_clouds(map_size: Vector2) -> void:

	var cloud_height: float = map_size.y * CLOUD_HEIGHT_RATIO
	
	var index: int = 0
	
	for row in range(CLOUD_ROWS):
		# Even-numbered rows and odd-numbered rows use different starting points, 
		# forming a staggered arrangement like bricks.
		var row_start_x: float
		
		if row % 2 == 0:
			row_start_x = map_size.x * -0.12
		else:
			row_start_x = map_size.x * -0.28
		
		var row_y: float = map_size.y * (-0.08 + row * CLOUD_VERTICAL_STEP)
		
		for column in range(CLOUD_COLUMNS):
			var cloud: TextureRect = reset_clouds[index]
			
			var texture_index: int = index % CLOUD_REGIONS.size()
			var region_size: Vector2 = CLOUD_REGIONS[texture_index].size
			var cloud_aspect_ratio: float = region_size.x / region_size.y
			var cloud_width: float = cloud_height * cloud_aspect_ratio
			var cloud_x: float = row_start_x + (map_size.x * column *CLOUD_HORIZONTAL_STEP)
			
			cloud.position = Vector2(cloud_x, row_y)
			cloud.size = Vector2(cloud_width, cloud_height)
			
			index += 1
	
	# Add an additional Cloud2 of same size, and use its thicker middle section to fill the top left corner.
	var corner_cloud_index: int = CLOUD_ROWS * CLOUD_COLUMNS
	var corner_cloud: TextureRect = reset_clouds[corner_cloud_index]
	
	# This additional Cloud uses Cloud2.
	var corner_texture_index: int = 1
	var corner_region_size: Vector2 = CLOUD_REGIONS[corner_texture_index].size
	
	var corner_aspect_ratio: float = corner_region_size.x / corner_region_size.y

	# The altitude is exactly the same as other Clouds.
	var corner_cloud_height: float = map_size.y *CLOUD_HEIGHT_RATIO
	var corner_cloud_width: float = corner_cloud_height * corner_aspect_ratio
	
	corner_cloud.size = Vector2(corner_cloud_width, corner_cloud_height)
	
	# Place the solid central part of Cloud2 in the top left corner of the Map.
	corner_cloud.position = Vector2(
		map_size.x * 0.20 - corner_cloud_width * 0.50, 
		corner_cloud_height * -0.30
	)
	
	# It is placed behind other clouds and is only responsible for filling gaps.
	corner_cloud.z_index = -1
	
func _get_cloud_horizontal_bounds() -> Vector2:
	assert(not reset_clouds.is_empty(), "Reset clouds have not been created.")
	
	var first_cloud: TextureRect = reset_clouds[0]
	
	var minimum_x: float = first_cloud.position.x
	var maximum_x: float = first_cloud.position.x + first_cloud.size.x
	
	for cloud in reset_clouds:
		var cloud_left: float = cloud.position.x
		var cloud_right: float = cloud.position.x + cloud.size.x
		
		minimum_x = min(minimum_x, cloud_left) 
		maximum_x = max(maximum_x, cloud_right)
		
	# x stores the leftmost position, and y stores the rightmost position.
	return Vector2(minimum_x, maximum_x)
	
func _play_reset_transition() -> void:
	if reset_transition_running:
		return
	
	reset_transition_running = true
	_clear_result()
	
	game_map_scene.stop_code()
	
	hint_button.disabled = true
	exit_button.disabled = true
	_on_execution_state_changed(false)
	
	cloud_transition.show()
	
	# Waiting for the Layout to calculate the Map size.
	await get_tree().process_frame
	
	var map_size: Vector2 = cloud_transition.size
	var map_width: float = map_size.x
	
	# Arrange the small clouds.
	_layout_reset_clouds(map_size)
	
	# Calculate the actual left and right range of the entire Cloud group.
	var cloud_bounds: Vector2 = _get_cloud_horizontal_bounds()
	
	var cloud_left: float = cloud_bounds.x
	var cloud_right: float = cloud_bounds.y
	
	# The true center of the computing cloud cluster.
	var cloud_group_center_x: float = (cloud_left + cloud_right) * 0.5
	var map_center_x: float = map_width * 0.5
	
	# When aligning the Cloud cluster center with the Map center, CloudMover should stop at X.
	var cover_position_x: float = map_center_x - cloud_group_center_x
	
	# Leave a little extra space to ensure that the object is completely out of the frame before entering the scene.
	var outside_margin: float = map_width * 0.05
	
	# Make sure the rightmost Cloud is also completely on the left side of the Map.
	var start_position_x: float = -cloud_right - outside_margin
	
	# Make sure the leftmost Cloud is also completely off the right side of the Map.
	var leave_position_x: float = map_width - cloud_left + outside_margin
	
	cloud_mover.position = Vector2(start_position_x, 0.0)
	
	# Cloud enters from the left at the same time.
	var enter_tween: Tween = create_tween()
	enter_tween.set_trans(Tween.TRANS_SINE)
	enter_tween.set_ease(Tween.EASE_IN_OUT)
	
	enter_tween.tween_property(cloud_mover, "position:x", cover_position_x, CLOUD_MOVE_TIME)
	
	await enter_tween.finished
	
	# Reset when the small cloud cluster fully covers the map.
	game_map_scene.level_reset()
	output_text.text = ""
	hint_window.hide()
	game_map_scene.current_hint_index = -1
	
	await get_tree().process_frame
	await get_tree().create_timer(CLOUD_COVER_HOLD_TIME).timeout
	
	# The Cloud group continues to move to the right.
	var leave_tween: Tween = create_tween()
	leave_tween.set_trans(Tween.TRANS_SINE)
	leave_tween.set_ease(Tween.EASE_IN_OUT)
	
	leave_tween.tween_property(cloud_mover, "position:x", leave_position_x, CLOUD_MOVE_TIME)
	
	await leave_tween.finished
	
	cloud_transition.hide()
	
	cloud_mover.position = Vector2(start_position_x, 0.0)
	
	reset_transition_running = false
	
	hint_button.disabled = false
	exit_button.disabled = false
	_on_execution_state_changed(false)

func _on_execution_state_changed(running: bool) -> void:
	# All operations must remain locked during the cloud transition.
	if reset_transition_running:
		submit_button.disabled = true
		reset_button.disabled = true
		reset_code_button.disabled = true
		speed_button.disabled = true
		stop_button.disabled = true
		code_text_edit.editable = false
		return
		
	submit_button.disabled = running
	reset_button.disabled = running
	reset_code_button.disabled = running
	speed_button.disabled = running
	stop_button.disabled = not running
	code_text_edit.editable = not running

## Keep the original map position when it already fits. Larger maps and maps
## with a negative fog border must fit to the left of the floating editor.
func _fit_game_map_to_panel() -> void:
	if not is_instance_valid(game_map_scene) or not _board_bounds.has_area():
		return
	var area := Rect2(Vector2.ZERO, Vector2(minf(panel.size.x, _board_width), panel.size.y))
	if not area.has_area():
		return
	initial_map_scale = Vector2.ONE
	initial_map_position = Vector2.ZERO
	if not area.encloses(_board_bounds):
		var available := area.size - Vector2.ONE * MAP_PANEL_PADDING * 2.0
		var ratio := available / _board_bounds.size
		initial_map_scale = Vector2.ONE * clampf(minf(ratio.x, ratio.y), 0.01, 1.0)
		initial_map_position = (area.get_center() - _board_bounds.get_center() * initial_map_scale).round()
	game_map_scene.scale = initial_map_scale
	game_map_scene.position = initial_map_position


func _on_code_output(text: String) -> void:
	output_text.text += text
	output_text.set_caret_line(output_text.get_line_count() - 1)

func _on_code_error(line: int) -> void:
	_show_hint_window()
	if line > 0 and line <= code_text_edit.get_line_count():
		code_text_edit.select(line - 1, 0, line - 1, code_text_edit.get_line(line - 1).length())
		code_text_edit.set_caret_line(line - 1)


func _show_hint_window() -> void:
	hint_scroll.scroll_vertical = 0
	hint_window.show()
	hint_window.move_to_front()


func _leave_level() -> void:
	_clear_result()
	game_map_scene.stop_code()
	SceneManager.goto_level_select(true)


func _submit_code() -> void:
	if is_submitting or reset_transition_running or game_map_scene.compiler.is_running or SceneManager.is_transitioning:
		return
	is_submitting = true
	submit_button.disabled = true
	reset_button.disabled = true
	reset_code_button.disabled = true
	speed_button.disabled = true
	code_text_edit.editable = false
	code_text_edit.deselect()
	_clear_result()
	mission_drawer.close()
	api_guide_drawer.close()
	hint_window.hide()

	# Let a manual R tween finish first, then reset any remaining pan/zoom.
	while is_resetting_camera:
		await get_tree().process_frame
	if not is_inside_tree():
		return
	await _reset_camera()
	if not is_inside_tree():
		return

	game_map_scene.level_reset()
	output_text.text = ""
	is_submitting = false
	game_map_scene.execute_code(code_text_edit.text)


func _clear_result() -> void:
	_result_id += 1
	confirm_modal.hide()
	retry_modal.hide()


func _on_level_completed() -> void:
	var result := _result_id
	await get_tree().create_timer(LEVEL_COMPLETED_WAIT_TIME).timeout
	if result != _result_id or not is_inside_tree():
		return
	if Catalog.next_after(level_number) == 0:
		confirm_modal.set_up("Target Achieved", "You finished the last level!", "Level Select", "Cancel")
	confirm_modal.move_to_front()
	confirm_modal.show()


func _on_level_failed(fail_message: String) -> void:
	game_map_scene.show_damaged_robot()
	var result := _result_id
	await get_tree().create_timer(LEVEL_FAILED_WAIT_TIME).timeout
	if result != _result_id or not is_inside_tree():
		return
	retry_modal.set_message_text(fail_message)
	retry_modal.move_to_front()
	retry_modal.show()


func reset_code_input(selected_level: int) -> void:
	# In debug mode load the answer code; otherwise load the player starter code.
	var default_code: String
	if SceneManager.debug_mode and DEBUG_CODE_TEXT.has(selected_level):
		default_code = DEBUG_CODE_TEXT[selected_level]
	else:
		default_code = DEFAULT_CODE_TEXT.get(selected_level, "#Default Code not defined Yet!")
	
	code_text_edit.text = default_code.replace("\r\n", "\n")

func _on_confirmation_modal_confirmed(is_confirmed: bool) -> void:
	if not is_confirmed:
		confirm_modal.hide()
		code_window.show()
		code_text_edit.grab_focus()
		return
	var next := Catalog.next_after(level_number)
	if next == 0:
		_leave_level()
	else:
		_clear_result()
		SceneManager.goto_level(next, true)


func _on_retry_modal_confirmed() -> void:
	_clear_result()
	game_map_scene.level_reset()
	code_window.show()
	output_window.show()
	hint_window.hide()
	output_text.text = ""
	code_text_edit.grab_focus()


func _on_submit_button_pressed() -> void:
	AudioManager.play_click()


func _on_speed_button_pressed() -> void:
	GameSpeed.cycle_speed_multiplier()
	_update_speed_button_label()


func _update_speed_button_label() -> void:
	speed_button.text = "SPEED: %dx" % GameSpeed.get_speed_multiplier()


func _on_reset_button_pressed() -> void:
	AudioManager.play_click()


func _on_exit_button_pressed() -> void:
	AudioManager.play_click()
	

## this function is **NOT** for code compiler error in PYTHON
## this is for changing content of Hint Label in "Level"
## when player bumped into wall
## or other possible warnings in future levels
## e.g. failed boss fights/ caught by enemies/ etc.
func _on_warning_raised(message: String) -> void:
	hint_label.text = message
	_show_hint_window()


func _on_reset_code_button_pressed() -> void:
	AudioManager.play_click()


func _on_stop_button_pressed() -> void:
	AudioManager.play_click()
	

func _on_hint_button_pressed() -> void:
	AudioManager.play_click()

func _on_toggle_code_button_pressed() -> void:
	code_window.visible = not code_window.visible

func _on_toggle_hint_button_pressed() -> void:
	hint_window.visible = not hint_window.visible
	if hint_window.visible:
		_show_hint_window()

func _on_toggle_output_button_pressed() -> void:
	output_window.visible = not output_window.visible

func _on_toggle_all_button_pressed() -> void:
	var all_windows: Array[Control] = [code_window, hint_window, output_window]
	
	# check if all windows visible
	var all_visible: bool = all_windows.all(func(w: Control) -> bool: return w.visible)
	
	# if any invisible, toggle all to be visible, 
	# if all visible, toggle all to be invisible
	var target_visibility: bool = not all_visible
	
	# toggle visibility for All Windows
	for window in all_windows:
		window.visible = target_visibility

func _hide_all_windows() -> void:
	code_window.hide()
	hint_window.hide()
	output_window.hide()
