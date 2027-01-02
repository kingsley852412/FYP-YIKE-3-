## Abstract base class for a playable level.
##
## A level is a [Node2D] scene that:
## [br]- Owns a [Compiler] to turn player code into actions.
## [br]- Displays hints and code-error messages through [member HintLabel].
## [br]- Implements [method level_reset] and [method execute_code].
##
## Never instantiate this class directly. Subclass it (e.g. [code]GameMapSceneLevel1[/code]),
## attach the subclass script to a [code].tscn[/code] root, and instantiate that scene

class_name GameMapScene
extends Node2D

# ========================== signals ===============================

## this signal is to be used by external nodes
## e.g. Level.gd can use this to show notification/message/etc.
signal level_completed
signal level_failed(fail_message: String)
signal execution_state_changed(running: bool)
signal code_output(text: String)
signal code_error(line: int)

## this signal is **NOT** for code compiler error in PYTHON
## this is for changing content of Hint Label in "Level"
## when player bumped into wall
## or other possible warnings in future levels
## e.g. failed boss fights/ caught by enemies/ etc.
signal warning_raised(message: String)

# =========================== variables ==============================

## Converts player code text into a list of instructions.
var compiler: Compiler

## Label used to display hints and code-error messages.
## Set by the UI via [method setup]; must not be null before [method execute_code]
## or [method refresh_hint] is called.
var HintLabel: Label

## Index of the hint currently shown. Cycled by [method refresh_hint].
var current_hint_index := -1

## Hints shown to the player. Base entries are shared by all levels; subclasses append
## level-specific hints string in their own [method setup] override.
var hints: Array[String] = [
]

var robot_api = preload("res://game_api/robot_api.gd").new()

# =================== functions ======================================

## Called when the node enters the scene tree.
## Intentionally empty — subclass configuration happens in [method setup].
func _ready() -> void:
	AudioManager.play_music("level1_bgm")
	compiler = Compiler.new()
	compiler.call_validator = Callable(self, "_is_call_allowed")
	add_child(compiler)
	compiler.running_changed.connect(execution_state_changed.emit)
	compiler.output_received.connect(code_output.emit)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

## Stores the UI's [Label] so this level can write hints and error messages to it.
## Must be called by the UI after this node is added to the tree.
##
## [param hintLabelInput] The Hint Label owned by the UI scene.
func setup(hintLabelInput: Label) -> void:
	HintLabel = hintLabelInput
	level_reset()

## Measure the full local board once, before cells disappear during play.
func play_area() -> Rect2:
	var bounds := Rect2()
	for child in get_children():
		if not child is TileMapLayer or child.tile_set == null:
			continue
		var grid: Rect2i = child.get_used_rect()
		if not grid.has_area():
			continue
		var tile_size := Vector2(child.tile_set.tile_size)
		var area: Rect2 = child.transform * Rect2(Vector2(grid.position) * tile_size, Vector2(grid.size) * tile_size)
		bounds = bounds.merge(area) if bounds.has_area() else area
	return bounds


## Submit and Retry restore the displayed puzzle. Only Reset rolls a new one.
var replaying_puzzle := false

func restart_attempt() -> void:
	replaying_puzzle = true
	level_reset()
	replaying_puzzle = false
	robot_api.steps_used = 0


## Restores the level to its starting state.
## [b]Virtual — every subclass must override this.[/b]
func level_reset() -> void:
	assert(false, "Error, game_map_scene.gd level_reset(), not implemented by subclass yet")

## Compiles [param code_text] and performs the resulting actions.
## Virtual — every subclass must override this.
## Subclass implementations maybe be coroutines (they may use [code]await[/code]);
## callers that need to sequence logic after execution must [code]await[/code] them.
func execute_code(code_text: String) -> void:
	assert(false, "Error, game_map_scene.gd execute_code(), not implemented by subclass yet")

func stop_code() -> void:
	compiler.cancel()

## Whether player code in this level may send [param method] to its scene.
## Each concrete level declares ALLOWED_CALLS in its own script.
func _is_call_allowed(method: String) -> bool:
	return method in get_script().get_script_constant_map().get("ALLOWED_CALLS", [])

## The player-facing functions documented in this level's API Guide drawer.
## Entries without an "rpc" key are Python helpers that need no scene call.
func get_api_guide() -> Array:
	return get_script().get_script_constant_map().get("API_GUIDE", [])

## increase [member current_hint_index] and displays the next hint in [member HintLabel].
## Requires [member HintLabel] to be set via [method setup].
func refresh_hint() -> void:
	assert(HintLabel != null, "HintLabel Not Initialized/ missing")
	
	if hints.is_empty():
		return
	current_hint_index += 1
	current_hint_index %= len(hints)
	
	HintLabel.text = hints[current_hint_index]

## Add status for playing Damaged Robot
func show_damaged_robot() -> void:
	var mc_sprite := (get_node_or_null("MCBody/AnimatedSprite2D") as AnimatedSprite2D)
	
	if mc_sprite == null:
		return
	
	if mc_sprite.sprite_frames.has_animation(&"damaged"):
		mc_sprite.play(&"damaged")


func _on_running_changed(running: bool) -> void:
	if not running:
		robot_api.stop()

func _on_execution_failed(error: Dictionary) -> void:
	var line := int(error.get("line", 0))
	var location := "Line %d: " % line if line > 0 else ""
	HintLabel.text = location + str(error.get("name", "Error")) + ": " + str(error.get("message", "Unknown error"))
	code_error.emit(line)

func _on_execution_finished() -> void:
	HintLabel.text = "Program finished."

func _on_execution_cancelled() -> void:
	HintLabel.text = "Stopped."

func _on_mc_bumped_wall() -> void:
	warning_raised.emit("Bumped Into Wall!")

## =================== Helper Functions ====================

func _vector2_array_to_nested_array(coords: Array[Vector2]) -> Array:
	return coords.map(
		func(v: Vector2) -> Array:
			return [v.x, v.y]
	)
