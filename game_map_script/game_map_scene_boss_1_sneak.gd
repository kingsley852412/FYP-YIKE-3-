extends GameMapScene

## Wire-level calls player code may send in this level. sneak is the single
## attempt that crosses the bridge; its schedule is checked on the game side.
const ALLOWED_CALLS: Array[String] = [
	"robot.sneak",
]

## One page per mission-useful function for crossing during the longest sleep.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "robot.sneak(start, length)",
		"rpc": "robot.sneak",
		"description": "Cross during one consecutive asleep window beginning at timestep start and covering length timesteps. The window includes start but not start + length. Only one attempt is allowed per run.",
		"returns": "True if this is the unique longest asleep window; False if the mushroom wakes or the window is too short.",
	},
]

## Level 10 boss: sneak past the giant mushroom during its longest sleep.
##
## Godot owns the truthful awake schedule. The same list is sent to Python as a
## normal Python list through Compiler.run_code(..., {"awake": awake}); it is
## not a CustomList and reading it never calls back into Godot.
##
## This boss level does not use the grid. The robot is a plain Node2D that
## moves straight from the left side of the screen to the right exit.

const SCHEDULE_LENGTH: int = 30
const AWAKE_PROBABILITY: float = 0.38
const MIN_LONGEST_SLEEP: int = 4
const MAX_LONGEST_SLEEP: int = 10
const MIN_AWAKE_TIMESTEPS: int = 4
const MAX_GENERATION_ATTEMPTS: int = 10000

## Screen-space (game map local) positions. No TileMapLayer is involved.
const START_POSITION: Vector2 = Vector2(100.0, 300.0)
const EXIT_POSITION: Vector2 = Vector2(700.0, 300.0)

## Duration of one timestep in the boss animation.
var sneak_tick_seconds: float = 0.3

@onready var mc_body: Node2D = $MCBody
@onready var robot_sprite: AnimatedSprite2D = $MCBody/AnimatedSprite2D
@onready var mushroom_boss = $MushroomBoss
@onready var rule_hud = $RuleHud

## The Godot-owned awake schedule. awake[i] == true means danger at timestep i.
var awake: Array[bool] = []

## The unique answer for the current schedule (kept for validation/debugging).
var best_start: int = -1
var best_length: int = 0
var best_count: int = 0

var _sneak_tween: Tween = null


func play_area() -> Rect2:
	return $RuleHud.get_rect().merge($StartLabel.get_rect()).merge($ExitLabel.get_rect())


func _ready() -> void:
	super._ready()
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)


func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)
	hints.append_array(
		[
			"RED = AWAKE (danger). GREY = ASLEEP (safe).",
			"awake[i] == True means the mushroom is awake at timestep i. awake[i] == False means it is asleep.",
			"Help the robot cross from START on the left to EXIT on the right while the mushroom sleeps.",
			"Find the single longest consecutive run of asleep (grey) timesteps.",
			"Call robot.sneak(start, length) once. The window covers start through start + length - 1.",
			"Touching an awake timestep gets the robot caught. A safe but too-short window cannot reach the exit.",
			"One failed sneak loses the level. Reset starts a fresh sleep cycle.",
		]
	)


## Returns the longest consecutive asleep run and how many runs tie for it.
## A unique longest run means best_count == 1.
static func analyze_awake_schedule(schedule: Array) -> Dictionary:
	var run_start: int = -1
	var run_length: int = 0
	var found_start: int = -1
	var found_length: int = 0
	var found_count: int = 0
	for i in range(schedule.size()):
		if schedule[i]:
			run_length = 0
			run_start = -1
		else:
			if run_length == 0:
				run_start = i
			run_length += 1
			if run_length > found_length:
				found_length = run_length
				found_start = run_start
				found_count = 1
			elif run_length == found_length:
				found_count += 1
	return {
		"best_start": found_start,
		"best_length": found_length,
		"best_count": found_count,
	}


## Generates the mushroom's irregular wake/sleep cycle. Retries until the
## longest asleep run is unique; a fixed valid fallback guarantees an answer.
func generate_awake_schedule() -> Array[bool]:
	for _attempt in range(MAX_GENERATION_ATTEMPTS):
		# The mushroom is asleep when the robot starts at timestep 0.
		var candidate: Array[bool] = [false]
		for _i in range(1, SCHEDULE_LENGTH):
			candidate.append(randf() < AWAKE_PROBABILITY)
		if candidate.count(true) < MIN_AWAKE_TIMESTEPS:
			continue
		var info: Dictionary = analyze_awake_schedule(candidate)
		if info["best_count"] != 1:
			continue
		if info["best_length"] < MIN_LONGEST_SLEEP or info["best_length"] > MAX_LONGEST_SLEEP:
			continue
		return candidate

	return [
		false, false, false, true, false, false, false, false, false, false,
		true, false, false, false, false, true, true, false, false, false,
		false, false, true, true, false, false, false, false, false, true,
	]


