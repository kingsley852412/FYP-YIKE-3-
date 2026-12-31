@tool
extends Sprite2D

# Five bits per row, one pixel per bit. Keep the display on the chip's pixel grid
# at every zoom level, including the minus sign, hidden values and 100.
const GLYPHS := {
	"0": [14, 17, 17, 17, 17, 17, 17, 14],
	"1": [4, 12, 4, 4, 4, 4, 4, 14],
	"2": [14, 17, 1, 2, 4, 8, 16, 31],
	"3": [30, 1, 1, 14, 1, 1, 1, 30],
	"4": [2, 6, 10, 18, 18, 31, 2, 2],
	"5": [31, 16, 16, 30, 1, 1, 17, 14],
	"6": [6, 8, 16, 30, 17, 17, 17, 14],
	"7": [31, 1, 2, 2, 4, 4, 8, 8],
	"8": [14, 17, 17, 14, 17, 17, 17, 14],
	"9": [14, 17, 17, 17, 15, 1, 2, 12],
	"-": [0, 0, 0, 0, 31, 0, 0, 0],
	"?": [14, 17, 1, 2, 4, 4, 0, 4],
}

@export var text := "?":
	set(value):
		text = value
		queue_redraw()


func _draw() -> void:
	var x := -3 * text.length()
	for character in text:
		var rows: Array = GLYPHS.get(character, GLYPHS["?"])
		for row in rows.size():
			for col in 5:
				if rows[row] & (16 >> col):
					draw_rect(Rect2(x + col, row - 3, 1, 1), Color("#ffb94d"))
		x += 6
