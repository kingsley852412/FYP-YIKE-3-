extends GameMapScene

## Wire-level calls player code may send in this level. board.* reaches the
## K-Queens scene directly instead of the physical robot API.
const ALLOWED_CALLS: Array[String] = [
	"board.place", "board.revert", "board.has_conflict", "board.submit",
]

## One page per mission-useful function for backtracking on the board.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "board.place(row, col)",
		"rpc": "board.place",
		"description": "Place a queen at the zero-based row and column. The new queen is highlighted when it conflicts with an existing queen.",
		"returns": "True when the queen is placed; out-of-bounds or duplicate positions return an error.",
	},
	{
		"signature": "board.has_conflict()",
		"rpc": "board.has_conflict",
		"description": "Check the current queens for sharing a row, a column, or a diagonal. Call it after board.place() before recursing to the next row.",
		"returns": "True if any two placed queens attack each other; otherwise False.",
	},
	{
		"signature": "board.revert()",
		"rpc": "board.revert",
		"description": "Remove the most recently placed queen. Use it to undo a choice after exploring that branch.",
		"returns": "True when a queen is removed; an empty board returns an error.",
	},
	{
		"signature": "board.submit()",
		"rpc": "board.submit",
		"description": "Submit the current placement. Exactly N non-attacking queens, one per row, are required.",
		"returns": "True and completes the level for a valid full placement. Otherwise it returns an error.",
	},
]

@onready var mc_body: mcBody = $MCBody
@onready var target_body: mcBody = $TargetBody

const NUM_OF_QUEENS: int = 7
var target_bodies: Array[mcBody] = []
var placed_queens: Array[Vector2i] = []  # 记录当前棋盘上的坐标

var _board_generation: int = 0		# for avoid Animations from bugging when player Stops/Reset/etc.

func _ready() -> void:
	super._ready()
	
	mc_body.visible = false			# Not to be used in this Level.
	target_body.visible = false  	# pure Template for cloning, NOT to be used in gameplay，HIDE
	
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	
func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)
	hints.append_array([
		"Place exactly one queen in each row. Use board.place(row, col).",
		"After placing a queen, call board.has_conflict(). Only continue to the next row if there is no conflict.",
		"If a choice leads to a dead end, call board.revert() to remove that queen.",
		"Try the next column with a loop and recursion. When row == N, call board.submit().",
		"There are {0} queens on an {0} by {0} board.".format([NUM_OF_QUEENS]),
	])

func level_reset() -> void:
	compiler.cancel()
	robot_api.stop()
	_board_generation += 1  # 打断所有正在进行的动画
	_clear_board()
	HintLabel.text = "Ready. Place {0} Queens on the board.".format([NUM_OF_QUEENS])

func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	robot_api.begin_run()
	HintLabel.text = "Running..."
	compiler.run_code(code_text, {
		"N": NUM_OF_QUEENS,	# tell player number of Queens
		"board": null,		# tell python to create and add a Board() object in its NameSpace, so player can use the Board object.
	})


# ==========================================
# Board API 的具体实现（由本场景直接处理）
# ==========================================

