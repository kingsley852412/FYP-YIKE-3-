extends GameMapScene

@export var num_disks: int = 3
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

@onready var _pegs_nodes: Array = [%pillar_0, %pillar_1, %pillar_2]

func _ready() -> void:
	super._ready()
	
	_setup_pegs()
	
	_create_disks()
	
	compiler.call_requested.connect(_on_call_requested)
	compiler.execution_failed.connect(_on_execution_failed)
	compiler.execution_finished.connect(_on_execution_finished)
	compiler.execution_cancelled.connect(_on_execution_cancelled)
	
	robot_api.hanoi_scene = self
	
	# ⬇⬇ 测试用：延迟 1 秒后开始播放一段移动序列 ⬇⬇
	_run_test_animation()

## 完整测试序列：把 3 个盘子从 peg 0 移到 peg 2
func _run_test_animation() -> void:
	# 等 1 秒让场景完全加载（避免和 setup() 的 level_reset 抢时序）
	await get_tree().create_timer(1.0).timeout
	
	print("=== Test Animation Start ===")
	
	# 3 盘的经典解：0 → 2（共 7 步）
	var moves := [
		[0, 2],   # disk 0: peg 0 → peg 2
		[0, 1],   # disk 1: peg 0 → peg 1
		[2, 1],   # disk 0: peg 2 → peg 1
		[0, 2],   # disk 2: peg 0 → peg 2
		[1, 0],   # disk 0: peg 1 → peg 0
		[1, 2],   # disk 1: peg 1 → peg 2
		[0, 2],   # disk 0: peg 0 → peg 2
	]
	
	for move in moves:
		var result: Dictionary = await move_disk(move[0], move[1])
		if result.has("error"):
			print("ERROR: ", result["error"])
			return
		print("Moved from %d to %d, completed=%s" % [move[0], move[1], result.get("completed", false)])
		if result.get("completed", false):
			print("=== Puzzle Solved! ===")
			break
	

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
	
func setup(hintLabelInput: Label) -> void:
	super.setup(hintLabelInput)
	
	hints.append_array(
		[
			"click execute button to run your code!",
			"try clicking hint button to get more hints!",
			"when you are stuck, hit reset button to reset level progress",
			"click code reset button resets your codes.",
			"Use robot.rescue() when you stand on the target.",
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
	})

func _on_call_requested(method: String, args: Array, request_id: int, ticket: int) -> void:
	var result: Dictionary = await robot_api.dispatch(method, args)
	compiler.reply(request_id, ticket, result.get("value"), result.get("error", ""))

#===========================================

func _create_disks() -> void:
	disk_nodes.clear()
	for i in range(num_disks):
		var disk := Node2D.new()
		disk.name = "Disk_%d" % i
		
		# 使用 Polygon2D 绘制矩形，彻底摆脱 Control 的布局问题
		var poly := Polygon2D.new()
		var width: float = lerp(min_disk_width, max_disk_width, float(i) / max(num_disks - 1, 1))
		var half_w := width / 2.0
		var half_h := (disk_height - 2) / 2.0
		
		# 定义矩形的四个顶点（居中于原点）
		poly.polygon = PackedVector2Array([
			Vector2(-half_w, -half_h),
			Vector2(half_w, -half_h),
			Vector2(half_w, half_h),
			Vector2(-half_w, half_h)
		])
		poly.color = disk_color_a if i % 2 == 0 else disk_color_b
		
		disk.add_child(poly)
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
	
	# ---- 修改数据 ----
	_hanoi_pegs[from_p].pop_back()
	_hanoi_pegs[to_p].append(disk)
	var to_stack_index: int = _hanoi_pegs[to_p].size() - 1
	
	# ---- 播动画，await 内层循环 ----
	await _animate_move(disk, to_p, to_stack_index)
	
	# ---- 动画期间被 Reset / Stop 打断 ----
	if ticket != _anim_generation:
		return {"error": "Execution cancelled"}
	
	# ---- 通关判定 ----
	var completed: bool = _hanoi_pegs[2].size() == num_disks
	return {"value": true, "completed": completed}

func _animate_move(disk: int, to_p: int, to_stack_index: int) -> void:
	var disk_node: Node2D = disk_nodes[disk]
	var target_pos := _grid_position(to_p, to_stack_index)
	
	# ⬇⬇ 核心修复：动态调整图层 ⬇⬇
	# 在目标柱子上，越靠下的盘子（stack_index 越小），z_index 越低（被压在下面）
	# 我们把基础 z_index 设为 10，每高一层加 1
	disk_node.z_index = 10 + to_stack_index
	
	var lift_y := disk_node.global_position.y - 100.0
	var lift_pos := Vector2(disk_node.global_position.x, lift_y)
	var above_pos := Vector2(target_pos.x, lift_y)
	
	if disk_tween != null and disk_tween.is_valid():
		disk_tween.kill()
	disk_tween = create_tween()
	disk_tween.set_trans(Tween.TRANS_SINE)
	disk_tween.set_ease(Tween.EASE_IN_OUT)
	disk_tween.tween_property(disk_node, "global_position", lift_pos, 0.15)
	disk_tween.tween_property(disk_node, "global_position", above_pos, 0.25)
	disk_tween.tween_property(disk_node, "global_position", target_pos, 0.15)
	
	var ticket := _anim_generation
	while disk_tween != null and disk_tween.is_running():
		if ticket != _anim_generation:
			disk_tween.kill()
			disk_tween = null
			return
		await get_tree().process_frame
	disk_tween = null

func cancel_pending_animation() -> void:
	_anim_generation += 1
	if disk_tween != null and disk_tween.is_valid():
		disk_tween.kill()
	disk_tween = null

func _grid_position(peg: int, stack_index: int) -> Vector2:
	var x: float = peg_x_positions[peg]
	var y: float = disk_base_y - stack_index * disk_height
	return Vector2(x, y)
	
func reset_hanoi() -> void:
	cancel_pending_animation()
	_hanoi_pegs = [[], [], []]
	for i in range(num_disks - 1, -1, -1):
		_hanoi_pegs[0].append(i)
	
	# 视觉归位
	for i in range(disk_nodes.size()):
		var stack_index: int = (num_disks - 1) - i
		disk_nodes[i].global_position = _grid_position(0, stack_index)
		# ⬇⬇ 同步层级，保证金字塔视觉效果 ⬇⬇
		disk_nodes[i].z_index = 10 + stack_index
		
## 自动生成或调整柱子的位置，使其与 peg_x_positions 对齐
func _setup_pegs() -> void:
	var base_y: float = disk_base_y + disk_height
	
	for i in range(_pegs_nodes.size()):
		var peg_node = _pegs_nodes[i]
		
		# 强制对齐
		peg_node.global_position = Vector2(peg_x_positions[i], base_y)
		
		# ⬇️ 打印它的真实类型和位置，运行后去控制台看！
		print("Peg %d | Class: %s | Global Pos: %s | Local Pos: %s" % [
			i, 
			peg_node.get_class(), 
			peg_node.global_position, 
			peg_node.position
		])
