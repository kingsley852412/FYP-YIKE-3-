extends SceneTree
## Regression checks for the approved level-order change:
## 11 Linear Search, 12 Bubble Sort, 13 Binary Search, 14 Tower of Hanoi,
## 15 Quick Sort, 16 Break the Walls.

var failures: int = 0
const Catalog = preload("res://level_catalog.gd")


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false

	var expected := {
		12: ["Bubble Sort", "game_map_scene_search_sort.tscn", "game_map_scene_bubble_sort.gd", "bubble sort"],
		13: ["Binary Search", "game_map_scene_search_sort.tscn", "game_map_scene_binary_search.gd", "binary_search"],
		14: ["Tower of Hanoi", "game_map_scene_hanoi_tower.tscn", "game_map_scene_hanoi_tower.gd", "recursive hanoi"],
		15: ["Quick Sort", "game_map_scene_search_sort.tscn", "game_map_scene_quick_sort.gd", "quick sort"],
		16: ["Break the Walls", "game_map_scene_search_sort.tscn", "game_map_scene_min_subarray.gd", "break all four walls"],
	}

	for level_number in expected:
		scene_manager.selected_level = level_number
		var level = load("res://level.tscn").instantiate()
		root.add_child(level)
		await process_frame
		await process_frame
		await create_timer(0.2).timeout

		var info: Array = expected[level_number]
		check(level.title_label.text == "Level %d" % level_number,
			"level %d loads with the correct title" % level_number)
		check(level.MISSION_TEXT[level_number]["title"] == info[0],
			"level %d has the expected mission title" % level_number)
		check(Catalog.LEVELS[level_number].scene.ends_with(info[1]),
			"level %d points to the expected scene" % level_number)
		check(Catalog.LEVELS[level_number].script.ends_with(info[2]),
			"level %d points to the expected script" % level_number)
		check(level.game_map_scene.get_script().resource_path.ends_with(info[2]),
			"level %d actually loads the expected GameMapScene script" % level_number)
		check(level.DEFAULT_CODE_TEXT[level_number].to_lower().contains(info[3]),
			"level %d default code belongs to the expected topic" % level_number)
		check(level.DEBUG_CODE_TEXT.has(level_number),
			"level %d still has its debug answer" % level_number)

		if level_number == 12:
			check(level.DEBUG_CODE_TEXT[12].contains("def bubble_sort"), "12 has Bubble Sort debug code")
		elif level_number == 13:
			check(level.DEBUG_CODE_TEXT[13].contains("def binary_search"), "13 has Binary Search debug code")
		elif level_number == 14:
			check(level.DEBUG_CODE_TEXT[14].contains("def hanoi"), "14 has Hanoi debug code")
		elif level_number == 15:
			check(level.DEBUG_CODE_TEXT[15].contains("def quick_sort"), "15 has Quick Sort debug code")
		elif level_number == 16:
			check(level.DEBUG_CODE_TEXT[16].contains("# Break the Walls!"), "16 has Break the Walls debug code")
			check(level.game_map_scene.mc_body.get_cell() == Vector2i(1, 3),
				"16 uses the outer spawn for the wall-breaking map")
		elif level_number in [12, 13, 15]:
			pass

		if level_number in [12, 13, 15]:
			check(level.game_map_scene.mc_body.get_cell() == Vector2i(5, 3),
				"search/sort level %d keeps its central spawn" % level_number)

		level.queue_free()
		await process_frame
		await process_frame

	# 5-7 deliberately remain Minimum Steps -> Exploding Wall -> Multiple Collection.
	check(Catalog.LEVELS[5].script.ends_with("game_map_scene_minimum_step.gd"), "5 is Minimum Steps")
	check(Catalog.LEVELS[6].script.ends_with("game_map_scene_exploding_wall.gd"), "6 is Exploding Wall")
	check(Catalog.LEVELS[7].script.ends_with("game_map_scene_multiple_collection.gd"), "7 is Multiple Collection")
	check(Catalog.LEVELS[11].script.ends_with("game_map_scene_linear_search.gd"), "11 remains Linear Search")
	check(Catalog.LEVELS[17].script.ends_with("game_map_scene_k_queen.gd"), "17 remains K-Queens")
	check(Catalog.LEVELS[18].script.ends_with("game_map_scene_power_merge.gd"), "18 remains Power Cell Merge")
	check(Catalog.LEVELS[19].script.ends_with("game_map_scene_hazard_bloom.gd"), "19 remains Hazard Bloom")
	check(Catalog.LEVELS[22].script.ends_with("game_map_scene_knn.gd"), "22 remains Nearest Echoes")

	scene_manager.selected_level = 1
	print("Level order tests: %d failures" % failures)
	quit(1 if failures else 0)
