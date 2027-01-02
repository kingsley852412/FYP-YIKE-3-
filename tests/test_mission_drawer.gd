extends SceneTree
## Run with: godot --headless --path . --script tests/test_mission_drawer.gd

var failures: int = 0
var level
var game


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func wait_for_finish() -> void:
	var deadline := Time.get_ticks_msec() + 8000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not game.compiler.is_running, "program finishes within test deadline")
	if game.compiler.is_running:
		game.stop_code()
	await process_frame


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 8

	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.2).timeout
	game = level.game_map_scene
	var drawer = level.mission_drawer

	# ---- drawer placement, default state, and content -----------------------
	check(drawer.get_parent() == level, "MissionDrawer is a direct child of the Level root")
	check(drawer.z_index == 500, "MissionDrawer is above floating windows")
	check(drawer.z_index > level.code_window.z_index, "drawer z is above CodeWindow")
	check(drawer.z_index < level.confirm_modal.z_index, "drawer z is below confirmation modal")
	check(drawer.visible, "Mission bar is always visible")
	check(not drawer.is_open, "drawer is closed on level entry")
	check(not drawer.drawer_panel.visible, "drawer panel is hidden by default")
	check(drawer.chevron.text == "▴", "closed chevron points up toward the drawer")
	check(drawer.bar_label.text == "MISSION  •  Nearest Charging Pillar",
		"bar shows MISSION and the current mission title")
	check(drawer.mission_text.text == level.MISSION_TEXT[8]["body"],
		"drawer body shows the level mission text")
	check(drawer.mission_text.bbcode_enabled, "mission text uses BBCode")
	drawer.mission_text.text = level.MISSION_TEXT[10]["body"]
	await process_frame
	check(drawer.mission_text.get_parsed_text().contains("awake[i]"),
		"level 10 mission renders awake[i] literally")
	drawer.mission_text.text = level.MISSION_TEXT[11]["body"]
	await process_frame
	check(drawer.mission_text.get_parsed_text().contains("array[i]"),
		"level 11 mission renders array[i] literally")
	drawer.mission_text.text = level.MISSION_TEXT[8]["body"]
	await process_frame
	var bar_rect: Rect2 = drawer.mission_bar.get_global_rect()
	var level_rect: Rect2 = level.get_global_rect()
	check(level_rect.encloses(bar_rect), "mission bar sits inside the Level")
	check(bar_rect.position.y > level.size.y - 48.0 and bar_rect.end.y > level.size.y - 48.0,
		"mission bar sits at the bottom of the Level")
	var expected_panel_height := floorf(level.size.y * drawer.max_height_ratio)
	check(is_equal_approx(drawer.drawer_panel.size.y, expected_panel_height),
		"drawer panel is about 45 percent of the Level height")
	check(not drawer.drawer_panel.get_global_rect().intersects(level_rect),
		"closed drawer panel is below the visible Level")
	var drawer_style := drawer.drawer_panel.get_theme_stylebox("panel") as StyleBoxFlat
	check(drawer_style.corner_radius_top_left > 0 and drawer_style.corner_radius_top_right > 0
		and drawer_style.corner_radius_bottom_left == 0 and drawer_style.corner_radius_bottom_right == 0,
		"drawer is turned upside down with rounded corners at the top")
	check(drawer_style.border_width_top > 0 and drawer_style.border_width_bottom == 0,
		"drawer border is on its top edge")

	# ---- hint window hidden by default, toggle still works ------------------
	check(not level.hint_window.visible, "HintWindow is hidden on level entry")
	level._on_toggle_hint_button_pressed()
	check(level.hint_window.visible, "sidebar Hint toggle still opens the HintWindow")
	level._on_toggle_hint_button_pressed()
	check(not level.hint_window.visible, "sidebar Hint toggle closes the HintWindow again")

	# ---- code errors and warnings auto-show the hint window -----------------
	level._on_code_error(1)
	check(level.hint_window.visible, "code_error auto-shows the HintWindow")
	level.hint_window.hide()
	level._on_warning_raised("Bumped Into Wall!")
	check(level.hint_window.visible, "warning_raised auto-shows the HintWindow")
	check(level.hint_label.text == "Bumped Into Wall!", "warning text reaches the HintLabel")
	level.hint_window.hide()

	# ---- open / close animation ---------------------------------------------
	drawer.mission_bar.pressed.emit()
	check(drawer.is_open and drawer.drawer_panel.visible, "pressing Mission bar opens drawer")
	check(drawer.chevron.text == "▾", "open chevron points down toward closing")
	await create_timer(drawer.slide_duration + 0.12).timeout
	var open_top: float = level.size.y - expected_panel_height
	check(is_equal_approx(drawer.drawer_panel.position.y, open_top), "open drawer slides up fully into view")
	check(is_equal_approx(drawer.drawer_panel.get_global_rect().end.y, level_rect.end.y),
		"open drawer is attached to the bottom edge")
	check(drawer.mission_bar.visible, "Mission bar remains visible while open")
	drawer.mission_bar.pressed.emit()
	check(not drawer.is_open, "pressing Mission bar again starts closing")
	check(drawer.chevron.text == "▴", "closing chevron points up")
	await create_timer(drawer.slide_duration + 0.12).timeout
	check(not drawer.drawer_panel.visible, "closed drawer is hidden after the slide")

	# ---- Submit auto-collapses drawer ---------------------------------------
	drawer.open()
	check(drawer.is_open, "drawer opened for submit-collapse test")
	level.code_text_edit.text = "# no-op"
	level.submit_button.pressed.emit()
	check(not drawer.is_open, "Submit starts closing the drawer")
	await wait_for_finish()
	await create_timer(drawer.slide_duration + 0.12).timeout
	check(not drawer.drawer_panel.visible, "Submit leaves the drawer collapsed")
	check(not level.hint_window.visible, "a normal program finish leaves the HintWindow hidden")

	# ---- mission text exists for every implemented level --------------------
	for level_number in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23]:
		check(level.MISSION_TEXT.has(level_number), "mission text exists for level %d" % level_number)
		if level.MISSION_TEXT.has(level_number):
			check(not str(level.MISSION_TEXT[level_number].get("title", "")).is_empty(),
				"mission title is non-empty for level %d" % level_number)
			check(not str(level.MISSION_TEXT[level_number].get("body", "")).is_empty(),
				"mission body is non-empty for level %d" % level_number)

	level.queue_free()
	await process_frame
	await process_frame
	scene_manager.selected_level = 1
	scene_manager.debug_mode = false

	print("Mission drawer tests: %d failures" % failures)
	quit(1 if failures else 0)
