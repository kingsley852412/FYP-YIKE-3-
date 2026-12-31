extends SceneTree
## Real campaign flow, menus, game scenes and Python worker. No player save is used.

const Catalog = preload("res://level_catalog.gd")
const MAZE_SOLUTION := """
visited = set()

def explore():
    x, y = robot.position
    visited.add((x, y))
    view = robot.scan()
    for name, dx, dy, go, back in [
        ("up", 0, -1, robot.move_up, robot.move_down),
        ("right", 1, 0, robot.move_right, robot.move_left),
        ("down", 0, 1, robot.move_down, robot.move_up),
        ("left", -1, 0, robot.move_left, robot.move_right)
    ]:
        if view[name] != "wall" and (x + dx, y + dy) not in visited:
            go()
            explore()
            back()
            if robot.exit_unlocked:
                break

explore()
"""
var failures := 0
var wins := 0
var losses := 0
var manager
var level
var game


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)


func open_level(number: int) -> void:
	manager.selected_level = number
	change_scene_to_file("res://level.tscn")
	await scene_changed
	for i in 4:
		await process_frame
	level = current_scene
	game = level.game_map_scene
	game.level_completed.connect(func(): wins += 1)
	game.level_failed.connect(func(_reason): losses += 1)
	check(level.level_number == number, "level %d loads" % number)
	check(level.MISSION_TEXT.has(number) and level.DEFAULT_CODE_TEXT.has(number), "mission and starter present")
	var board: Rect2 = game.transform * level._board_bounds
	check(board.has_area() and Rect2(Vector2.ZERO, level.panel.size).encloses(board), "board fits level %d" % number)
	var screen_board: Rect2 = level.panel.get_global_transform() * board
	for window in [level.code_window, level.output_window]:
		check(not window.get_global_rect().intersects(screen_board), "default window clears board %d" % number)
	level.hint_window.show()
	await process_frame
	for window in [level.output_window, level.hint_window, level.code_window]:
		check(level.get_global_rect().encloses(window.get_global_rect()), "%s fits level %d" % [window.name, number])
	check(not level.output_window.get_global_rect().intersects(level.hint_window.get_global_rect()), "hints clear the output")
	level.hint_window.hide()


func run_code(source: String) -> void:
	wins = 0
	losses = 0
	level.code_text_edit.text = source
	level.submit_button.pressed.emit()
	var deadline := Time.get_ticks_msec() + 30000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	if game.compiler.is_running:
		game.stop_code()
		check(false, "worker finished within 30 seconds")
	await process_frame


func test_menu() -> void:
	change_scene_to_file("res://level_select_menu.tscn")
	await scene_changed
	for i in 4:
		await process_frame
	var menu = current_scene
	for n in range(1, 31):
		var button := current_scene.find_child("LevelButton%d" % n, true, false)
		check((button != null) == Catalog.LEVELS.has(n), "menu matches catalog %d" % n)
	check(Catalog.next_after(17) == 20 and Catalog.next_after(20) == 21, "gap skipped")
	check(Catalog.next_after(21) == 0, "final mission has no next level")
	manager.goto_level(18)
	check(not manager.is_transitioning and manager.selected_level == 1, "invalid level ignored")
	menu._show_page(1)
	await create_timer(0.1).timeout
	menu._show_page(0)
	await create_timer(0.52).timeout
	var background = menu.background_image_nodes[0]
	check(background.visible and is_equal_approx(background.modulate.a, 1.0), "rapid page changes keep backdrop")


