extends Control
## Always-visible mission bar with a collapsible, full-width slide-up drawer.
##
## The bar is a normal Control hierarchy so its placeholder icon and text can
## later be replaced with decorative art/animation without touching this logic.

signal opened

@export var max_height_ratio: float = 0.45
@export var slide_duration: float = 0.18

@onready var drawer_panel: Panel = $DrawerPanel
@onready var mission_bar: Button = $MissionBar
@onready var icon_slot: Control = $MissionBar/BarContent/IconSlot
@onready var bar_label: Label = $MissionBar/BarContent/BarLabel
@onready var chevron: Label = $MissionBar/BarContent/Chevron
@onready var mission_text: RichTextLabel = $DrawerPanel/ContentMargin/ScrollContainer/MissionText

var is_open: bool = false
var _panel_height: float = 0.0
var _slide_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mission_bar.pressed.connect(_on_mission_bar_pressed)
	drawer_panel.visible = false
	resized.connect(_layout_panel)
	_layout_panel()
	_set_chevron(false)


func set_mission(title: String, body: String) -> void:
	bar_label.text = "MISSION  •  " + title
	mission_text.text = body


func _layout_panel() -> void:
	_panel_height = floorf(maxf(size.y, 1.0) * max_height_ratio)
	drawer_panel.offset_top = -_panel_height
	drawer_panel.offset_bottom = 0.0
	if not is_open and _slide_tween == null:
		drawer_panel.position.y = size.y


func _on_mission_bar_pressed() -> void:
	if is_open:
		close()
	else:
		open()


func open() -> void:
	if is_open:
		return
	is_open = true
	_set_chevron(true)
	_kill_tween()
	drawer_panel.visible = true
	_slide_tween = create_tween()
	_slide_tween.tween_property(
		drawer_panel, "position:y", size.y - _panel_height, slide_duration
	).set_trans(
		Tween.TRANS_CUBIC
	).set_ease(Tween.EASE_OUT)
	_slide_tween.finished.connect(_on_slide_finished)
	opened.emit()


func close(animated: bool = true) -> void:
	if not is_open and not drawer_panel.visible:
		return
	is_open = false
	_set_chevron(false)
	_kill_tween()
	if not animated or slide_duration <= 0.0:
		drawer_panel.visible = false
		drawer_panel.position.y = size.y
		return
	_slide_tween = create_tween()
	_slide_tween.tween_property(
		drawer_panel, "position:y", size.y, slide_duration
	).set_trans(
		Tween.TRANS_CUBIC
	).set_ease(Tween.EASE_IN)
	_slide_tween.finished.connect(_on_slide_finished)


func _kill_tween() -> void:
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()
	_slide_tween = null


func _on_slide_finished() -> void:
	_slide_tween = null
	if not is_open:
		drawer_panel.visible = false


func _set_chevron(opened: bool) -> void:
	chevron.text = "▾" if opened else "▴"
