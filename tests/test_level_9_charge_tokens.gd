extends SceneTree
## Run with: godot --headless --path . --script tests/test_level_9_charge_tokens.gd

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


func reference_minimum_coins(amount: int) -> int:
	var remaining := amount
	var count := 0
	for coin in [10, 5, 2, 1]:
		while remaining >= coin:
			remaining -= coin
			count += 1
	return count


func wait_for_finish(target_game) -> void:
	var deadline := Time.get_ticks_msec() + 8000
	while target_game.compiler.is_running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not target_game.compiler.is_running, "program finishes within test deadline")
	if target_game.compiler.is_running:
		target_game.stop_code()
	await process_frame


func set_payment_state(target_value: int, paid_value: int, used_value: int, inserted_values: Array) -> void:
	game.target_amount = target_value
	game.paid_amount = paid_value
	game.coins_used = used_value
	game.inserted_coins.clear()
	for value in inserted_values:
		game.inserted_coins.append(int(value))
	game.minimum_coins = game._minimum_coin_count(target_value)
	game.status_message = "PAYING"
	game._refresh_payment_readout()


func _run() -> void:
	var scene_manager = root.get_node("SceneManager")
	scene_manager.debug_mode = false
	scene_manager.selected_level = 9

	level = load("res://level.tscn").instantiate()
	root.add_child(level)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	game = level.game_map_scene
	game.level_completed.connect(_on_completed)
	game.level_failed.connect(_on_failed)

	# ---- registration and initial HUD state ---------------------------------
	check(level.title_label.text == "Level 9", "level 9 loads in the real UI")
	check(game.get_script().resource_path == "res://game_map_script/game_map_scene_charge_tokens.gd",
		"charge tokens script is attached")
	check(game.get_node("PaymentReadout").get_parent() == game,
		"plain payment readout is a child of the GameMapScene")
	check(game.ACCEPTED_COINS == [10, 5, 2, 1], "placeholder exposes the expected accepted coins")
	check(game.target_amount >= 10 and game.target_amount <= 99, "target is in the 10-99 range")
	check(game.paid_amount == 0 and game.coins_used == 0 and game.inserted_coins.is_empty(),
		"reset clears payment state")
	check(game.minimum_coins == reference_minimum_coins(game.target_amount),
		"minimum coin count matches the reference greedy count")
	check(game.power_fee_label.text == "POWER FEE: %d" % game.target_amount, "POWER FEE label is fresh")
	check(game.paid_label.text == "PAID: 0", "PAID label starts at zero")
	check(game.coins_used_label.text == "COINS USED: 0", "COINS USED label starts at zero")
	check(game.inserted_label.text == "INSERTED: —", "INSERTED label starts empty")
	check(game.accepted_label.text == "ACCEPTED: 10, 5, 2, 1", "ACCEPTED label lists coin values")
	check(game.status_label.text == "STATUS: PAYING", "status starts as PAYING")

	# ---- invalid coin values do not mutate state ----------------------------
	game.level_reset()
	for bad_value in [3, 0, -1, 10.5, "10", true]:
		var before := [game.target_amount, game.paid_amount, game.coins_used, game.inserted_coins.duplicate()]
		var bad_result: Dictionary = game._insert_coin([bad_value])
		check(bad_result.has("error"), "invalid coin value %s returns an error" % str(bad_value))
		check(game.paid_amount == before[1] and game.coins_used == before[2],
			"invalid coin value %s leaves state unchanged" % str(bad_value))
		check(game.inserted_coins == before[3], "invalid coin value %s leaves history unchanged" % str(bad_value))
	check(game._insert_coin([]).has("error"), "missing coin argument returns an error")
	check(game._insert_coin([1, 2]).has("error"), "too many coin arguments return an error")

	# ---- accept, reject oversized without losing state, then win ------------
	completed = false
	failed = false
	set_payment_state(28, 17, 3, [10, 5, 2])
	check(game.minimum_coins == 5, "28 charged tokens need five tokens")
	check(game.paid_label.text == "PAID: 17"
		and game.coins_used_label.text == "COINS USED: 3"
		and game.inserted_label.text == "INSERTED: 10, 5, 2",
		"mid-payment HUD reflects inserted order")

	# JSON sends integer arguments as floats, so 10.0 must still be accepted.
	var accepted_ten: Dictionary = game._insert_coin([10.0])
	check(accepted_ten.get("value") == true, "whole-number float coin is accepted")
	check(game.paid_amount == 27 and game.coins_used == 4, "accepted coin adds to paid and count")
	check(game.inserted_coins == [10, 5, 2, 10], "accepted coin appends to inserted order")
	check(game.status_message == "PAYING", "successful coin returns status to PAYING")

	var snapshot_paid: int = game.paid_amount
	var snapshot_used: int = game.coins_used
	var snapshot_inserted: Array[int] = game.inserted_coins.duplicate()
	var rejected: Dictionary = game._insert_coin([5])
	check(rejected.get("value") == false, "oversized coin returns False")
	check(not failed and not completed, "oversized coin does not end the run")
	check(game.paid_amount == snapshot_paid and game.coins_used == snapshot_used,
		"oversized coin leaves paid and coins used unchanged")
	check(game.inserted_coins == snapshot_inserted, "oversized coin is not appended to inserted")
	check(game.status_message == "COIN TOO LARGE — REJECTED", "oversized coin shows rejection status")
	check(game.status_label.text == "STATUS: COIN TOO LARGE — REJECTED", "rejected status reaches the label")
	check(game.paid_label.text == "PAID: 27" and game.inserted_label.text == "INSERTED: 10, 5, 2, 10",
		"rejected coin leaves the plain readout showing unchanged payment")

	var accepted_one: Dictionary = game._insert_coin([1])
	check(accepted_one.get("value") == true, "finishing coin is accepted")
	check(completed and not failed, "exact minimum payment completes the level")
	check(game.paid_amount == 28 and game.coins_used == 5, "winning payment uses the minimum five tokens")
	check(game.status_message == "RELEASED", "winner status is RELEASED")
	check(game.paid_amount == game.target_amount, "balance is zero after winning")
	check(game.power_fee_label.text == "POWER FEE: 28"
		and game.paid_label.text == "PAID: 28"
		and game.coins_used_label.text == "COINS USED: 5"
		and game.inserted_label.text == "INSERTED: 10, 5, 2, 10, 1"
		and game.status_label.text == "STATUS: RELEASED",
		"plain readout shows the complete winning snapshot")
	await create_timer(1.15).timeout
	check(level.confirm_modal.visible, "success opens the existing completion modal")
	level.confirm_modal.hide()

	# ---- exact payment with too many coins fails ----------------------------
	completed = false
	failed = false
	failed_message = ""
	set_payment_state(10, 0, 0, [])
	for i in range(5):
		var small_coin: Dictionary = game._insert_coin([2])
		check(small_coin.get("value") == true, "valid small coin %d is accepted" % (i + 1))
	check(failed and not completed, "exact payment with too many coins fails")
	check(failed_message.contains("Too many coins"), "failure explains the minimum-coin rule")
	check(game.paid_amount == 10 and game.coins_used == 5, "too-many-coins state is retained for feedback")
	check(game.status_message == "TOO MANY COINS", "too-many-coins status is set")
	await create_timer(1.15).timeout
	check(level.retry_modal.visible, "too-many-coins opens the existing retry modal")
	level.retry_modal.hide()

	# ---- reset clears everything and randomizes target ----------------------
	game.level_reset()
	completed = false
	failed = false
	check(game.target_amount >= 10 and game.target_amount <= 99, "reset generates a fresh target in range")
	check(game.paid_amount == 0 and game.coins_used == 0 and game.inserted_coins.is_empty(),
		"reset clears payment state")
	check(game.status_message == "PAYING", "reset clears status feedback")
	check(game.minimum_coins == reference_minimum_coins(game.target_amount),
		"reset recalculates the minimum coin count")
	check(game.paid_label.text == "PAID: 0"
		and game.coins_used_label.text == "COINS USED: 0"
		and game.inserted_label.text == "INSERTED: —"
		and game.status_label.text == "STATUS: PAYING",
		"reset refreshes all placeholder labels")

	# ---- real Python worker: debug greedy answer via Submit -----------------
	level.code_text_edit.text = level.DEBUG_CODE_TEXT[9]
	level.submit_button.pressed.emit()
	var run_target: int = game.target_amount
	var run_minimum: int = game.minimum_coins
	await wait_for_finish(game)
	check(completed and not failed, "debug greedy answer completes the level through the real worker")
	check(game.paid_amount == run_target, "debug answer pays the full randomly generated fee")
	check(game.coins_used == run_minimum, "debug answer uses exactly the minimum number of tokens")
	check(game.inserted_coins.size() == run_minimum, "one history entry per inserted coin")
	var nonincreasing := true
	for i in range(1, game.inserted_coins.size()):
		if game.inserted_coins[i] > game.inserted_coins[i - 1]:
			nonincreasing = false
	check(nonincreasing, "greedy debug answer inserts from largest to smallest")
	check(game.status_message == "RELEASED", "debug run ends with RELEASED status")
	check(game.power_fee_label.text == "POWER FEE: %d" % run_target
		and game.paid_label.text == "PAID: %d" % run_target
		and game.coins_used_label.text == "COINS USED: %d" % run_minimum,
		"final HUD matches the debug run")
	await create_timer(1.15).timeout
	check(level.confirm_modal.visible, "debug answer opens the completion modal")
	level.confirm_modal.hide()

	# ---- insert_coin is unavailable in another level ------------------------
	level.queue_free()
	await process_frame
	await process_frame
	completed = false
	failed = false
	scene_manager.selected_level = 1
	var level1 = load("res://level.tscn").instantiate()
	root.add_child(level1)
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	var game1 = level1.game_map_scene
	game1.level_completed.connect(_on_completed)
	game1.level_failed.connect(_on_failed)
	level1.hint_window.hide()
	level1.code_text_edit.text = "robot.insert_coin(10)"
	level1.submit_button.pressed.emit()
	await wait_for_finish(game1)
	check(not completed and not failed, "insert_coin does not complete another level")
	check(level1.hint_window.visible, "unsupported insert_coin error auto-shows HintWindow")
	check(level1.hint_label.text.contains("insert_coin"), "error mentions robot.insert_coin")

	level1.queue_free()
	await process_frame
	await process_frame
	scene_manager.selected_level = 1
	scene_manager.debug_mode = false
	print("Level 9 charge tokens tests: %d failures" % failures)
	quit(1 if failures else 0)
