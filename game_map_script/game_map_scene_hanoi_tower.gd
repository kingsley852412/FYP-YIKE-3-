extends GameMapScene

## Wire-level calls player code may send in this level. tower.move is the only
## action; the scene checks disk order and plays the move before replying.
const ALLOWED_CALLS: Array[String] = [
	"tower.move",
]

## One page per mission-useful function for the Tower of Hanoi.
const API_GUIDE: Array[Dictionary] = [
	{
		"signature": "tower.move(from_pillar, to_pillar)",
		"rpc": "tower.move",
		"description": "Move the top disk from one pillar to another. Pillars are numbered 0 (left), 1 (middle), and 2 (right). A larger disk cannot be placed on a smaller disk.",
		"returns": "True when the move is legal; an illegal move returns an error.",
	},
]

@export var num_disks: int = 4
@export var peg_x_positions: Array[float] = [200.0, 500.0, 800.0]

@export var disk_base_y: float = 400.0
@export var disk_height: float = 30.0          # 每个 disk 的视觉高度

@export var min_disk_width: float = 60.0       # disk 0（最小）的宽度
@export var max_disk_width: float = 180.0      # disk n-1（最大）的宽度

@export var disk_color_a: Color = Color(0.9, 0.4, 0.4)
@export var disk_color_b: Color = Color(0.4, 0.7, 0.9)

var _hanoi_pegs: Array = [[], [], []]      # 每根柱子，从底到顶，disk 编号
var disk_nodes: Array[Node2D] = []
var disk_tween: Tween = null
var _anim_generation: int = 0
const DISK_LIFT := 100.0

@onready var _pegs_nodes: Array = [%pillar_0, %pillar_1, %pillar_2]

func play_area() -> Rect2:
	var left: float = peg_x_positions.min() - max_disk_width / 2.0
	var right: float = peg_x_positions.max() + max_disk_width / 2.0
	var height := disk_height * num_disks + DISK_LIFT
	return Rect2(left, disk_base_y + disk_height / 2.0 - height, right - left, height)


func _ready() -> void:
	super._ready()
	
	_setup_pegs()
	
	_create_disks()
	
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	compiler.running_changed.connect(_on_running_changed)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
	
func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)
	
	hints.append_array(
		[
			"Move every disk from the left pillar (0) to the right pillar (2).",
			"Use tower.move(source, target) to move the top disk of one pillar.",
			"Solve n disks recursively: first move n-1 disks out of the way, then move the largest disk, then move n-1 disks onto it.",
			"Base case: if n == 0, do nothing and return.",
			"Call hanoi(num_disks, 0, 2, 1). The middle pillar is your auxiliary.",
		]
	)
	
## Restores the level to its starting state.
func level_reset() -> void:
	compiler.cancel()
	robot_api.stop()
	reset_hanoi()
	HintLabel.text = "Ready. Write Python to solve Tower of Hanoi."

func execute_code(code_text: String) -> void:
	if compiler.is_running:
		return
	HintLabel.text = "Running..."
	compiler.run_code(code_text, {
		"num_disks": disk_nodes.size(),
		"tower": null,
	})

func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary
	if method == "tower.move":
		if args.size() != 2:
			result = {"error": "expected 2 arguments, received %d" % args.size()}
		elif not (args[0] is int or args[0] is float) or not (args[1] is int or args[1] is float):
			result = {"error": "Peg indices must be numbers"}
		elif (args[0] is float and args[0] != floor(args[0])) or (args[1] is float and args[1] != floor(args[1])):
			result = {"error": "Peg indices must be integers"}
		else:
			result = await move_disk(int(args[0]), int(args[1]))
	elif method.begins_with("tower."):
		result = {"error": "Unknown tower API: " + method}
	else:
		result = await robot_api.dispatch(method, args)
	
	if ticket != compiler.generation or not compiler.is_running:
		return
	if result.has("completed"):
		if result["completed"]:
			level_completed.emit()
			stop_code()		# when disks all goes to Right pillar, End Level
			
	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))

func _on_running_changed(running: bool) -> void:
	super._on_running_changed(running)
	if not running:
		cancel_pending_animation()

#===========================================

