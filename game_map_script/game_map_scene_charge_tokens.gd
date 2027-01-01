extends GameMapScene

## Wire-level calls player code may send in this level. insert_coin is the
## only action that changes the payment board.
const ALLOWED_CALLS: Array[String] = [
	"robot.insert_coin",
]

## One page per mission-useful function for paying the POWER FEE.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "robot.insert_coin(value)",
		"rpc": "robot.insert_coin",
		"description": "Offer a token from coins to pay down the remaining fee. Use the fewest tokens possible.",
		"returns": "True if the token was accepted; False if it is larger than the amount still due. A rejected token changes nothing.",
	},
]

## Level 9: pay the charging terminal's POWER FEE with the fewest Charge Tokens.
##
## The level owns the whole payment state. PaymentReadout is only a plain
## placeholder view made of Labels for the animation teammate to replace later.

const ACCEPTED_COINS := [10, 5, 2, 1]
const MIN_TARGET: int = 10
const MAX_TARGET: int = 99

@onready var power_fee_label: Label = %PowerFeeLabel
@onready var paid_label: Label = %PaidLabel
@onready var coins_used_label: Label = %CoinsUsedLabel
@onready var inserted_label: Label = %InsertedLabel
@onready var accepted_label: Label = %AcceptedLabel
@onready var status_label: Label = %StatusLabel

var target_amount: int = 0
var paid_amount: int = 0
var coins_used: int = 0
var inserted_coins: Array[int] = []
var minimum_coins: int = 0
var status_message: String = "PAYING"


func play_area() -> Rect2:
	return $PaymentReadout.get_rect()


func _ready() -> void:
	super._ready()
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)


func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)

	hints.append_array(
		[
			"`coins` is the accepted token values, largest first: 10, 5, 2 and 1. `target` is the POWER FEE.",
			"Greedy idea: always take the largest coin that still fits into what is left to pay.",
			"For each coin value, `remaining // coin` is how many fit; `remaining %= coin` leaves the rest.",
			"Call robot.insert_coin(coin) once for every coin you decide to use.",
			"Win by paying exactly with the minimum number of tokens. A coin larger than the balance is rejected without changing anything.",
		]
	)


func level_reset() -> void:
	compiler.cancel()
	robot_api.stop()

	if not replaying_puzzle:
		target_amount = randi_range(MIN_TARGET, MAX_TARGET)
	paid_amount = 0
	coins_used = 0
	inserted_coins.clear()
	minimum_coins = _minimum_coin_count(target_amount)
	status_message = "PAYING"
	_refresh_payment_readout()

	HintLabel.text = "Ready. Pay the POWER FEE with the fewest Charge Tokens."


func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	HintLabel.text = "Running..."
	compiler.run_code(
		code_text,
		{
			"target": target_amount,
			"coins": ACCEPTED_COINS.duplicate(),
		},
	)


func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	if method == "robot.insert_coin":
		result = _insert_coin(args)
	else:
		result = await robot_api.dispatch(method, args)

	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))


func _insert_coin(args: Array) -> Dictionary:
	if args.size() != 1:
		return {"error": "robot.insert_coin expects 1 argument: a coin value"}

	var raw_value = args[0]
	if not (raw_value is int or raw_value is float):
		return {"error": "coin value must be an integer"}
	if raw_value is float and raw_value != floor(raw_value):
		return {"error": "coin value must be an integer"}

	var value: int = int(raw_value)
	if not ACCEPTED_COINS.has(value):
		return {"error": "insert_coin expects a coin value of 10, 5, 2, or 1"}

	var remaining: int = target_amount - paid_amount
	if value > remaining:
		# Option A: reject the oversized coin without changing the payment.
		status_message = "COIN TOO LARGE — REJECTED"
		_refresh_payment_readout()
		return {"value": false}

	paid_amount += value
	coins_used += 1
	inserted_coins.append(value)

	if paid_amount == target_amount:
		if coins_used == minimum_coins:
			status_message = "RELEASED"
			_refresh_payment_readout()
			level_completed.emit()
		else:
			status_message = "TOO MANY COINS"
			_refresh_payment_readout()
			level_failed.emit("Too many coins! Use the minimum number of Charge Tokens.")
		stop_code()
	else:
		status_message = "PAYING"
		_refresh_payment_readout()

	return {"value": true}


func _minimum_coin_count(amount: int) -> int:
	var remaining: int = amount
	var count: int = 0
	for coin in ACCEPTED_COINS:
		while remaining >= coin:
			remaining -= coin
			count += 1
	return count


func _format_coins(values: Array) -> String:
	if values.is_empty():
		return "—"
	var parts: PackedStringArray = []
	for value in values:
		parts.append(str(value))
	return ", ".join(parts)


func _refresh_payment_readout() -> void:
	power_fee_label.text = "POWER FEE: %d" % target_amount
	paid_label.text = "PAID: %d" % paid_amount
	coins_used_label.text = "COINS USED: %d" % coins_used
	inserted_label.text = "INSERTED: " + _format_coins(inserted_coins)
	accepted_label.text = "ACCEPTED: " + _format_coins(ACCEPTED_COINS)
	status_label.text = "STATUS: " + status_message
