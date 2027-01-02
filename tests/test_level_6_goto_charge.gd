extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_6_goto_charge.gd

var failures: int = 0
var level
var game
var completed := false
var failed := false
var failed_message := ""


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func _on_completed() -> void:
	completed = true


func _on_failed(message: String) -> void:
	failed = true
	failed_message = message


func clear_run() -> void:
	completed = false
	failed = false
	failed_message = ""


func wait_for_finish() -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not game.compiler.is_running, "program finishes within test deadline")
	if game.compiler.is_running:
		game.stop_code()
	await process_frame


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 6

	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	game = level.game_map_scene
	game.mc_body.movement_delay = 0.01
	game.level_completed.connect(_on_completed)
	game.level_failed.connect(_on_failed)
	var mc_sprite: AnimatedSprite2D = game.mc_body.get_node("AnimatedSprite2D")
	var road: TileMapLayer = game.road_tile_map_layer
	var mountain: TileMapLayer = game.mountain_tile_map_layer
	var tunnel_cells: Array[Vector2i] = []
	for dx in range(3):
		for dy in range(2):
			tunnel_cells.append(Vector2i(4 + dx, 2 + dy))

	check(level.title_label.text == "Level 6", "level 6 loads in the real UI")
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_exploding_wall.gd",
		"Exploding Wall script is attached")
	check(game._is_call_allowed("robot.goto"), "Level 6 accepts robot.goto")
	check(game._is_call_allowed("robot.charge"), "Level 6 accepts robot.charge")
	check(not game._is_call_allowed("robot.rescue"), "Level 6 no longer exposes robot.rescue")
	var signatures: Array[String] = []
	for entry in game.get_api_guide():
		signatures.append(str(entry.get("signature", "")))
	check(signatures.has("robot.goto(position)"), "API guide teaches robot.goto")
	check(signatures.has("robot.charge()"), "API guide teaches robot.charge")
	check(not "robot.rescue()" in signatures, "API guide does not mention the old rescue command")
	var mission: String = level.MISSION_TEXT[6]["body"]
	check("robot.goto" in mission and "robot.charge()" in mission, "Mission teaches goto and charge")
	check("rescue" not in mission.to_lower(), "Mission uses the charging-pillar theme throughout")
	var starter: String = level.DEFAULT_CODE_TEXT[6]
	check("robot.goto" in starter and "robot.charge()" in starter, "starter points to goto and charge")
	check("rescue" not in starter.to_lower(), "starter uses only the themed terminal action")
	var reference: String = level.DEBUG_CODE_TEXT[6]
	check("robot.goto([" in reference and "robot.charge()" in reference, "reference solution uses goto and charge")
	check("robot.rescue" not in reference, "reference solution never calls rescue")

	check(game.mc_body.get_cell() == Vector2i(0, 0), "robot starts at [0, 0]")
	check(game.target_body.get_cell() == Vector2i(7, 4), "power pillar sits at [7, 4]")
	for cell in tunnel_cells:
		check(road.get_cell_source_id(cell) == -1, "tunnel road is closed initially at %s" % cell)
		check(mountain.get_cell_source_id(cell) != -1, "tunnel wall is present initially at %s" % cell)

	# The new command is a thin alias: the same cell check and rescue animation.
	var charge_at_start: Dictionary = await game.robot_api.dispatch("robot.charge", [])
	check(charge_at_start.get("value") == false and charge_at_start.get("rescued") == false,
		"charge reports failure away from the pillar")
	check(mc_sprite.animation == &"default", "failed charge leaves the robot idle")
	var charge_with_arg: Dictionary = await game.robot_api.dispatch("robot.charge", [1])
	check(charge_with_arg.has("error"), "charge rejects arguments")
	game.mc_body.snap_to_cell(Vector2i(7, 4))
	var charge_at_pillar: Dictionary = await game.robot_api.dispatch("robot.charge", [])
	check(charge_at_pillar.get("value") == true and charge_at_pillar.get("rescued") == true,
		"charge succeeds on the pillar and returns the rescue result")
	check(mc_sprite.animation == &"happy", "charging plays the same happy robot animation as rescue")

	# Only Level 6 accepts this alias, even if called directly.
	game.level_reset()
	scene_manager.selected_level = 1
	var wrong_level: Dictionary = await game.robot_api.dispatch("robot.charge", [])
	check(wrong_level.has("error") and "NOT available" in wrong_level["error"],
		"charge is unavailable outside Level 6")
	scene_manager.selected_level = 6

	# Real player code through the worker.
	clear_run()
	level.code_text_edit.text = starter
	level.submit_button.pressed.emit()
	await wait_for_finish()
	check(not completed and not failed, "starter is only a skeleton and does not finish the level")

	game.level_reset()
	clear_run()
	level.code_text_edit.text = "robot.rescue()"
	level.submit_button.pressed.emit()
	await wait_for_finish()
	check(not completed and not failed, "old rescue command is rejected without ending the run")
	check("robot.rescue is not available in this level" in level.hint_label.text,
		"Level 6 explains that rescue is not its command")

	game.level_reset()
	clear_run()
	level.code_text_edit.text = "robot.charge()"
	level.submit_button.pressed.emit()
	await wait_for_finish()
	check(failed and not completed, "charging away from the pillar fails the level")
	check(failed_message == "Power pillar not charged!", "failure message uses charging-pillar wording")
	check(game.mc_body.get_cell() == Vector2i(0, 0), "failed charge does not move the robot")
	check(mc_sprite.animation == &"damaged", "failed charge keeps the existing damaged-robot feedback")

	game.level_reset()
	clear_run()
	level.code_text_edit.text = reference
	level.submit_button.pressed.emit()
	await wait_for_finish()
	check(completed and not failed, "reference solution completes Level 6 using goto and charge")
	check(game.mc_body.get_cell() == Vector2i(7, 4), "reference goto route ends on the power pillar")
	check(game.robot_api.steps_used == 13, "goto walks each tile and spends 13 movement steps")
	check(mc_sprite.animation == &"happy", "successful charge finishes with the charging animation")
	for cell in tunnel_cells:
		check(road.get_cell_source_id(cell) != -1, "tunnel is opened by the pressure plate at %s" % cell)
		check(mountain.get_cell_source_id(cell) == -1, "tunnel wall is removed at %s" % cell)

	game.level_reset()
	check(game.mc_body.get_cell() == Vector2i(0, 0), "reset returns robot to [0, 0]")
	check(mc_sprite.animation == &"default", "reset returns robot animation to default")
	for cell in tunnel_cells:
		check(road.get_cell_source_id(cell) == -1 and mountain.get_cell_source_id(cell) != -1,
			"reset closes the tunnel at %s" % cell)

	level.queue_free()
	await process_frame
	await process_frame
	scene_manager.selected_level = 1
	print("Level 6 goto and charge tests: %d failures" % failures)
	quit(1 if failures else 0)
