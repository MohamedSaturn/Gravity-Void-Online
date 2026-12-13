class_name FFAResultsPanel
extends Control
## End-of-game dialog: crown + title (Victory / name wins / draw), a ranked standings
## table with round-win pips, confetti for the winner, and the rematch / lobby / leave buttons.

signal rematch_pressed
signal lobby_pressed
signal leave_pressed

var _backdrop: ColorRect
var _card: PanelContainer
var _crown: Control
var _crown_color := FFAUIStyle.GOLD
var _title: Label
var _sub: Label
var _rows: VBoxContainer
var _host_box: HBoxContainer
var _wait_label: Label
var _confetti: CPUParticles2D
var _tween: Tween
var _dots_tween: Tween

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()

	_backdrop = FFAUIStyle.make_backdrop()
	add_child(_backdrop)
	var center := FFAUIStyle.make_center()
	add_child(center)

	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", FFAUIStyle.card_style())
	center.add_child(_card)

	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(620, 0)
	v.add_theme_constant_override("separation", 12)
	_card.add_child(v)

	_crown = Control.new()
	_crown.custom_minimum_size = Vector2(110, 70)
	_crown.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_crown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crown.draw.connect(_draw_crown)
	v.add_child(_crown)

	_title = FFAUIStyle.make_label("", 60)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_title)
	_sub = FFAUIStyle.make_label("", 26, FFAUIStyle.TEXT_DIM)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_sub)
	v.add_child(FFAUIStyle.make_accent_line())

	var heading := FFAUIStyle.make_label("STANDINGS", 22, FFAUIStyle.TEXT_DIM)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(heading)

	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	v.add_child(_rows)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	v.add_child(spacer)

	_host_box = HBoxContainer.new()
	_host_box.add_theme_constant_override("separation", 12)
	var rematch := FFAUIStyle.make_button("Rematch", "primary")
	rematch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rematch.pressed.connect(func() -> void: rematch_pressed.emit())
	var lobby := FFAUIStyle.make_button("Back to lobby", "secondary")
	lobby.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby.pressed.connect(func() -> void: lobby_pressed.emit())
	_host_box.add_child(rematch)
	_host_box.add_child(lobby)
	v.add_child(_host_box)

	_wait_label = FFAUIStyle.make_label("Waiting for the host", 26, FFAUIStyle.TEXT_DIM)
	_wait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_wait_label)

	var leave := FFAUIStyle.make_button("Leave", "danger")
	leave.pressed.connect(func() -> void: leave_pressed.emit())
	v.add_child(leave)

	_confetti = _make_confetti()
	add_child(_confetti)

func _make_confetti() -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 90
	p.lifetime = 3.6
	p.explosiveness = 0.35
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.direction = Vector2(0, 1)
	p.spread = 25.0
	p.gravity = Vector2(0, 380)
	p.initial_velocity_min = 140.0
	p.initial_velocity_max = 320.0
	p.angular_velocity_min = -240.0
	p.angular_velocity_max = 240.0
	p.scale_amount_min = 6.0
	p.scale_amount_max = 11.0
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	g.colors = PackedColorArray([FFAUIStyle.GOLD, Color(1.0, 0.45, 0.6), Color(0.4, 0.85, 1.0), Color(0.55, 0.95, 0.55), Color(1.0, 0.6, 0.3)])
	p.color_initial_ramp = g
	return p

# ---------------------------------------------------------------- show

func show_results(winner: int, data: Dictionary, rounds_to_win: int, local_id: int, is_host: bool) -> void:
	var local_won := winner != -1 and winner == local_id
	if winner == -1:
		_title.text = "DRAW"
		_title.add_theme_color_override("font_color", Color(0.78, 0.8, 0.9))
		_sub.text = "Nobody won this game"
		_crown.visible = false
	elif local_won:
		_title.text = "VICTORY!"
		_title.add_theme_color_override("font_color", FFAUIStyle.GOLD)
		_sub.text = "You won the game!"
		_crown_color = FFAUIStyle.GOLD
		_crown.visible = true
	else:
		var c := Net.get_player_color(winner)
		_title.text = "%s WINS!" % Net.get_player_name(winner).to_upper()
		_title.add_theme_color_override("font_color", c.lightened(0.3))
		_sub.text = "Better luck next time"
		_crown_color = c.lightened(0.3)
		_crown.visible = true
	_crown.queue_redraw()

	for child in _rows.get_children():
		child.queue_free()
	var ids: Array = data.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		var wa := int(data[a]["wins"])
		var wb := int(data[b]["wins"])
		return wa > wb if wa != wb else a < b)
	for i in ids.size():
		_rows.add_child(_make_row(i + 1, ids[i], int(data[ids[i]]["wins"]), rounds_to_win, ids[i] == winner, ids[i] == local_id))

	_host_box.visible = is_host
	_wait_label.visible = not is_host
	_start_wait_dots(not is_host)

	_play_intro(local_won)