func _run() -> void:
	manager = root.get_node("SceneManager")
	manager.debug_mode = false
	manager.selected_level = 1
	await test_menu()
	Engine.time_scale = 8.0
	seed(8291)
	for number: int in Catalog.LEVELS:
		await open_level(number)
		match number:
			1:
				var source := "robot.move_right()\nrobot.rescue()"
				await run_code(source)
				await create_timer(1.3).timeout
				check(losses == 1 and level.retry_modal.visible, "wrong rescue shows Retry")
				level.retry_modal.retry_button.pressed.emit()
				check(game.mc_body.get_cell() == Vector2i.ZERO, "Retry restores start")
				check(level.code_window.visible and level.code_text_edit.text == source, "Retry keeps player code")
				level.exit_button.pressed.emit()
				await manager.scene_changed
				await open_level(1)
				level.reset_code_button.pressed.emit()
				await run_code(level.DEBUG_CODE_TEXT[1])
				await run_code("print(1)")
				await create_timer(1.2).timeout
				check(not level.confirm_modal.visible, "old delayed result ignored")
			3, 15:
				await run_code(level.DEBUG_CODE_TEXT[number])
				check(wins == 1, "reference code has valid indentation")
			4:
				var cell: Vector2i = game.target_body.get_cell()
				await run_code("print(robot.target_position)")
				check(cell == game.target_body.get_cell() and str(cell) == level.output_text.text.strip_edges(), "target matches displayed cell")
				await run_code(level.DEBUG_CODE_TEXT[4])
				check(wins == 1, "exploration is solvable")
			6:
				await run_code(level.DEBUG_CODE_TEXT[6])
				check(wins == 1, "switch opens tunnel")
				game.restart_attempt()
				check(game.road_tile_map_layer.get_cell_source_id(Vector2i(4, 3)) == -1, "retry blocks tunnel")
				level.reset_button.pressed.emit()
				check(level.reset_transition_running and level.submit_button.disabled, "transition locks Submit")
				await create_timer(2.3).timeout
				check(not level.reset_transition_running and not level.submit_button.disabled, "reset restores input")
			7:
				var coords: Array = game.target_coordinates.duplicate()
				await run_code(level.DEBUG_CODE_TEXT[7] + "\nrobot.collect()")
				check(wins == 1 and losses == 0, "last battery ends execution once")
				check(coords == game.target_coordinates, "submission keeps battery coordinates")
			8:
				var pillars: Array = game.pillar_coordinates.duplicate()
				await run_code("print(pillars)")
				check(pillars == game.pillar_coordinates, "pillar placement preserved")
			9:
				var fee: int = game.target_amount
				await run_code("robot.insert_coin(1)")
				check(fee == game.target_amount and game.paid_amount == 1, "displayed fee used")
				game.restart_attempt()
				check(fee == game.target_amount and game.paid_amount == 0, "retry restores payment")
			11, 12:
				var board: Array = game.array_values.duplicate()
				if number == 12:
					await run_code("list(array)")
					check(wins == 0 and "Read limit" in level.hint_label.text, "copying respects the read limit")
				var wrong := (int(game.robot_api.answer[0]) + 1) % board.size()
				await run_code("robot.submit(%d)\nrobot.submit(%d)" % [wrong, game.robot_api.answer[0]])
				check(wins == 0 and losses == 1, "wrong answer ends the attempt")
				await run_code(level.DEBUG_CODE_TEXT[number] + "\nrobot.submit(-1)")
				check(wins == 1 and losses == 0, "accepted answer ends execution exactly once")
				check(board == game.array_values and game.robot_api.array_access_used > 0, "same board and counted reads")
				check(game.robot_api.array_access_used <= game.robot_api.max_array_access, "search stays within budget")
			13, 14:
				var board: Array = game.array_values.duplicate()
				await run_code("sorted(array)")
				for i in 4:
					await process_frame
				check(level.hint_label.size.y <= level.hint_scroll.size.y, "common Python error fits the default window")
				check(not level.hint_button.get_global_rect().intersects(level.hint_scroll.get_global_rect()), "button clears error text")
				await run_code("array.swap(0, 1)")
				check(game.array_values != board, "swap changes board")
				await run_code("pass")
				check(game.array_values == board, "next submission restores unsorted input")
			16:
				level.code_text_edit.text = "tower.move(0, 2)"
				level.submit_button.pressed.emit()
				var deadline := Time.get_ticks_msec() + 4000
				while game.compiler.is_running and game.disk_tween == null and Time.get_ticks_msec() < deadline:
					await process_frame
				check(game.disk_tween != null, "tower move started")
				level.stop_button.pressed.emit()
				check(game.disk_tween == null and game._hanoi_pegs[2].is_empty(), "stop cancels pending disk")
				check(game.disk_nodes[0].position == game._grid_position(0, game.num_disks - 1), "no floating disk after Stop")
				await run_code("tower.move(0, 2)")
				check(game._hanoi_pegs[2] == [0], "tower accepts new move after Stop")
			17:
				game.position += Vector2(9, 13)
				game.scale = Vector2.ONE * 0.85
				await run_code("board.place(1, 3)")
				check(game.target_bodies.size() == 1 and game.target_bodies[0].get_cell() == Vector2i(3, 1), "queen follows camera")
				check(game.placed_queens[0] == Vector2i(3, 1), "row then column")
				await run_code(level.DEBUG_CODE_TEXT[17])
				await create_timer(1.3).timeout
				check(wins == 1 and level.confirm_modal.visible, "queens solved")
				level.confirm_modal.confirm_button.pressed.emit()
				await manager.scene_changed
				check(manager.selected_level == 20 and current_scene.game_map_scene != null, "Next loads the maze")
			20:
				var maze_seed: int = game.maze_seed
				await run_code("print('player code')")
				check(wins == 0 and level.output_text.text.strip_edges() == "player code", "player controls maze")
				check(maze_seed == game.maze_seed, "same maze on submission")
				game.mc_body.movement_delay = 0.015
				await run_code(MAZE_SOLUTION)
				check(wins == 1 and game.mc_body.get_cell() == game.start_cell, "real player DFS wins at the exit")
				game.level_reset()
				check(maze_seed != game.maze_seed, "explicit Reset generates a new maze")
			21:
				await run_code("for i in range(2):\n    robot.move_down()\nfor i in range(4):\n    robot.move_right()")
				await create_timer(1.3).timeout
				check(wins == 1 and game.turn_number == 6, "winning move counted")
				check(level.confirm_modal.confirm_button.text == "Level Select", "final action clearly labelled")
				level.confirm_modal.confirm_button.pressed.emit()
				await manager.scene_changed
				check(current_scene.current_page == 2, "last level returns to Hard (level %d, page %d)" % [manager.selected_level, current_scene.current_page])
		print("Checked level ", number)
	print("Campaign tests: %d failures" % failures)
	quit(1 if failures else 0)
