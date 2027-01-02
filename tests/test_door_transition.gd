extends SceneTree
## Checks which scene changes play the door animation.

var failures := 0
var manager


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)


func open_scene(path: String) -> void:
	change_scene_to_file(path)
	await scene_changed
	await process_frame


func _run() -> void:
	manager = root.get_node("SceneManager")
	await open_scene("res://start_menu.tscn")

	# Settings and Back use an immediate scene change.
	current_scene.settings()
	check(manager.is_transitioning, "settings transition starts")
	check(not manager.transition_layer.visible, "settings does not use the doors")
	await manager.scene_changed
	check(current_scene.scene_file_path == "res://settings.tscn", "settings opens")
	current_scene.back_button.pressed.emit()
	check(not manager.transition_layer.visible, "leaving settings does not use the doors")
	await manager.scene_changed
	check(current_scene.scene_file_path == "res://start_menu.tscn", "Back returns to the title")

	# Entering the level menu plays the doors; going back to the title is immediate.
	current_scene.start_game()
	check(manager.transition_layer.visible, "title to level select closes the doors")
	await manager.scene_changed
	check(current_scene.scene_file_path == "res://level_select_menu.tscn", "level select opens")
	check(not manager.transition_layer.visible, "doors reopen after level select loads")

	# Picking a level, Next and leaving a level animate.
	current_scene._on_level_button_pressed(1)
	check(manager.transition_layer.visible, "level select to level closes the doors")
	await manager.scene_changed
	check(current_scene.level_number == 1, "level 1 opens")
	check(not manager.transition_layer.visible, "doors reopen after level 1 loads")

	current_scene._on_confirmation_modal_confirmed(true)
	check(manager.transition_layer.visible, "Next closes the doors")
	await manager.scene_changed
	check(current_scene.level_number == 2, "Next opens level 2")
	check(not manager.transition_layer.visible, "doors reopen after Next loads")

	current_scene._leave_level()
	check(manager.transition_layer.visible, "leaving a level closes the doors")
	await manager.scene_changed
	check(current_scene.scene_file_path == "res://level_select_menu.tscn", "leaving returns to level select")
	check(not manager.transition_layer.visible, "doors reopen after returning to level select")

	current_scene.back_button.pressed.emit()
	check(not manager.transition_layer.visible, "level select Back does not use the doors")
	await manager.scene_changed
	check(current_scene.scene_file_path == "res://start_menu.tscn", "Back returns to the title")

	print("Door transition tests: %d failures" % failures)
	quit(1 if failures else 0)
