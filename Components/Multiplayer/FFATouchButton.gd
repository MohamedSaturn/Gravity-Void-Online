class_name FFATouchButton
extends Control
## Round touch button drawn in the game's badge style (gadgetbase.png / gadgetdash.png)
## with a vector icon on top. It listens to RAW touch events, so it still works while
## another finger holds a joystick (Godot's normal Button only reacts to the first finger).
##
##  pressed  - the finger went down (normal buttons)
##  toggled  - for toggle buttons: emitted with the new state
##  progress - below 1.0 the button dims and shows a ring that fills up (cooldown / reload)

signal pressed
signal toggled(active: bool)

enum Icon { DASH, RELOAD, PAUSE, AIM }

const BASE_TEX := preload("res://Assets/Sprites/gadgetbase.png")
const DASH_TEX := preload("res://Assets/Sprites/gadgetdash.png")

var icon: Icon = Icon.RELOAD
var toggle_mode := false
var active := false:          # toggle buttons: currently on
	set(value):
		active = value
		queue_redraw()
var progress := 1.0:          # 1.0 = ready
	set(value):
		value = clampf(value, 0.0, 1.0)
		if not is_equal_approx(value, progress):
			progress = value
			queue_redraw()
var world: FFAWorld           # buttons are ignored while the pause menu / results are open

var _touch_index := -1
var _down := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # input comes from _input (raw touch)

func _input(event: InputEvent) -> void:
	if world != null and (world.menu_open or world.ended):
		if _touch_index != -1:
			_release()
		return
	if not (event is InputEventScreenTouch):
		return
	var touch := make_input_local(event) as InputEventScreenTouch
	if touch.pressed:
		if _touch_index == -1 and Rect2(Vector2.ZERO, size).has_point(touch.position):
			_touch_index = touch.index
			_down = true
			queue_redraw()
			if toggle_mode:
				active = not active
				toggled.emit(active)
			else:
				pressed.emit()
	elif touch.index == _touch_index:
		_release()

func _release() -> void:
	_touch_index = -1
	_down = false
	queue_redraw()

# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var s := size
	var center := s / 2.0
	var k := 0.92 if _down else 1.0
	var rect := Rect2(center - s * k / 2.0, s * k)
	var tint := Color(1, 1, 1, 0.92)
	if progress < 1.0:
		tint = Color(0.6, 0.6, 0.68, 0.8)   # dimmed while recharging
	elif _down or active:
		tint = Color(1.25, 1.25, 1.25, 1.0)
	draw_texture_rect(DASH_TEX if icon == Icon.DASH else BASE_TEX, rect, false, tint)

	var u := s.x * 0.2 * k
	match icon:
		Icon.PAUSE: _icon_pause(center, u)
		Icon.RELOAD: _icon_reload(center, u)
		Icon.AIM: _icon_aim(center, u)

	if active:
		draw_arc(center, s.x * 0.5 * k, 0.0, TAU, 64, Color(1, 1, 1, 0.95), 5.0, true)
	if progress < 1.0:
		draw_arc(center, s.x * 0.5 * k - 3.0, -PI / 2.0, -PI / 2.0 + TAU * progress, 64,
			Color(1.0, 0.86, 0.45, 0.95), 6.0, true)

func _icon_pause(c: Vector2, u: float) -> void:
	var white := Color(1, 1, 1, 0.95)
	draw_rect(Rect2(c + Vector2(-0.62, -0.8) * u, Vector2(0.42, 1.6) * u), white)
	draw_rect(Rect2(c + Vector2(0.2, -0.8) * u, Vector2(0.42, 1.6) * u), white)

## circular arrow
func _icon_reload(c: Vector2, u: float) -> void:
	var white := Color(1, 1, 1, 0.95)
	var r := 0.85 * u
	var a0 := deg_to_rad(30.0)
	var a1 := deg_to_rad(310.0)
	draw_arc(c, r, a0, a1, 40, white, 0.3 * u, true)
	var tip_dir := Vector2(-sin(a1), cos(a1))       # direction of travel at the end of the arc
	var normal := Vector2(cos(a1), sin(a1))
	var end := c + normal * r
	var head := PackedVector2Array([
		end + tip_dir * 0.75 * u,
		end + normal * 0.6 * u - tip_dir * 0.1 * u,
		end - normal * 0.6 * u - tip_dir * 0.1 * u,
	])
	draw_colored_polygon(head, white)

## crosshair
func _icon_aim(c: Vector2, u: float) -> void:
	var white := Color(1, 1, 1, 0.95)
	draw_arc(c, 0.62 * u, 0.0, TAU, 40, white, 0.22 * u, true)
	for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_line(c + dir * 0.35 * u, c + dir * 1.15 * u, white, 0.22 * u)
	draw_circle(c, 0.13 * u, white)
