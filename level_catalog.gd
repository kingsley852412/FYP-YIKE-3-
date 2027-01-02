extends RefCounted
## Stable mission IDs are shared by the picker, loader and next-level action.
## Do not register placeholders. Several array challenges share a scene.
const LEVELS := {
	1: {
		"scene": "res://game_map_scenes/game_map_scene_level1.tscn",
		"script": "res://game_map_script/game_map_scene_level_1.gd",
	},
	2: {
		"scene": "res://game_map_scenes/game_map_scene_var_arithemetic.tscn",
		"script": "res://game_map_script/game_map_scene_var_arithmetic.gd",
	},
	3: {
		"scene": "res://game_map_scenes/game_map_scene_if_else.tscn",
		"script": "res://game_map_script/game_map_scene_if_else.gd",
	},
	4: {
		"scene": "res://game_map_scenes/game_map_scene_mist_search.tscn",
		"script": "res://game_map_script/game_map_scene_mist_search.gd",
	},
	5: {
		"scene": "res://game_map_scenes/game_map_scene_minimum_step.tscn",
		"script": "res://game_map_script/game_map_scene_minimum_step.gd",
	},
	6: {
		"scene": "res://game_map_scenes/game_map_scene_exploding_wall.tscn",
		"script": "res://game_map_script/game_map_scene_exploding_wall.gd",
	},
	7: {
		"scene": "res://game_map_scenes/game_map_scene_multiple_collection.tscn",
		"script": "res://game_map_script/game_map_scene_multiple_collection.gd",
	},
	8: {
		"scene": "res://game_map_scenes/game_map_scene_closest_pillar.tscn",
		"script": "res://game_map_script/game_map_scene_closest_pillar.gd",
	},
	9: {
		"scene": "res://game_map_scenes/game_map_scene_charge_tokens.tscn",
		"script": "res://game_map_script/game_map_scene_charge_tokens.gd",
	},
	10: {
		"scene": "res://game_map_scenes/game_map_scene_boss_1_sneak.tscn",
		"script": "res://game_map_script/game_map_scene_boss_1_sneak.gd",
	},
	11: {
		"scene": "res://game_map_scenes/game_map_scene_search_sort.tscn",
		"script": "res://game_map_script/game_map_scene_linear_search.gd",
	},
	12: {
		"scene": "res://game_map_scenes/game_map_scene_search_sort.tscn",
		"script": "res://game_map_script/game_map_scene_bubble_sort.gd",
	},
	13: {
		"scene": "res://game_map_scenes/game_map_scene_search_sort.tscn",
		"script": "res://game_map_script/game_map_scene_binary_search.gd",
	},
	14: {
		"scene": "res://game_map_scenes/game_map_scene_hanoi_tower.tscn",
		"script": "res://game_map_script/game_map_scene_hanoi_tower.gd",
	},
	15: {
		"scene": "res://game_map_scenes/game_map_scene_search_sort.tscn",
		"script": "res://game_map_script/game_map_scene_quick_sort.gd",
	},
	16: {
		"scene": "res://game_map_scenes/game_map_scene_search_sort.tscn",
		"script": "res://game_map_script/game_map_scene_min_subarray.gd",
	},
	17: {
		"scene": "res://game_map_scenes/game_map_scene_k_queen.tscn",
		"script": "res://game_map_script/game_map_scene_k_queen.gd",
	},
	18: {
		"scene": "res://game_map_scenes/game_map_scene_power_merge.tscn",
		"script": "res://game_map_script/game_map_scene_power_merge.gd",
	},
	19: {
		"scene": "res://game_map_scenes/game_map_scene_hazard_bloom.tscn",
		"script": "res://game_map_script/game_map_scene_hazard_bloom.gd",
	},
	20: {
		"scene": "res://game_map_scenes/game_map_scene_maze_exploration.tscn",
		"script": "res://game_map_script/game_map_scene_maze_exploration.gd",
	},
	21: {
		"scene": "res://game_map_scenes/game_map_scene_turn_based_pacman.tscn",
		"script": "res://game_map_script/game_map_scene_turn_based_pacman.gd",
	},
	22: {
		"scene": "res://game_map_scenes/game_map_scene_knn.tscn",
		"script": "res://game_map_script/game_map_scene_knn.gd",
	},
	23: {
		"scene": "res://game_map_scenes/game_map_scene_probability_bucket.tscn",
		"script": "res://game_map_script/game_map_scene_probability_bucket.gd",
	},
}


## Zero means that the campaign is complete. Keep gaps in the original numbering.
static func next_after(current: int) -> int:
	var next := 0
	for number: int in LEVELS:
		if number > current and (next == 0 or number < next):
			next = number
	return next
