class_name FFAPauseMenu
extends Control
## Pause menu: dimmed backdrop, card with Resume / Leave (with an "are you sure?" step),
## the current round info and the key bindings. The match keeps running while it is open.

signal resume_pressed
signal leave_pressed

var _backdrop: ColorRect
var _card: PanelContainer
var _info: Label
var _leave_btn: Button
var _confirm_box: VBoxContainer
var _tween: Tween

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP   # clicks must not reach the game
	hide()

	_backdrop = FFAUIStyle.make_backdrop()
	add_child(_backdrop)
	var center := FFAUIStyle.make_center()
	add_child(center)

	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", FFAUIStyle.card_style())
	center.add_child(_card)

	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(380, 0)
	v.add_theme_constant_override("separation", 14)
	_card.add_child(v)

	var title := FFAUIStyle.make_label("PAUSED", 58)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	v.add_child(FFAUIStyle.make_accent_line())
	_info = FFAUIStyle.make_label("", 24, FFAUIStyle.TEXT_DIM)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_info)

	var resume := FFAUIStyle.make_button("Resume", "primary")
	resume.pressed.connect(func() -> void: resume_pressed.emit())
	v.add_child(resume)

	_leave_btn = FFAUIStyle.make_button("Leave match", "secondary")
	_leave_btn.pressed.connect(func() -> void: _set_confirm(true))
	v.add_child(_leave_btn)

	# "are you sure?" step so a stray tap doesn't kick you out of the match
	_confirm_box = VBoxContainer.new()
	_confirm_box.add_theme_constant_override("separation", 10)
	_confirm_box.hide()
	var ask := FFAUIStyle.make_label("Leave the match?", 28)
	ask.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_box.add_child(ask)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var stay := FFAUIStyle.make_button("Stay", "secondary")
	stay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stay.pressed.connect(func() -> void: _set_confirm(false))
	var leave := FFAUIStyle.make_button("Leave", "danger")
	leave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leave.pressed.connect(func() -> void: leave_pressed.emit())
	row.add_child(stay)
	row.add_child(leave)
	_confirm_box.add_child(row)
	v.add_child(_confirm_box)

	var note := FFAUIStyle.make_label("The match keeps running while you are paused.", 20, FFAUIStyle.TEXT_DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)

	if not FFAConfig.is_touch_device():
		var controls := FFAUIStyle.make_label(_controls_text(), 20, Color(0.6, 0.66, 0.85, 0.9))
		controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(controls)

## info = text under the title, e.g. "Round 3  |  First to 5"
func open(info: String) -> void:
	_info.text = info
	_set_confirm(false)
	show()
	if _tween != null:
		_tween.kill()
	_backdrop.modulate.a = 0.0
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.92, 0.92)
	await get_tree().process_frame   # wait for the layout so we can scale around the centre
	if not visible:
		return
	_card.pivot_offset = _card.size / 2.0
	_tween = create_tween().set_parallel()
	_tween.tween_property(_backdrop, "modulate:a", 1.0, 0.15)
	_tween.tween_property(_card, "modulate:a", 1.0, 0.15)
	_tween.tween_property(_card, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func close() -> void:
	if _tween != null:
		_tween.kill()
	hide()

func _set_confirm(on: bool) -> void:
	_confirm_box.visible = on
	_leave_btn.visible = not on

# ---------------------------------------------------------------- key hints (read from the Input Map)

func _key(action: String) -> String:
	if not InputMap.has_action(action):
		return "?"
	for e in InputMap.action_get_events(action):
		return e.as_text().replace(" (Physical)", "")
	return "?"

func _controls_text() -> String:
	var move := "/".join(PackedStringArray([_key("move up"), _key("move left"), _key("move down"), _key("move right")]))
	return "Move: %s    Shoot: %s    Aim: %s\nDash: %s    Reload: %s    Pause: %s" % [
		move, _key("attack"), _key("ffa_aim"), _key("ffa_dash"), _key("reload"), _key("pause")]