func _make_row(rank: int, id: int, wins: int, rounds_to_win: int, is_winner: bool, is_me: bool) -> PanelContainer:
	var color := Net.get_player_color(id)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 9
	if is_winner:
		sb.bg_color = Color(FFAUIStyle.GOLD, 0.14)
		sb.border_color = Color(FFAUIStyle.GOLD, 0.7)
		sb.set_border_width_all(2)
	elif is_me:
		sb.bg_color = Color(1, 1, 1, 0.07)
	else:
		sb.bg_color = Color(0, 0, 0, 0.2)
	panel.add_theme_stylebox_override("panel", sb)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	panel.add_child(h)

	var rank_label := FFAUIStyle.make_label("#%d" % rank, 28, FFAUIStyle.GOLD if is_winner else FFAUIStyle.TEXT_DIM)
	rank_label.custom_minimum_size = Vector2(52, 0)
	h.add_child(rank_label)

	var swatch := Panel.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = color
	ssb.set_corner_radius_all(6)
	swatch.add_theme_stylebox_override("panel", ssb)
	swatch.custom_minimum_size = Vector2(22, 22)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(swatch)

	var name_text := Net.get_player_name(id) + ("  (you)" if is_me else "")
	var name_label := FFAUIStyle.make_label(name_text, 30, color.lightened(0.3))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	h.add_child(name_label)
	var char_label := FFAUIStyle.make_label(str(FFACharacters.stats(Net.get_player_character(id))["name"]), 20, FFAUIStyle.TEXT_DIM)
	h.add_child(char_label)

	if rounds_to_win <= 10:
		var d := 18.0
		var gap := 6.0
		var pips := Control.new()
		pips.custom_minimum_size = Vector2(rounds_to_win * (d + gap) - gap, d)
		pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.draw.connect(func() -> void:
			for k in rounds_to_win:
				var c := Vector2(k * (d + gap) + d / 2.0, d / 2.0)
				if k < wins:
					pips.draw_circle(c, d / 2.0, color.lightened(0.15))
				else:
					pips.draw_arc(c, d / 2.0 - 1.0, 0.0, TAU, 24, Color(1, 1, 1, 0.28), 2.0))
		h.add_child(pips)

	var wins_label := FFAUIStyle.make_label("%d/%d" % [wins, rounds_to_win], 28, FFAUIStyle.GOLD if is_winner else Color(0.94, 0.94, 0.94))
	wins_label.custom_minimum_size = Vector2(66, 0)
	wins_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(wins_label)
	return panel

func _draw_crown() -> void:
	var w := _crown.size.x
	var h := _crown.size.y
	var pts := PackedVector2Array([
		Vector2(0.06 * w, 0.92 * h), Vector2(0.0, 0.18 * h), Vector2(0.26 * w, 0.5 * h),
		Vector2(0.5 * w, 0.0), Vector2(0.74 * w, 0.5 * h), Vector2(w, 0.18 * h), Vector2(0.94 * w, 0.92 * h)])
	_crown.draw_colored_polygon(pts, _crown_color)
	_crown.draw_rect(Rect2(0.06 * w, 0.78 * h, 0.88 * w, 0.18 * h), _crown_color.darkened(0.25))
	for tip in [Vector2(0.0, 0.18 * h), Vector2(0.5 * w, 0.0), Vector2(w, 0.18 * h)]:
		_crown.draw_circle(tip + Vector2(0, 3), 6.0, _crown_color.lightened(0.35))

func _start_wait_dots(on: bool) -> void:
	if _dots_tween != null:
		_dots_tween.kill()
	if not on:
		return
	_dots_tween = create_tween().set_loops()
	for dots in ["", ".", "..", "..."]:
		_dots_tween.tween_callback(_wait_label.set_text.bind("Waiting for the host" + dots))
		_dots_tween.tween_interval(0.4)

func _play_intro(celebrate: bool) -> void:
	show()
	if _tween != null:
		_tween.kill()
	_backdrop.modulate.a = 0.0
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.85, 0.85)
	_crown.scale = Vector2.ZERO
	_title.scale = Vector2(1.3, 1.3)
	for row in _rows.get_children():
		(row as Control).modulate.a = 0.0
	await get_tree().process_frame   # layout first, then pivots can be centred
	if not visible:
		return
	_card.pivot_offset = _card.size / 2.0
	_crown.pivot_offset = _crown.size / 2.0
	_title.pivot_offset = _title.size / 2.0
	_tween = create_tween().set_parallel()
	_tween.tween_property(_backdrop, "modulate:a", 1.0, 0.3)
	_tween.tween_property(_card, "modulate:a", 1.0, 0.25)
	_tween.tween_property(_card, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_crown, "scale", Vector2.ONE, 0.6).set_delay(0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_title, "scale", Vector2.ONE, 0.35).set_delay(0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var i := 0
	for row in _rows.get_children():
		_tween.tween_property(row, "modulate:a", 1.0, 0.25).set_delay(0.4 + 0.09 * i)
		i += 1
	if celebrate:
		_confetti.position = Vector2(size.x / 2.0, -20.0)
		_confetti.emission_rect_extents = Vector2(size.x / 2.0, 4.0)
		_confetti.restart()
		_confetti.emitting = true
