extends SceneTree
## Run with: godot --headless --path . --script tests/test_api_guide.gd

const Catalog = preload("res://level_catalog.gd")
const EXPECTED_HELPERS := [
	"l2_distance(point_a, point_b)",
	"power_heap.pop()",
	"power_heap.push(value)",
	"q.dequeue()",
	"q.enqueue(value)",
	"q.front()",
]

var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func _wait_for_finish(game) -> void:
	var deadline := Time.get_ticks_msec() + 8000
	while game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not game.compiler.is_running, "program finishes within test deadline")
	if game.compiler.is_running:
		game.stop_code()
	await process_frame


func _click_at(position: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	Input.parse_input_event(motion)
	await process_frame
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = position
	press.global_position = position
	Input.parse_input_event(press)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = position
	release.global_position = position
	Input.parse_input_event(release)
	await process_frame


func _run() -> void:
	# ---- every implemented level has a complete, consistent guide --------
	var documented_helpers: Array = []
	for level_number in range(1, 24):
		check(Catalog.LEVELS.has(level_number), "catalog lists level %d" % level_number)
		var script: Script = load(Catalog.LEVELS[level_number]["script"])
		check(script != null, "level %d script loads for API inspection" % level_number)
		if script == null:
			continue
		var constants := script.get_script_constant_map()
		check(constants.has("ALLOWED_CALLS"), "level %d declares its wire allowlist" % level_number)
		check(constants.has("API_GUIDE"), "level %d declares an API guide" % level_number)
		var allowed: Array = constants.get("ALLOWED_CALLS", [])
		var guide: Array = constants.get("API_GUIDE", [])
		check(not guide.is_empty(), "level %d documents at least one API entry" % level_number)
		var seen_signatures: Array = []
		var seen_rpcs: Array = []
		for raw_entry in guide:
			check(raw_entry is Dictionary, "level %d guide entries are dictionaries" % level_number)
			if not raw_entry is Dictionary:
				continue
			var entry: Dictionary = raw_entry
			var signature := str(entry.get("signature", "")).strip_edges()
			var description := str(entry.get("description", "")).strip_edges()
			check(not signature.is_empty(), "level %d guide signature is non-empty" % level_number)
			check(not description.is_empty(), "level %d documents %s" % [level_number, signature])
			check(not signature in seen_signatures, "level %d documents %s once" % [level_number, signature])
			seen_signatures.append(signature)
			if entry.has("returns"):
				check(not str(entry["returns"]).strip_edges().is_empty(),
					"level %d has no empty Returns text for %s" % [level_number, signature])
			check(not signature.contains("_wait") and not signature.contains("__getitem__"),
				"level %d guide hides internal transport %s" % [level_number, signature])
			var has_rpc := entry.has("rpc")
			var is_helper: bool = entry.get("helper", false) == true
			check(has_rpc != is_helper, "level %d entry %s is exactly one of rpc/helper" % [level_number, signature])
			if has_rpc:
				var rpc := str(entry["rpc"])
				check(rpc in allowed, "level %d documents only allowed RPC %s" % [level_number, rpc])
				check(not rpc in seen_rpcs, "level %d documents RPC %s once" % [level_number, rpc])
				seen_rpcs.append(rpc)
			elif is_helper:
				documented_helpers.append(signature)
		if level_number == 22:
			# Level 22 intentionally exposes the distance formula as a Python
			# helper; the drawer must show it even though it is not an RPC.
			check(documented_helpers.has("l2_distance(point_a, point_b)"),
				"level 22 documents its pure-Python distance helper")
	var expected_helpers: Array = EXPECTED_HELPERS.duplicate()
	documented_helpers.sort()
	expected_helpers.sort()
	check(documented_helpers == expected_helpers, "the guide marks exactly the intended Python-only helpers")

	# ---- the guide drawer on a real level ---------------------------------
	root.size = Vector2i(1152, 648)
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 8
	var level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.2).timeout
	var game = level.game_map_scene
	var guide = level.api_guide_drawer
	var mission = level.mission_drawer
	var pages: Array = game.get_api_guide()
	var level_rect: Rect2 = level.get_global_rect()

	check(guide.get_parent() == level, "ApiGuideDrawer is a direct child of the Level root")
	check(guide.z_index > level.code_window.z_index, "API guide is above the code window")
	check(guide.z_index < level.confirm_modal.z_index, "API guide is below confirmation modals")
	check(guide.guide_bar.z_index > 0 and mission.mission_bar.z_index > 0,
		"both bottom bars draw above their open drawer panels")
	check(guide.visible, "API bar is visible when the level has a guide")
	check(not guide.is_open and not guide.drawer_panel.visible, "API drawer is closed on level entry")
	check(guide.chevron.text == "▴", "closed API bar chevron points up toward the drawer")
	check(guide.bar_label.text == "API GUIDE", "API bar has its own clear label")
	check(guide.pages == pages, "the drawer receives the current map script's ordered API pages")
	check(pages.size() == 7, "level 8 exposes all seven useful APIs, including goto")
	var guide_bar_rect: Rect2 = guide.guide_bar.get_global_rect()
	check(level_rect.encloses(guide_bar_rect), "API bar sits inside the Level")
	check(guide_bar_rect.end.y > level_rect.end.y - 48.0, "API bar sits at the bottom of the Level")
	check(not guide_bar_rect.intersects(mission.mission_bar.get_global_rect()),
		"API bar sits beside the Mission bar without overlapping it")
	check(not guide.drawer_panel.get_global_rect().intersects(level_rect),
		"closed API drawer panel is below the visible Level")

	# First page content and the full cyclic sequence.
	check(guide.counter_label.text == "FUNCTION  1 / %d" % pages.size(), "first API page has a counter")
	check(guide.signature_label.text == str(pages[0]["signature"]), "first API signature is shown")
	check(guide.description_label.text == str(pages[0]["description"]), "first API description is shown")
	check(guide.returns_label.visible and guide.returns_label.text == "Returns: " + str(pages[0]["returns"]),
		"API return value is shown when documented")
	check(guide.page_label.text == "1 / %d" % pages.size(), "navigation starts on page 1")
	check(not guide.previous_button.disabled and not guide.next_button.disabled,
		"both navigation buttons work when there are several pages")

	guide.guide_bar.pressed.emit()
	check(guide.is_open and guide.drawer_panel.visible, "pressing API GUIDE opens its drawer")
	check(guide.chevron.text == "▾", "open API bar chevron points down toward closing")
	await create_timer(guide.slide_duration + 0.12).timeout
	var expected_top: float = level.size.y - floorf(level.size.y * guide.max_height_ratio)
	check(is_equal_approx(guide.drawer_panel.position.y, expected_top),
		"API drawer slides up fully into view")
	check(is_equal_approx(guide.drawer_panel.get_global_rect().end.y, level_rect.end.y),
		"open API drawer is attached to the bottom edge")
	check(mission.mission_bar.visible and mission.mission_bar.get_global_rect().end.y <= level_rect.end.y,
		"Mission bar stays visible above the open API drawer")

	for page_index in range(1, pages.size()):
		guide.next_button.pressed.emit()
		check(guide.current_page == page_index, "Next advances to API page %d" % (page_index + 1))
		check(guide.signature_label.text == str(pages[page_index]["signature"]),
			"page %d shows its own signature" % (page_index + 1))
		check(guide.description_label.text == str(pages[page_index]["description"]),
			"page %d shows its own description" % (page_index + 1))
		var returns_text := str(pages[page_index].get("returns", ""))
		check(guide.returns_label.visible == not returns_text.is_empty(),
			"page %d shows Returns only when documented" % (page_index + 1))
		check(guide.counter_label.text == "FUNCTION  %d / %d" % [page_index + 1, pages.size()],
			"page %d updates the counter" % (page_index + 1))
	guide.next_button.pressed.emit()
	check(guide.current_page == 0 and guide.signature_label.text == str(pages[0]["signature"]),
		"Next wraps from the last API page to the first")
	guide.previous_button.pressed.emit()
	var last_index: int = pages.size() - 1
	check(guide.current_page == last_index and guide.signature_label.text == str(pages[last_index]["signature"]),
		"Previous wraps from the first API page to the last")
	check(guide.page_label.text == "%d / %d" % [pages.size(), pages.size()], "page counter updates on last page")
	guide.previous_button.pressed.emit()
	check(guide.current_page == last_index - 1, "Previous moves back one page at a time")
	guide.previous_button.pressed.emit()
	check(guide.current_page == last_index - 2, "Previous can keep moving backward")

	# ---- Mission and API guide stay mutually exclusive --------------------
	await _click_at(mission.mission_bar.get_global_rect().get_center())
	check(not guide.is_open, "opening Mission starts closing the API drawer")
	check(mission.is_open, "Mission opens normally beside the API bar")
	await create_timer(maxf(guide.slide_duration, mission.slide_duration) + 0.12).timeout
	check(not guide.drawer_panel.visible, "API drawer is hidden after Mission takes over")
	check(mission.drawer_panel.visible, "Mission drawer remains visible")
	guide.open()
	check(guide.is_open and not mission.is_open, "opening API guide starts closing Mission")
	await create_timer(maxf(guide.slide_duration, mission.slide_duration) + 0.12).timeout
	check(not mission.drawer_panel.visible, "Mission drawer is hidden after API guide takes over")
	check(guide.drawer_panel.visible, "API drawer remains visible")

	guide.guide_bar.pressed.emit()
	check(not guide.is_open and guide.chevron.text == "▴", "pressing API GUIDE again starts closing")
	await create_timer(guide.slide_duration + 0.12).timeout
	check(not guide.drawer_panel.visible, "closed API drawer is hidden after sliding down")

	# Starting a run collapses the guide just like Mission.
	guide.open()
	check(guide.is_open, "API drawer opens for the Submit-collapse check")
	level.code_text_edit.text = "# no-op"
	level.submit_button.pressed.emit()
	check(not guide.is_open, "Submit starts closing the API drawer")
	await _wait_for_finish(game)
	await create_timer(guide.slide_duration + 0.12).timeout
	check(not guide.drawer_panel.visible, "Submit leaves the API drawer collapsed")

	# A one-page guide must not allow navigation to empty pages.
	guide.set_guide([pages[0]])
	check(guide.pages.size() == 1 and guide.current_page == 0, "setting a one-page guide resets to page 1")
	check(guide.previous_button.disabled and guide.next_button.disabled,
		"single-page API guide disables Previous and Next")
	guide.show_next()
	check(guide.current_page == 0 and guide.signature_label.text == str(pages[0]["signature"]),
		"single-page API guide stays on its page")

	level.queue_free()
	await process_frame
	await process_frame
	print("API guide tests: %d failures" % failures)
	quit(1 if failures else 0)
