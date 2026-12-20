extends Control
## this script is to be used on the whole window.
## Code/Output/Hint Window shares this Window

enum ResizeCorner { NONE, TOP_LEFT, BOTTOM_LEFT, BOTTOM_RIGHT }

## minimum size when Player Resize this Window
@export var min_size := Vector2(300, 200)
@export var max_size := Vector2(1200, 800)

var is_dragging := false
var is_resizing := false
var _active_resize_corner: int = ResizeCorner.NONE
var _resize_start_mouse_position := Vector2.ZERO
var _resize_start_rect := Rect2()

## These are its Child Nodes, Remember to Set them on "Properties"!!!
@export var title_bar: Control
## Bottom-right handle (kept under the original exported name).
@export var resize_handle: Control
@export var top_left_resize_handle: Control
@export var bottom_left_resize_handle: Control
@export var close_button: Button

func _ready() -> void:
	assert(title_bar != null, "Internal Error: U forget to set the Title Bar!")
	assert(resize_handle != null, "Internal Error: U forget to set the resize_handle!")
	assert(top_left_resize_handle != null, "Internal Error: U forget to set the TopLeftResizeHandle!")
	assert(bottom_left_resize_handle != null, "Internal Error: U forget to set the BottomLeftResizeHandle!")
	assert(close_button != null, "Internal Error: U forget to set the close_button!")
	
	# ensure default size is valid
	self.size.x = clamp(self.size.x, min_size.x, max_size.x)
	self.size.y = clamp(self.size.y, min_size.y, max_size.y)
	
	## set the Logic on Close Button
	if close_button != null:
		close_button.pressed.connect(_on_close_button_pressed)
		
	self.z_index = 101
	
func _input(event: InputEvent) -> void:	
	if not visible:
		return
	
	# ================= 1. mouse Clicks processing =================
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:		
		# Get the Most Front UI
		var hovered_control = get_viewport().gui_get_hovered_control()
		# if self is Not the Most Front UI
		if not (hovered_control == self or (hovered_control != null and self.is_ancestor_of(hovered_control))):
			return	# dont do Anything
		
		if event.pressed:
			# Resize corners are checked before the title bar because the
			# top-left handle overlaps the title bar's corner.
			var corner := _get_resize_corner_at(event.position)
			if corner != ResizeCorner.NONE:
				_begin_resize(corner, event.position)
			# if clicked on TitleBar -> begin Dragging
			elif title_bar != null and title_bar.get_global_rect().has_point(event.position):
				is_dragging = true
			
			# if clicked anywhere on this Window
			if self.get_global_rect().has_point(event.position):
				self.move_to_front() # move window to Front
				
		else:
			# if released Mouse Key, Stop dragging/resizing
			is_dragging = false
			is_resizing = false
			_active_resize_corner = ResizeCorner.NONE

	# ================= 2. mouse Drags processing =================
	elif event is InputEventMouseMotion:
		var viewport_rect = get_viewport_rect()
		if not viewport_rect.has_point(event.position):
			is_dragging = false # when moving out of Game Window, Stop Dragging
			is_resizing = false	# and stops resizing
			_active_resize_corner = ResizeCorner.NONE
			return
		
		if is_dragging:			
			# moves entire Window
			self.position += event.relative
			
			# avoid Window be dragged too far
			var viewport_size = get_viewport_rect().size
			self.position.x = clamp(self.position.x, -self.size.x + 50, viewport_size.x - 50)
			self.position.y = clamp(self.position.y, 0, viewport_size.y - 50)
			
		elif is_resizing:
			_update_resize(event.position)


func _get_resize_corner_at(mouse_position: Vector2) -> int:
	if top_left_resize_handle != null and top_left_resize_handle.get_global_rect().has_point(mouse_position):
		return ResizeCorner.TOP_LEFT
	if bottom_left_resize_handle != null and bottom_left_resize_handle.get_global_rect().has_point(mouse_position):
		return ResizeCorner.BOTTOM_LEFT
	if resize_handle != null and resize_handle.get_global_rect().has_point(mouse_position):
		return ResizeCorner.BOTTOM_RIGHT
	return ResizeCorner.NONE


func _begin_resize(corner: int, mouse_position: Vector2) -> void:
	is_dragging = false
	is_resizing = true
	_active_resize_corner = corner
	_resize_start_mouse_position = mouse_position
	_resize_start_rect = Rect2(position, size)


func _update_resize(mouse_position: Vector2) -> void:
	if _active_resize_corner == ResizeCorner.NONE:
		return

	var delta := mouse_position - _resize_start_mouse_position
	var start_position := _resize_start_rect.position
	var start_size := _resize_start_rect.size
	var new_position := start_position
	var new_size := start_size

	match _active_resize_corner:
		ResizeCorner.TOP_LEFT:
			new_size -= delta
		ResizeCorner.BOTTOM_LEFT:
			new_size.x -= delta.x
			new_size.y += delta.y
		ResizeCorner.BOTTOM_RIGHT:
			new_size += delta

	# Restrict min/max window size.
	new_size.x = clamp(new_size.x, min_size.x, max_size.x)
	new_size.y = clamp(new_size.y, min_size.y, max_size.y)

	# Left-side handles keep the right edge fixed; the top-left handle also
	# keeps the bottom edge fixed.
	if _active_resize_corner == ResizeCorner.TOP_LEFT or _active_resize_corner == ResizeCorner.BOTTOM_LEFT:
		new_position.x = start_position.x + (start_size.x - new_size.x)
	if _active_resize_corner == ResizeCorner.TOP_LEFT:
		new_position.y = start_position.y + (start_size.y - new_size.y)

	self.position = new_position
	self.size = new_size

func _on_close_button_pressed() -> void:
	self.visible = false
	
