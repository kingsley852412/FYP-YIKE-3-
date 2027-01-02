extends Node
## Session-wide gameplay speed. Animations keep their own base durations and
## divide them through get_scaled_duration(). UI, transitions, and timeouts
## are intentionally not scaled.

const _DEFAULT_MULTIPLIER: int = 1
const _SPEED_OPTIONS: Array[int] = [1, 2, 3]

var _speed_multiplier: int = _DEFAULT_MULTIPLIER


func get_speed_multiplier() -> int:
	return _speed_multiplier


func get_scaled_duration(base_duration: float) -> float:
	return base_duration / float(_speed_multiplier)


func cycle_speed_multiplier() -> void:
	var current_index: int = _SPEED_OPTIONS.find(_speed_multiplier)
	_speed_multiplier = _SPEED_OPTIONS[(current_index + 1) % _SPEED_OPTIONS.size()]