func level_reset() -> void:
	if _sneak_tween != null and _sneak_tween.is_valid():
		_sneak_tween.kill()
	_sneak_tween = null
	compiler.cancel()
	robot_api.stop()

	if not replaying_puzzle:
		awake = generate_awake_schedule()
	var info: Dictionary = analyze_awake_schedule(awake)
	best_start = int(info["best_start"])
	best_length = int(info["best_length"])
	best_count = int(info["best_count"])
	assert(best_count == 1)
	robot_api.setup_sneak_schedule(awake, best_start, best_length)

	mushroom_boss.set_awake(false)
	rule_hud.set_schedule(awake)
	mc_body.position = START_POSITION
	robot_sprite.play("default")
	HintLabel.text = (
		"RED = awake (danger), GREY = asleep (safe). "
		+ "Help the robot cross from START to EXIT while the mushroom sleeps. "
		+ "Find the single longest consecutive run of asleep timesteps, "
		+ "then call robot.sneak(start, length) once."
	)


func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	robot_api.begin_run()
	rule_hud.clear_highlight()
	mushroom_boss.set_awake(false)
	HintLabel.text = "Running..."
	# awake is a normal Python list via init_data; only robot.sneak talks back.
	compiler.run_code(code_text, {"awake": awake})


func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	
	if method != 'robot.sneak':
		result = {'error': 'use robot.sneak() instead!'}
		
	elif method == "robot.sneak":
		result = await robot_api.dispatch(method, args)
		if not result.has('error'):
			var outcome: String = str(result.get("sneak_outcome", ""))
			var attempted_start: int = int(result.get("sneak_start", 0))
			var attempted_length: int = int(result.get("sneak_length", 0))
			var required_length: int = int(result.get("required_length", best_length))
			var animation_ticket: int = robot_api._generation
			var completed: bool = await _play_sneak_animation(
				attempted_start,
				attempted_length,
				required_length,
				outcome,
				animation_ticket,
			)
			if not completed:
				# Stop/Reset cancelled the level while the animation was running.
				return
			if outcome == "success":
				level_completed.emit()
			else:
				level_failed.emit(str(result.get("message", "The mushroom woke up!")))
			stop_code()

	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))


## Plays the visible result of one sneak attempt.
## Returns false if Stop/Reset invalidated this animation.
func _play_sneak_animation(
	start: int,
	length: int,
	required_length: int,
	outcome: String,
	ticket: int,
) -> bool:
	rule_hud.set_highlight(start, length)
	mushroom_boss.set_awake(false)
	mc_body.position = START_POSITION

	robot_sprite.play("default")
	var safe_steps_taken: int = 0
	var caught: bool = false
	var window_end: int = start + length

	# Always play the complete 30-timestep cycle. Each timestep takes
	# sneak_tick_seconds (0.3 s by default). Before the chosen start the robot
	# waits at START; only its chosen window makes it move toward EXIT.
	for timestep in range(SCHEDULE_LENGTH):
		rule_hud.set_playhead(timestep)
		if not caught:
			mushroom_boss.set_awake(awake[timestep])

		if caught:
			if not await _wait_for_tick(ticket):
				return false
			continue

		if timestep < start:
			# Waiting at START before the sneak window begins.
			if not await _wait_for_tick(ticket):
				return false
			continue

		if timestep < window_end:
			if awake[timestep]:
				# Caught on this timestep: stop moving, keep the boss awake.
				caught = true
				mushroom_boss.set_awake(true)
				if not await _wait_for_tick(ticket):
					return false
				continue

			safe_steps_taken += 1
			var progress := float(safe_steps_taken) / float(required_length)
			if not await _tween_robot_to_progress(progress, ticket):
				return false
			continue

		# After the attempted window: stay put while the cycle finishes.
		if not await _wait_for_tick(ticket):
			return false

	if not _is_animation_live(ticket):
		return false

	if outcome == "success":
		robot_sprite.play("happy")
		return true

	# A safe-but-too-short window did not get caught mid-window, but it still
	# fails the sneak. Mark the mushroom awake for the failure presentation.
	mushroom_boss.set_awake(true)
	return true


func _wait_for_tick(ticket: int) -> bool:
	await get_tree().create_timer(GameSpeed.get_scaled_duration(sneak_tick_seconds)).timeout
	return _is_animation_live(ticket)


func _is_animation_live(ticket: int) -> bool:
	return ticket == robot_api._generation


func _tween_robot_to_progress(progress: float, ticket: int) -> bool:
	var target := START_POSITION.lerp(EXIT_POSITION, clampf(progress, 0.0, 1.0))
	if sneak_tick_seconds <= 0.0:
		mc_body.position = target
		return _is_animation_live(ticket)

	var tween := create_tween()
	_sneak_tween = tween
	tween.tween_property(
		mc_body, "position", target, GameSpeed.get_scaled_duration(sneak_tick_seconds)
	).set_trans(
		Tween.TRANS_SINE
	).set_ease(Tween.EASE_IN_OUT)

	while tween.is_valid() and tween.is_running():
		if not _is_animation_live(ticket):
			if tween.is_valid():
				tween.kill()
			if _sneak_tween == tween:
				_sneak_tween = null
			return false
		await get_tree().process_frame

	if _sneak_tween == tween:
		_sneak_tween = null
	if not _is_animation_live(ticket):
		return false
	# Pin the final position exactly; float interpolation can stop a hair short.
	mc_body.position = target
	return true
