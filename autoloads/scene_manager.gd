extends Node

signal scene_changed

## declare anything you want to remember across scene changes
var selected_level: int = 1

## When true, levels load the full answer code and show a [debug] marker.
var debug_mode: bool = false

const Catalog = preload("res://level_catalog.gd")

# ==========================================
# Variables for Scene Transition Animation
# ==========================================
const LEFT_DOOR_TEX = preload("res://asset/scene_transition_door/left door.png")
const RIGHT_DOOR_TEX = preload("res://asset/scene_transition_door/right door.png")
const DOOR_CLOSE_DURATION: float = 0.175
const DOOR_OPEN_DURATION: float = 0.2
const DOOR_WAIT_DURATION: float = 0

var transition_layer: CanvasLayer
var left_door: TextureRect
var right_door: TextureRect

var is_transitioning: bool = false

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	_setup_transition_ui()

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


# 动态生成过渡 UI
func _setup_transition_ui() -> void:
	# 1. 极高层级 CanvasLayer (绝对置顶)
	transition_layer = CanvasLayer.new()
	transition_layer.layer = 128
	add_child(transition_layer)

	# 2. 获取屏幕尺寸
	var screen_size = get_viewport().get_visible_rect().size
	var half_width = screen_size.x / 2.0

	# 3. 左门
	left_door = TextureRect.new()
	left_door.texture = LEFT_DOOR_TEX
	left_door.size = Vector2(half_width, screen_size.y)
	left_door.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	left_door.stretch_mode = TextureRect.STRETCH_SCALE
	left_door.mouse_filter = Control.MOUSE_FILTER_IGNORE
	transition_layer.add_child(left_door)

	# 4. 右门
	right_door = TextureRect.new()
	right_door.texture = RIGHT_DOOR_TEX
	right_door.size = Vector2(half_width, screen_size.y)
	right_door.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	right_door.stretch_mode = TextureRect.STRETCH_SCALE
	right_door.mouse_filter = Control.MOUSE_FILTER_IGNORE
	transition_layer.add_child(right_door)

	# 5. 初始状态：隐藏整个层，门在两侧屏幕外
	transition_layer.visible = false
	_reset_door_positions()
	
func _reset_door_positions() -> void:
	var screen_size = get_viewport().get_visible_rect().size
	var half_width = screen_size.x / 2.0
	
	left_door.position = Vector2(-half_width, 0)
	right_door.position = Vector2(screen_size.x, 0)

# ==========================================
# Core Logic for Scene Transition
# ==========================================
func _goto(path: String, with_door_animation: bool = false) -> void:
	# 防止玩家狂点导致多重动画打架
	if is_transitioning:
		return
	is_transitioning = true

	if not with_door_animation:
		var err: int = get_tree().change_scene_to_file(path)
		if err != OK:
			push_error("Could not change scene to %s (%d)" % [path, err])
			is_transitioning = false
			return
		await get_tree().scene_changed
		is_transitioning = false
		scene_changed.emit()
		return

	var screen_size = get_viewport().get_visible_rect().size
	var half_width = screen_size.x / 2.0

	# 1. 准备关门
	transition_layer.visible = true
	_reset_door_positions()
	
	# 2. 播放关门动画
	var close_tween := create_tween()
	close_tween.set_parallel(true)
	close_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	close_tween.tween_property(left_door, "position:x", 0.0, DOOR_CLOSE_DURATION)
	close_tween.tween_property(right_door, "position:x", half_width, DOOR_CLOSE_DURATION)
	await close_tween.finished
	
	# 3. 停顿一下并切换场景
	await get_tree().create_timer(DOOR_WAIT_DURATION).timeout

	# Switching the Scene for Real
	var err: int = get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("Could not change scene to %s (%d)" % [path, err])
		transition_layer.hide()
		is_transitioning = false
		return
	await get_tree().scene_changed
	
	# Wait for a few extra idle frames so the new scene finishes its initial
	# loading before the opening tween starts. Otherwise a long loading frame
	# makes the tween jump ahead to catch up.
	for frame in range(4):
		await get_tree().process_frame
	
	# 4. 播放开门动画
	var open_tween := create_tween()
	open_tween.set_parallel(true)
	open_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	open_tween.tween_property(left_door, "position:x", -half_width, DOOR_OPEN_DURATION)
	open_tween.tween_property(right_door, "position:x", screen_size.x, DOOR_OPEN_DURATION)
	await open_tween.finished
	
	# 5. 收尾
	transition_layer.visible = false
	_reset_door_positions()
	is_transitioning = false
	
	#emit signal for other objects to do things
	scene_changed.emit()

func goto_level(level_number: int, with_door_animation: bool = false) -> void:
	if is_transitioning or not Catalog.LEVELS.has(level_number):
		return
	selected_level = level_number
	_goto("res://level.tscn", with_door_animation)

func goto_start_menu(with_door_animation: bool = false) -> void:
	_goto("res://start_menu.tscn", with_door_animation)

func goto_level_select(with_door_animation: bool = false) -> void:
	_goto("res://level_select_menu.tscn", with_door_animation)

func goto_settings(with_door_animation: bool = false) -> void:
	_goto("res://settings.tscn", with_door_animation)
