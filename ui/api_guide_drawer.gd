extends Control
## Bottom-bar reference for the functions useful in the current level.
##
## The Level supplies an ordered list of page dictionaries from the map
## script's API_GUIDE. Previous / Next cycle through those pages.

signal opened

@export var max_height_ratio: float = 0.45
@export var slide_duration: float = 0.18

@onready var drawer_panel: Panel = $DrawerPanel
@onready var guide_bar: Button = $GuideBar
@onready var bar_label: Label = $GuideBar/BarContent/BarLabel
@onready var chevron: Label = $GuideBar/BarContent/Chevron
@onready var counter_label: Label = $DrawerPanel/ContentMargin/Content/CounterLabel
@onready var signature_label: Label = $DrawerPanel/ContentMargin/Content/SignatureLabel
@onready var description_label: Label = $DrawerPanel/ContentMargin/Content/DescriptionLabel
@onready var returns_label: Label = $DrawerPanel/ContentMargin/Content/ReturnsLabel
@onready var previous_button: Button = $DrawerPanel/ContentMargin/Content/Navigation/PreviousButton
@onready var next_button: Button = $DrawerPanel/ContentMargin/Content/Navigation/NextButton
@onready var page_label: Label = $DrawerPanel/ContentMargin/Content/Navigation/PageLabel

var pages: Array = []
var current_page: int = 0
var is_open: bool = false
var _panel_height: float = 0.0
var _slide_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide_bar.pressed.connect(_on_guide_bar_pressed)
	previous_button.pressed.connect(show_previous)
	next_button.pressed.connect(show_next)
	drawer_panel.visible = false
	resized.connect(_layout_panel)
	_layout_panel()
	_set_chevron(false)
	_refresh_page()


func set_guide(guide_pages: Array) -> void:
	pages = guide_pages.duplicate()
	current_page = 0
	visible = not pages.is_empty()
	if pages.is_empty():
		close(false)
	_refresh_page()


func _refresh_page() -> void:
	if pages.is_empty():
		counter_label.text = ""
		signature_label.text = ""
		description_label.text = ""
		returns_label.text = ""
		returns_label.visible = false
		page_label.text = ""
		previous_button.disabled = true
		next_button.disabled = true
		return

	current_page = wrapi(current_page, 0, pages.size())
	var page: Dictionary = pages[current_page]
	counter_label.text = "FUNCTION  %d / %d" % [current_page + 1, pages.size()]
	signature_label.text = str(page.get("signature", ""))
	description_label.text = str(page.get("description", ""))
	var returns_text := str(page.get("returns", ""))
	returns_label.visible = not returns_text.is_empty()
	returns_label.text = "Returns: " + returns_text
	page_label.text = "%d / %d" % [current_page + 1, pages.size()]
	previous_button.disabled = pages.size() <= 1
	next_button.disabled = pages.size() <= 1


func show_next() -> void:
	if pages.size() <= 1:
		return
	current_page = (current_page + 1) % pages.size()
	_refresh_page()


func show_previous() -> void:
	if pages.size() <= 1:
		return
	current_page = (current_page - 1 + pages.size()) % pages.size()
	_refresh_page()


func _on_guide_bar_pressed() -> void:
	if is_open:
		close()
	elif not pages.is_empty():
		open()


func _layout_panel() -> void:
	_panel_height = floorf(maxf(size.y, 1.0) * max_height_ratio)
	drawer_panel.offset_top = -_panel_height
	drawer_panel.offset_bottom = 0.0
	if not is_open and _slide_tween == null:
		drawer_panel.position.y = size.y


func open() -> void:
	if is_open or pages.is_empty():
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