func _create_disks() -> void:
	disk_nodes.clear()
	for i in range(num_disks):
		var disk := Node2D.new()
		disk.name = "Disk_%d" % i
		
		# 用 ColorRect 作为盘子的视觉
		var rect := ColorRect.new()
		var width: float = lerp(min_disk_width, max_disk_width, float(i) / max(num_disks - 1, 1))
		var height: float = disk_height - 2
		
		rect.size = Vector2(width, height)
		rect.position = Vector2(-width / 2.0, -height / 2.0) # 绝对居中
		
		# 奇偶交替颜色，好看
		rect.color = disk_color_a if i % 2 == 0 else disk_color_b
		disk.add_child(rect)
		
		add_child(disk)
		disk_nodes.append(disk)


func move_disk(from_p: int, to_p: int) -> Dictionary:
	# ---- 业务校验 ----
	if from_p < 0 or from_p > 2 or to_p < 0 or to_p > 2:
		return {"error": "Peg index must be 0, 1, or 2"}
	if from_p == to_p:
		return {"error": "Cannot move disk to the same peg"}
	if _hanoi_pegs[from_p].is_empty():
		return {"error": "Source peg is empty"}
	
	var disk: int = _hanoi_pegs[from_p][-1]
	if not _hanoi_pegs[to_p].is_empty() and disk > _hanoi_pegs[to_p][-1]:
		return {"error": "Cannot place a larger disk on a smaller one"}
	
	# ---- 内层代号（和 mcBody.tile_movement 里的 var ticket := _movement_generation 一致） ----
	var ticket := _anim_generation
	
	# Commit the move only when its animation completes. Stop must leave
	# both the stacks and disk positions at the last completed move.
	await _animate_move(disk, to_p, _hanoi_pegs[to_p].size())
	if ticket != _anim_generation:
		return {"error": "Execution cancelled"}
	_hanoi_pegs[from_p].pop_back()
	_hanoi_pegs[to_p].append(disk)

	# ---- 通关判定 ----
	var completed: bool = _hanoi_pegs[2].size() == num_disks
	return {"value": true, "completed": completed}

func _animate_move(disk: int, to_p: int, to_stack_index: int) -> void:
	var disk_node: Node2D = disk_nodes[disk]
	var target_pos := _grid_position(to_p, to_stack_index)
	
	var lift_y := disk_node.position.y - DISK_LIFT
	var lift_pos := Vector2(disk_node.position.x, lift_y)
	var above_pos := Vector2(target_pos.x, lift_y)
	
	if disk_tween != null and disk_tween.is_valid():
		disk_tween.kill()
	disk_tween = create_tween()
	disk_tween.set_trans(Tween.TRANS_SINE)
	disk_tween.set_ease(Tween.EASE_IN_OUT)
	
	# ⬇⬇ Tween 的 "position" 属性也是局部的 ⬇⬇
	disk_tween.tween_property(
		disk_node, "position", lift_pos, GameSpeed.get_scaled_duration(0.15)
	)
	disk_tween.tween_property(
		disk_node, "position", above_pos, GameSpeed.get_scaled_duration(0.25)
	)
	disk_tween.tween_property(
		disk_node, "position", target_pos, GameSpeed.get_scaled_duration(0.15)
	)
	
	# A cancelled coroutine must not stop a newer move on the next frame.
	var move := disk_tween
	while is_instance_valid(move) and move.is_running():
		await get_tree().process_frame
	if disk_tween == move:
		disk_tween = null


func cancel_pending_animation() -> void:
	_anim_generation += 1
	if disk_tween == null:
		return
	disk_tween.kill()
	disk_tween = null
	for peg in _hanoi_pegs.size():
		for slot in _hanoi_pegs[peg].size():
			disk_nodes[_hanoi_pegs[peg][slot]].position = _grid_position(peg, slot)


func _grid_position(peg: int, stack_index: int) -> Vector2:
	var x: float = peg_x_positions[peg]
	var y: float = disk_base_y - stack_index * disk_height
	return Vector2(x, y)
	
# ===== 重置 =====
func reset_hanoi() -> void:
	cancel_pending_animation()
	_hanoi_pegs = [[], [], []]
	# 所有 disk 在 peg 0，大的在底（先 push n-1，最后 push 0）
	for i in range(num_disks - 1, -1, -1):
		_hanoi_pegs[0].append(i)
	
	# 视觉归位
	for i in range(disk_nodes.size()):
		var stack_index: int = (num_disks - 1) - i
		disk_nodes[i].position = _grid_position(0, stack_index)

func _setup_pegs() -> void:
	var base_y: float = disk_base_y + (disk_height - 2.0) / 2.0 
	
	for i in range(_pegs_nodes.size()):
		var peg_node:Node2D = _pegs_nodes[i]
		peg_node.position = Vector2(peg_x_positions[i], base_y)
