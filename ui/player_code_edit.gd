extends CodeEdit
## Python editing support. The text remains ordinary source for the CPython worker.

const KEYWORD_COLOR := Color("c586c0")
const BUILTIN_COLOR := Color("4ec9b0")
const STRING_COLOR := Color("ce9178")
const COMMENT_COLOR := Color("82a66b")
const NUMBER_COLOR := Color("b5cea8")
const FUNCTION_COLOR := Color("dcdcaa")
const SYMBOL_COLOR := Color("d4d4d4")
const MEMBER_COLOR := Color("9cdcfe")

const KEYWORDS := [
	"False", "None", "True", "and", "as", "assert", "async", "await", "break",
	"class", "continue", "def", "del", "elif", "else", "except", "finally",
	"for", "from", "global", "if", "import", "in", "is", "lambda", "nonlocal",
	"not", "or", "pass", "raise", "return", "try", "while", "with", "yield",
	"match", "case",
]
const BUILTINS := [
	"abs", "all", "any", "bin", "bool", "bytes", "bytearray", "callable", "chr",
	"dict", "divmod", "enumerate", "filter", "float", "format", "frozenset",
	"hex", "int", "isinstance", "issubclass", "iter", "len", "list", "map",
	"max", "min", "next", "object", "oct", "ord", "pow", "print", "property",
	"range", "repr", "reversed", "round", "set", "slice", "str",
	"sum", "super", "tuple", "type", "zip", "Exception", "ValueError",
	"TypeError", "RuntimeError", "ZeroDivisionError", "robot",
]


func _ready() -> void:
	indent_size = 4
	indent_use_spaces = true
	indent_automatic = true
	indent_automatic_prefixes = [":", "(", "[", "{"]
	gutters_draw_line_numbers = true
	gutters_line_numbers_min_digits = 2
	highlight_current_line = true
	draw_tabs = true
	clear_string_delimiters()
	add_string_delimiter('"""', '"""')
	add_string_delimiter("'''", "'''")
	add_string_delimiter('"', '"')
	add_string_delimiter("'", "'")
	clear_comment_delimiters()
	add_comment_delimiter("#", "", true)

	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Consolas", "Menlo", "DejaVu Sans Mono"])
	add_theme_font_override("font", font)

	var highlighter := PythonHighlighter.new()
	syntax_highlighter = highlighter
	lines_edited_from.connect(highlighter.invalidate_from)


class PythonHighlighter extends SyntaxHighlighter:
	# Godot's line-only regions ignore closing quotes. Normal regions let an
	# unfinished quote consume later lines. Python only continues triple quotes
	# and strings ending in an unescaped backslash.
	var token := RegEx.create_from_string(r"""(?x)
		(?<comment> \# .* )
		| (?i:fr|rf|br|rb|[frub])? (?<quote> "{3} | '{3} | ["'] )
		| (?<number> 0[xX][\da-fA-F_]+ | 0[bB][01_]+ | 0[oO][0-7_]+
			| (?: \d[\d_]*(?:\.[\d_]*)? | \.\d[\d_]* ) (?:[eE][+-]?[\d_]+)? [jJ]? )
		| (?<word> \w+ )
		| \S
	""")
	var opening_quotes: Array[String] = [""]


	func invalidate_from(first: int, last: int) -> void:
		opening_quotes.resize(mini(opening_quotes.size(), mini(first, last) + 1))


	func _clear_highlighting_cache() -> void:
		opening_quotes = [""]


	func _get_line_syntax_highlighting(line: int) -> Dictionary:
		# Godot can request a scrolled-to line before the preceding lines.
		while opening_quotes.size() <= line:
			_scan(opening_quotes.size() - 1)
		return _scan(line)


	func _scan(line: int) -> Dictionary:
		var source := get_text_edit().get_line(line)
		var normal := get_text_edit().get_theme_color("font_color")
		var colors := {}
		var quote := opening_quotes[line]
		var pos := 0
		while pos < source.length():
			var start := pos
			if quote.is_empty():
				var part := token.search(source, pos)
				if not part:
					break
				start = part.get_start()
				pos = part.get_end()
				quote = part.get_string("quote")
				if quote.is_empty():
					var color := _token_color(part, source)
					colors[start] = {"color": color}
					colors[pos] = {"color": normal}
					continue

			colors[start] = {"color": STRING_COLOR}
			while pos < source.length():
				if source[pos] == "\\":
					pos += 2
				elif source.substr(pos, quote.length()) == quote:
					pos += quote.length()
					quote = ""
					colors[pos] = {"color": normal}
					break
				else:
					pos += 1

		if quote.length() == 1 and pos <= source.length():
			quote = ""
		if opening_quotes.size() == line + 1:
			opening_quotes.append(quote)
		return colors


	func _token_color(part: RegExMatch, source: String) -> Color:
		if part.get_start("comment") >= 0:
			return COMMENT_COLOR
		if part.get_start("number") >= 0:
			return NUMBER_COLOR
		var word := part.get_string("word")
		if word.is_empty():
			return SYMBOL_COLOR
		if word in KEYWORDS:
			return KEYWORD_COLOR
		if word in BUILTINS:
			return BUILTIN_COLOR
		if source.substr(part.get_end(), 1) == "(":
			return FUNCTION_COLOR
		if part.get_start() > 0 and source[part.get_start() - 1] == ".":
			return MEMBER_COLOR
		return get_text_edit().get_theme_color("font_color")
