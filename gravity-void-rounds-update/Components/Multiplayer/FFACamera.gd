class_name FFACamera
extends Camera2D
## Top-down "Bomb Squad" style camera:
##  - smoothly follows the local player and leans toward the aim direction
##  - stays inside the map
##  - when the local player is eliminated it spectates a living player
##    (click / tap to switch)
##  - screen shake

var world: FFAWorld
var _target: Node2D
var _spectate_id := -1
var _snap := true
var _shake := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	var z := FFAConfig.CAMERA_ZOOM_MOBILE if OS.has_feature("mobile") else FFAConfig.CAMERA_ZOOM
	zoom = Vector2(z, z)
	position_smoothing_enabled = false
	var rect := FFAConfig.map_rect().grow(FFAConfig.CAMERA_EDGE_MARGIN)
	limit_left = int(rect.position.x)
	limit_top = int(rect.position.y)
	limit_right = int(rect.end.x)
	limit_bottom = int(rect.end.y)

## Jump to the target next frame instead of gliding (used at round start).
func snap() -> void:
	_snap = true

func apply_shake(strength: float = 20.0) -> void:
	_shake = maxf(_shake, strength)

func _process(delta: float) -> void:
	_target = _pick_target()
	if _target != null:
		var desired := _target.global_position + _look_ahead()
		if _snap:
			global_position = desired
			_snap = false
		else:
			global_position = global_position.lerp(desired, 1.0 - exp(-FFAConfig.CAMERA_FOLLOW_SPEED * delta))
	if _shake > 0.01:
		_shake = lerpf(_shake, 0.0, FFAConfig.CAMERA_SHAKE_FADE * delta)
		offset = Vector2(_rng.randf_range(-_shake, _shake), _rng.randf_range(-_shake, _shake))
	elif offset != Vector2.ZERO:
		_shake = 0.0
		offset = Vector2.ZERO

func _unhandled_input(event: InputEvent) -> void:
	if world == null or world.menu_open or not _is_spectating():
		return
	if event.is_action_pressed("attack"):
		_cycle_spectate()

# ------------------------------------------------------------------ internals

func _is_spectating() -> bool:
	var me := world.get_local_player() if world != null else null
	return me == null or not me.alive

func _pick_target() -> Node2D:
	if world == null:
		return null
	var me := world.get_local_player()
	if me != null and me.alive:
		_spectate_id = -1
		return me
	var alive := world.get_alive_players()
	if alive.is_empty():
		return _target if is_instance_valid(_target) else null   # stay where we were
	var current := world.get_player(_spectate_id)
	if current != null and current.alive:
		return current
	_spectate_id = alive[0].peer_id
	return alive[0]

func _cycle_spectate() -> void:
	var alive := world.get_alive_players()
	if alive.size() < 2:
		return
	var idx := 0
	for i in alive.size():
		if alive[i].peer_id == _spectate_id:
			idx = i
	_spectate_id = alive[(idx + 1) % alive.size()].peer_id

## Offset toward where the local player is aiming (works with mouse and touch).
func _look_ahead() -> Vector2:
	if world == null or world.menu_open or _target != world.get_local_player():
		return Vector2.ZERO
	if world.touch_mode:
		if world.aim_joystick != null and world.aim_joystick.is_pressing:
			return world.aim_joystick.pos_vector.limit_length(1.0) * FFAConfig.CAMERA_LOOK_AHEAD_MAX
		return Vector2.ZERO
	var from_center := get_global_mouse_position() - get_screen_center_position()
	return (from_center * FFAConfig.CAMERA_LOOK_AHEAD_FACTOR).limit_length(FFAConfig.CAMERA_LOOK_AHEAD_MAX)