# Note that this is async (due to await being used)
func board_place(row: int, col: int) -> Dictionary:
	var x := col
	var y := row
	var ticket = _board_generation
	
	if x < 0 or x >= NUM_OF_QUEENS or y < 0 or y >= NUM_OF_QUEENS:
		return {"error": "Position out of bounds!"}
	if Vector2i(x, y) in placed_queens:
		return {"error": "Position already has a Queen!"}
	if placed_queens.size() >= NUM_OF_QUEENS:
		return {"error": "All %d queens have been placed." % NUM_OF_QUEENS}
		
	var new_queen: mcBody = target_body.duplicate()
	new_queen.visible = true
	add_child(new_queen)
	
	# 确保新节点在最上层
	new_queen.z_index = 10 + placed_queens.size()
	
	# 记录数据（先记录，防止动画期间状态不同步）
	target_bodies.append(new_queen)
	placed_queens.append(Vector2i(x, y))
	
	# 假设 queen_node 内部有一个 Sprite2D
	var sprite = new_queen.get_node("AnimatedSprite2D") 
	if board_has_conflict():
		# 冲突了，染成红色
		sprite.modulate = Color(1, 0.3, 0.3)
	else:
		# 没冲突，正常颜色
		sprite.modulate = Color(1, 1, 1)
	
	# --- 播放掉落/弹出动画 ---
	var final_pos = new_queen.tiles.to_global(new_queen.tiles.map_to_local(Vector2i(x, y)))
	var start_pos = final_pos + Vector2(0, -100) # 从上方 100 像素掉落
	new_queen.global_position = start_pos
	
	var tween = create_tween()
	tween.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.tween_property(
		new_queen, "global_position", final_pos, GameSpeed.get_scaled_duration(0.15)
	) # 用 0.15 秒快速落下
	await tween.finished
	await get_tree().create_timer(0.1).timeout	# wait 0.1 second, just to let player See the Piece Clerly
	
	if ticket != _board_generation:
		if is_instance_valid(new_queen):
			new_queen.queue_free() # 被打断了，直接销毁
		return {"error": "Execution cancelled"}
	
	return {"value": true}

# Note that this is async (due to await being used)
func board_revert() -> Dictionary:
	var ticket = _board_generation
	
	if placed_queens.is_empty():
		return {"error": "Board is empty, nothing to revert!"}
		
	placed_queens.pop_back()
	var queen_node = target_bodies.pop_back()
	
	# --- 播放缩放消失动画 ---
	if is_instance_valid(queen_node):
		var tween = create_tween()
		tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		var original_scale = queen_node.scale
		tween.tween_property(
			queen_node, "scale", Vector2.ZERO, GameSpeed.get_scaled_duration(0.1)
		) # 0.1 秒缩小消失
		await tween.finished
		
		if ticket != _board_generation:
			queen_node.queue_free() # 被打断了，直接销毁
			return {"error": "Execution cancelled"}
		
		queen_node.queue_free()
	
	return {"value": true}

func board_has_conflict() -> bool:
	for i in range(placed_queens.size()):
		for j in range(i + 1, placed_queens.size()):
			var q1 = placed_queens[i]
			var q2 = placed_queens[j]
			
			# 同一行、同一列、同一对角线（横纵坐标差值绝对值相等）
			if q1.x == q2.x or q1.y == q2.y or abs(q1.x - q2.x) == abs(q1.y - q2.y):
				return true
	return false

func board_submit() -> Dictionary:
	if placed_queens.size() != NUM_OF_QUEENS:
		return {"error": "You must place exactly {0} Queens to submit!".format([NUM_OF_QUEENS])}
		
	if board_has_conflict():
		return {"error": "Invalid solution! The Queens have conflicts."}
		
	# 通关
	return {"value": true, "completed": true}

func _clear_board() -> void:
	for q in target_bodies:
		q.queue_free()
	target_bodies.clear()
	placed_queens.clear()

# ==========================================
func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	match method:
		"board.place":
			if args.size() != 2:
				result = {"error": "place expects 2 arguments"}
			else:
				result = await board_place(int(args[0]), int(args[1]))
		"board.revert":
			if not args.is_empty():
				result = {"error": "revert expects no arguments"}
			else:
				result = await board_revert()
		"board.has_conflict":
			if not args.is_empty():
				result = {"error": "has_conflict expects no arguments"}
			else:
				result = {"value": board_has_conflict()}
		"board.submit":
			if not args.is_empty():
				result = {"error": "submit expects no arguments"}
			else:
				result = board_submit()
		_:
			if method.begins_with("board."):
				result = {"error": "Unknown board API: " + method}
			else:
				result = await robot_api.dispatch(method, args)
	
	if result.has("completed") and result["completed"] == true:
		level_completed.emit()
		stop_code()  # 成功后立刻终止 Python 进程
		
	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))
	
