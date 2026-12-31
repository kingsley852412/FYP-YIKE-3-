shader_type canvas_item;

// Double the 16 px tiles and robot frames onto the chips' 32 px grid.
// Scale2x rounds pixel corners using existing palette colors only.
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 p = UV / TEXTURE_PIXEL_SIZE;
	vec2 side = step(vec2(0.5), fract(p)) * 2.0 - 1.0;
	vec2 dx = vec2(side.x * TEXTURE_PIXEL_SIZE.x, 0.0);
	vec2 dy = vec2(0.0, side.y * TEXTURE_PIXEL_SIZE.y);
	vec4 x = texture(TEXTURE, UV + dx);
	vec4 y = texture(TEXTURE, UV + dy);
	if (x == y && x != texture(TEXTURE, UV - dx) && y != texture(TEXTURE, UV - dy)) {
		COLOR = x * tint;
	}
}
