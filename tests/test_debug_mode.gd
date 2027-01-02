extends SceneTree
## Run with: godot --headless --path . --script tests/test_debug_mode.gd

var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 1

	# ---- Normal mode: player starter code and plain level title ---------------
	var level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.2).timeout
	check(level.title_label.text == "Level 1", "normal mode title has no debug marker")
	check(level.code_text_edit.text == level.DEFAULT_CODE_TEXT[1].replace("\r\n", "\n"), "normal mode loads DEFAULT_CODE_TEXT")

	# ---- Settings CheckButton toggles SceneManager.debug_mode ----------------
	level.queue_free()
	await process_frame
	await process_frame
	var settings = load("res://settings.tscn").instantiate()
	root.add_child(settings)
	await process_frame
	await process_frame
	var debug_check = settings.get_node("VBoxContainer/VBoxContainer/DebugModeCheckButton") as CheckButton
	check(debug_check != null, "settings scene has the Debug Mode CheckButton")
	check(debug_check.button_pressed == false, "CheckButton starts unchecked")
	debug_check.button_pressed = true
	await process_frame
	check(scene_manager.debug_mode == true, "toggling CheckButton ON sets SceneManager.debug_mode")

	# ---- Debug mode: answer code, [debug] title, and Reset Code --------------
	scene_manager.selected_level = 7
	var debug_level = load("res://level.tscn").instantiate()
	root.add_child(debug_level)
	await process_frame
	await process_frame
	await create_timer(0.2).timeout
	check(debug_level.title_label.text == "Level 7 [debug]", "debug mode adds [debug] to the title")
	check(debug_level.code_text_edit.text == debug_level.DEBUG_CODE_TEXT[7].replace("\r\n", "\n"),
		"debug mode loads DEBUG_CODE_TEXT")
	check(debug_level.code_text_edit.text != debug_level.DEFAULT_CODE_TEXT[7],
		"debug answer differs from the player starter code")
	debug_level.code_text_edit.text = "changed by the player"
	debug_level.reset_code_button.pressed.emit()
	await process_frame
	check(debug_level.code_text_edit.text == debug_level.DEBUG_CODE_TEXT[7].replace("\r\n", "\n"),
		"Reset Code reloads the debug answer while debug mode is ON")

	# ---- Toggle OFF: default code selected again -----------------------------
	debug_check.button_pressed = false
	await process_frame
	check(scene_manager.debug_mode == false, "toggling CheckButton OFF clears SceneManager.debug_mode")
	debug_level.reset_code_button.pressed.emit()
	await process_frame
	check(debug_level.code_text_edit.text == debug_level.DEFAULT_CODE_TEXT[7].replace("\r\n", "\n"),
		"Reset Code reloads player starter code after debug mode is OFF")

	# ---- Answer coverage and untouched groupmate levels ----------------------
	for level_number in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 22, 23]:
		check(debug_level.DEBUG_CODE_TEXT.has(level_number),
			"debug answers exist for level %d" % level_number)
		check(debug_level.DEFAULT_CODE_TEXT.has(level_number),
			"default player code exists for level %d" % level_number)
	check(not debug_level.DEBUG_CODE_TEXT.has(20), "level 20 has no debug answer override")
	check(not debug_level.DEBUG_CODE_TEXT.has(21), "level 21 has no debug answer override")
	check(debug_level.DEFAULT_CODE_TEXT[20].contains("MAZE EXPLORATION"),
		"level 20 starter code is untouched")
	check(debug_level.DEFAULT_CODE_TEXT[21].contains("TURN-BASED ENEMY"),
		"level 21 starter code is untouched")

	# ---- Tailored hints exist for the rewritten starter levels ---------------
	for level_number in [6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 22, 23]:
		scene_manager.selected_level = level_number
		var hint_level = load("res://level.tscn").instantiate()
		root.add_child(hint_level)
		await process_frame
		await process_frame
		await create_timer(0.2).timeout
		check(hint_level.game_map_scene.hints.size() >= 4,
			"level %d has multiple tailored hints" % level_number)
		hint_level.queue_free()
		await process_frame
		await process_frame

	settings.queue_free()
	debug_level.queue_free()
	await process_frame
	await process_frame
	scene_manager.debug_mode = false
	scene_manager.selected_level = 1
	print("Debug mode tests: %d failures" % failures)
	quit(1 if failures else 0)
