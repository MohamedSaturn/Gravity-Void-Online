class_name FFA_LOBBY extends Control
## Lobby for Free-For-All: create a server or pick one from the list (or type its 5-digit code), then start the match.

signal characters_requested

const GAME_THEME := preload("res://Assets/Res/GameTheme.tres")
const CONFIG_PATH := "user://ffa.cfg"

var embedded_in_main_menu := false

var _ip_edit: LineEdit
var _port_edit: LineEdit
var _code_edit: LineEdit
var _status: Label

var _connect_box: VBoxContainer
var _server_list: VBoxContainer
var _list_hint: Label
var _advanced_box: VBoxContainer
var _pending_code := ""            # joining by code: waiting for the server to be heard
var _pending_deadline := 0.0
var _joined_name := ""
var _lobby_box: VBoxContainer
var _players_list: VBoxContainer
var _address_label: Label
var _lobby_title: Label
var _host_options: VBoxContainer
var _selected_rounds := 5
var _start_btn: Button
var _wait_label: Label
var _menu_tween: Tween
var _is_closing := false
var _wait_dot_timer := 0.0
var _wait_dot_count := 1

func _ready() -> void:
	theme = GAME_THEME
	_build_ui()
	_load_config()
	Net.players_changed.connect(_refresh_players)
	Net.join_failed.connect(_on_join_failed)
	Net.connected_to_host.connect(_on_connected_to_host)
	Net.discovery.servers_changed.connect(_on_servers_changed)
	Net.discovery.code_lookup_completed.connect(_on_code_lookup_completed)
	if Net.is_online():
		# Coming back from a finished match
		_show_lobby()
	else:
		_show_connect()
	_refresh_players()

func _exit_tree() -> void:
	if Net.discovery != null:
		Net.discovery.stop_listening()

func _process(_delta: float) -> void:
	if _wait_label != null and _lobby_box.visible and _wait_label.visible:
		_wait_dot_timer += _delta
		if _wait_dot_timer >= 0.45:
			_wait_dot_timer = 0.0
			_wait_dot_count = _wait_dot_count % 3 + 1
			_wait_label.text = "Waiting for the host" + ".".repeat(_wait_dot_count)
	# joining by code: give the server a few seconds to be heard on the network
	if _pending_code != "" and Time.get_ticks_msec() / 1000.0 > _pending_deadline:
		_pending_code = ""
		_set_status("No server with that code found")

# ------------------------------------------------------------------ UI

func _build_ui() -> void:
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(1000, 660) if embedded_in_main_menu else Vector2(720, 640)
	center.add_child(panel)
	panel.add_theme_stylebox_override("panel", FFAUIStyle.card_style())
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)
	var page_scroll := ScrollContainer.new()
	page_scroll.custom_minimum_size = Vector2(920, 570) if embedded_in_main_menu else Vector2(640, 560)
	page_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(page_scroll)
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(920, 0) if embedded_in_main_menu else Vector2(640, 0)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 14)
	page_scroll.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	root.add_child(header)
	var title := Label.new()
	title.text = "MULTIPLAYER"
	title.add_theme_font_size_override("font_size", 42)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var back := _button("Back")
	back.add_theme_stylebox_override("normal", FFAUIStyle._button_box(FFAUIStyle.COL_DANGER))
	back.add_theme_stylebox_override("hover", FFAUIStyle._button_box(FFAUIStyle.COL_DANGER.lightened(0.14)))
	back.add_theme_stylebox_override("pressed", FFAUIStyle._button_box(FFAUIStyle.COL_DANGER.darkened(0.2)))
	back.custom_minimum_size = Vector2(150, 48)
	back.size_flags_horizontal = Control.SIZE_SHRINK_END
	back.pressed.connect(_on_back_pressed)
	header.add_child(back)
	var characters_button := _button("Characters")
	characters_button.custom_minimum_size = Vector2(180, 48)
	characters_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	characters_button.pressed.connect(func() -> void: characters_requested.emit())
	header.add_child(characters_button)
	root.add_child(FFAUIStyle.make_accent_line())

	# ---- before connecting: name, create, server list, code, (advanced) direct IP
	_connect_box = VBoxContainer.new()
	_connect_box.z_index = 9
	_connect_box.add_theme_constant_override("separation", 12)
	root.add_child(_connect_box)
	var create_btn := _button("＋  Create server")
	create_btn.add_theme_stylebox_override("normal", FFAUIStyle._button_box(FFAUIStyle.COL_PRIMARY))
	create_btn.add_theme_stylebox_override("hover", FFAUIStyle._button_box(FFAUIStyle.COL_PRIMARY.lightened(0.14)))
	create_btn.pressed.connect(_on_host_pressed)
	_connect_box.add_child(create_btn)

	var list_title := Label.new()
	list_title.text = "JOIN A SERVER"
	list_title.add_theme_font_size_override("font_size", 20)
	list_title.add_theme_color_override("font_color", FFAUIStyle.GOLD)
	_connect_box.add_child(list_title)
	var list_card := PanelContainer.new()
	list_card.add_theme_stylebox_override("panel", FFAUIStyle._button_box(Color(0.055, 0.075, 0.14, 0.8)))
	_connect_box.add_child(list_card)
	var list_padding := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		list_padding.add_theme_constant_override("margin_" + side, 12)
	list_card.add_child(list_padding)
	var list_holder := VBoxContainer.new()
	list_holder.custom_minimum_size = Vector2(0, 150)
	list_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_padding.add_child(list_holder)
	_server_list = VBoxContainer.new()
	_server_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_list.add_theme_constant_override("separation", 8)
	list_holder.add_child(_server_list)
	_list_hint = Label.new()
	_list_hint.add_theme_font_size_override("font_size", 22)
	_list_hint.add_theme_color_override("font_color", Color(0.72, 0.76, 0.9))
	_list_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list_holder.add_child(_list_hint)

	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 10)
	_connect_box.add_child(code_row)
	_code_edit = FFAUIStyle.style_line_edit(LineEdit.new(), 54, 25)
	_code_edit.placeholder_text = "5-digit code"
	_code_edit.max_length = 5
	_code_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.custom_minimum_size = Vector2(0, 54)
	_code_edit.text_changed.connect(_on_code_changed)
	_code_edit.text_submitted.connect(func(_t: String) -> void: _on_code_join_pressed())
	code_row.add_child(_code_edit)
	var code_btn := _button("Join with code")
	code_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	code_btn.pressed.connect(_on_code_join_pressed)
	code_row.add_child(code_btn)

	# advanced: only needed for a server that is not on your network
	var adv_toggle := Button.new()
	adv_toggle.text = "Connect by IP (advanced)"
	adv_toggle.flat = true
	adv_toggle.add_theme_font_size_override("font_size", 20)
	adv_toggle.pressed.connect(func() -> void: _advanced_box.visible = not _advanced_box.visible)
	_connect_box.add_child(adv_toggle)
	_advanced_box = VBoxContainer.new()
	_advanced_box.add_theme_constant_override("separation", 10)
	_advanced_box.hide()
	_connect_box.add_child(_advanced_box)
	_ip_edit = _add_field(_advanced_box, "Host IP address", "127.0.0.1")
	_port_edit = _add_field(_advanced_box, "Port", str(Net.DEFAULT_PORT))
	var ip_btn := _button("Connect")
	ip_btn.pressed.connect(_on_join_ip_pressed)
	_advanced_box.add_child(ip_btn)

	# ---- after connecting
	_lobby_box = VBoxContainer.new()
	_lobby_box.z_index=10
	_lobby_box.add_theme_constant_override("separation", 12)
	_lobby_box.hide()
	root.add_child(_lobby_box)
	_lobby_title = FFAUIStyle.make_label("LOBBY", 52, FFAUIStyle.GOLD)
	_lobby_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_box.add_child(_lobby_title)
	_players_list = VBoxContainer.new()
	_players_list.custom_minimum_size = Vector2(0, 100)
	_players_list.add_theme_constant_override("separation", 8)
	_lobby_box.add_child(_players_list)
	_address_label = Label.new()
	_address_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_address_label.add_theme_font_size_override("font_size", 34)
	_address_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_box.add_child(_address_label)

	_host_options = VBoxContainer.new()
	_host_options.add_theme_constant_override("separation", 10)
	_lobby_box.add_child(_host_options)
	_host_options.add_child(FFAUIStyle.make_label("ROUNDS TO WIN", 20, FFAUIStyle.GOLD))
	var rounds_row := HBoxContainer.new()
	rounds_row.add_theme_constant_override("separation", 10)
	_host_options.add_child(rounds_row)
	var rounds_group := ButtonGroup.new()
	var current_rounds := int(Net.settings["rounds_to_win"])
	_selected_rounds = current_rounds if [3, 5, 7, 9].has(current_rounds) else 5
	for round_count in [3, 5, 7, 9]:
		var round_button := _button(str(round_count))
		round_button.custom_minimum_size = Vector2(0, 50)
		round_button.add_theme_font_size_override("font_size", 22)
		round_button.toggle_mode = true
		round_button.button_group = rounds_group
		round_button.add_theme_stylebox_override("pressed", FFAUIStyle._button_box(FFAUIStyle.COL_PRIMARY))
		round_button.add_theme_stylebox_override("hover_pressed", FFAUIStyle._button_box(FFAUIStyle.COL_PRIMARY.lightened(0.14)))
		round_button.set_pressed_no_signal(round_count == _selected_rounds)
		round_button.pressed.connect(_select_round_count.bind(round_count))
		rounds_row.add_child(round_button)
	_start_btn = _button("Start match")
	_start_btn.pressed.connect(_on_start_pressed)
	_host_options.add_child(_start_btn)
	_wait_label = Label.new()
	_wait_label.text = "Waiting for the host."
	_wait_label.add_theme_font_size_override("font_size", 24)
	_lobby_box.add_child(_wait_label)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 22)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status)

func _add_field(parent: Control, label_text: String, default_text: String) -> LineEdit:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(220, 0)
	l.add_theme_font_size_override("font_size", 26)
	row.add_child(l)
	var e := LineEdit.new()
	e.text = default_text
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	FFAUIStyle.style_line_edit(e, 54, 23)
	row.add_child(e)
	return e

func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(200, 54)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 23)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", FFAUIStyle._button_box(FFAUIStyle.COL_SECONDARY))
	b.add_theme_stylebox_override("hover", FFAUIStyle._button_box(FFAUIStyle.COL_SECONDARY.lightened(0.14)))
	b.add_theme_stylebox_override("pressed", FFAUIStyle._button_box(FFAUIStyle.COL_SECONDARY.darkened(0.2)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

func _set_status(text: String) -> void:
	_status.text = text

# ------------------------------------------------------------------ actions

func _apply_name() -> void:
	Net.local_name = Net.local_name.strip_edges()
	if Net.local_name.is_empty():
		Net.local_name = "Player"

func set_player_name_from_menu(player_name: String) -> void:
	Net.local_name = player_name

func _port() -> int:
	var p := _port_edit.text.to_int()
	return p if p > 0 and p < 65536 else Net.DEFAULT_PORT

## Create a server: nothing to type, a free port is picked and the server is announced.
func _on_host_pressed() -> void:
	_apply_name()
	_save_config()
	_set_status("Connecting to game relay...")
	var err: Error = await Net.host_online_game()
	if err != OK:
		_set_status("Could not host online (error %d). Check the relay app ID in project.godot." % err)
		return
	_set_status("")
	_show_lobby()

## Pressing a server in the list.
func _join_server(info: Dictionary) -> void:
	_apply_name()
	_save_config()
	_joined_name = str(info.get("name", "Server"))
	_pending_code = ""
	_set_status("Connecting to %s through relay..." % _joined_name)
	_connect_box.show()
	_lobby_box.hide()
	_status.show()
	var room_id := str(info.get("relay_room_id", ""))
	var err: Error
	if room_id.is_empty() and info.has("ip"):
		# Local LAN discovery continues to use direct ENet.
		err = Net.join_game(str(info["ip"]), int(info.get("port", Net.DEFAULT_PORT)))
	else:
		err = await Net.join_relay_room(room_id)
	if err != OK:
		_set_status("Could not join the server (error %d). Check the relay app ID and room." % err)

func _on_connected_to_host() -> void:
	_set_status("")
	_show_lobby()

func _on_code_changed(text: String) -> void:
	var digits := ""
	for c in text:
		if "0123456789".contains(c):
			digits += c
	if digits != text:
		var col := _code_edit.caret_column
		_code_edit.text = digits
		_code_edit.caret_column = mini(col, digits.length())

func _on_code_join_pressed() -> void:
	var code := _code_edit.text.strip_edges()
	if code.length() != 5:
		_set_status("Enter the 5-digit server code")
		return
	var info := Net.discovery.find_by_code(code)
	if not info.is_empty():
		_join_server(info)
		return
	# not heard yet: keep looking for a few seconds
	_pending_code = code
	_pending_deadline = Time.get_ticks_msec() / 1000.0 + 70.0
	_set_status("Looking up server...")
	Net.discovery.lookup_code(code)

func _on_code_lookup_completed(code: String, info: Dictionary, error: String) -> void:
	if code != _pending_code:
		return
	_pending_code = ""
	if not info.is_empty():
		_join_server(info)
	else:
		_set_status(error if error != "" else "No server with that code found")

func _on_join_ip_pressed() -> void:
	_apply_name()
	_save_config()
	var addr := _ip_edit.text.strip_edges()
	if addr == "":
		_set_status("Enter the host's IP address")
		return
	var err := Net.join_game(addr, _port())
	if err != OK:
		_set_status("Could not start connection (error %d)" % err)
		return
	_joined_name = addr
	_set_status("Connecting to %s..." % addr)
	_connect_box.show()
	_lobby_box.hide()
	_status.show()

func _on_servers_changed() -> void:
	_rebuild_server_list()
	if _pending_code != "":
		var info := Net.discovery.find_by_code(_pending_code)
		if not info.is_empty():
			_join_server(info)

func _rebuild_server_list() -> void:
	if _server_list == null:
		return
	for child in _server_list.get_children():
		child.queue_free()
	var list: Array = Net.discovery.servers.values()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["name"]) < str(b["name"]))
	for info in list:
		var full: bool = int(info["players"]) >= int(info["max"])
		var btn := _button("")
		btn.custom_minimum_size = Vector2(0, 62)
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 16
		row.offset_top = 4
		row.offset_right = -16
		row.offset_bottom = -4
		row.add_theme_constant_override("separation", 12)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(row)
		var server_name := FFAUIStyle.make_label(str(info["name"]), 23)
		server_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		server_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		server_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(server_name)
		var player_count := FFAUIStyle.make_label("%d / %d players" % [int(info["players"]), int(info["max"])], 20, FFAUIStyle.TEXT_DIM)
		player_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		player_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(player_count)
		btn.disabled = info["in_match"] or full
		btn.pressed.connect(_join_server.bind(info))
		_server_list.add_child(btn)
	if list.is_empty():
		_list_hint.text = "Searching your network...\nServers on the same Wi-Fi appear here. Create one, or ask a friend for their code."
		if Net.discovery.listen_error != OK:
			_list_hint.text = "Can't search the network right now (error %d). You can still create a server." % Net.discovery.listen_error
	else:
		_list_hint.text = ""

func _on_start_pressed() -> void:
	Net.settings = {
		"rounds_to_win": _selected_rounds,
		"round_time": 0,
	}
	Net.start_match()

func _select_round_count(round_count: int) -> void:
	_selected_rounds = round_count

func _on_back_pressed() -> void:
	if embedded_in_main_menu:
		if _is_closing:
			return
		_is_closing = true
		Net.leave()
		Net.discovery.stop_listening()
		_animate_server_menu(false)
		return
	Net.leave()
	Net.discovery.stop_listening()
	_lobby_box.hide()
	Net.go_to_main_menu()

func open_from_main_menu() -> void:
	_is_closing = false
	if Net.is_online():
		_show_lobby()
	else:
		_show_connect()
	_animate_server_menu(true)

func _animate_server_menu(show_menu: bool) -> void:
	if _menu_tween != null and _menu_tween.is_running():
		_menu_tween.kill()
	if show_menu:
		show()
		pivot_offset = size * 0.5
		scale = Vector2(0.96, 0.96)
		modulate = Color(1, 1, 1, 0)
		_menu_tween = create_tween().set_parallel(true)
		_menu_tween.tween_property(self, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_menu_tween.tween_property(self, "modulate", Color.WHITE, 0.2)
	else:
		_menu_tween = create_tween().set_parallel(true)
		_menu_tween.tween_property(self, "scale", Vector2(0.96, 0.96), 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_menu_tween.tween_property(self, "modulate", Color(1, 1, 1, 0), 0.16)
		_menu_tween.set_parallel(false).tween_callback(_finish_server_menu_hide)

func _finish_server_menu_hide() -> void:
	hide()
	scale = Vector2.ONE
	modulate = Color.WHITE
	_is_closing = false

func _on_join_failed(reason: String) -> void:
	_show_connect()
	_set_status(reason)

func _show_connect() -> void:
	_connect_box.show()
	_lobby_box.hide()
	_status.show()
	Net.discovery.start_listening()
	_rebuild_server_list()

func _show_lobby() -> void:
	Net.discovery.stop_listening()
	_connect_box.hide()
	_lobby_box.show()
	_status.hide()
	_address_label.hide()
	_lobby_box.z_index = 3
	var is_host := multiplayer.is_server()
	_host_options.visible = is_host
	_wait_label.visible = not is_host
	_wait_dot_timer = 0.0
	_wait_dot_count = 1
	_wait_label.text = "Waiting for the host."
	if is_host:
		_lobby_title.text = "LOBBY - %s" % Net.server_code
		_address_label.show()
		_address_label.add_theme_font_size_override("font_size", 20)
		_address_label.text = "Connected through relay"
		_address_label.add_theme_color_override("font_color", Color(0.55, 0.9, 0.68))
	else:
		_lobby_title.text = "LOBBY"

func _refresh_players() -> void:
	if _players_list == null:
		return
	for child in _players_list.get_children():
		child.queue_free()
	if Net.players.is_empty():
		var empty_label := FFAUIStyle.make_label("Waiting for players...", 22, FFAUIStyle.TEXT_DIM)
		empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_players_list.add_child(empty_label)
		return
	var local_id := multiplayer.get_unique_id()
	var ids: Array = Net.players.keys()
	ids.sort()
	for id in ids:
		var peer_id := int(id)
		var is_host := peer_id == 1
		var is_local := peer_id == local_id
		var row := PanelContainer.new()
		var row_style := StyleBoxFlat.new()
		row_style.bg_color = Color("#302a10") if is_host else Color("#11172b")
		row_style.border_width_left = 2
		row_style.border_width_top = 2
		row_style.border_width_right = 2
		row_style.border_width_bottom = 2
		row_style.border_color = Color("#5e8cff") if is_local and not is_host else (FFAUIStyle.GOLD if is_host else Color("#273252"))
		row_style.corner_radius_top_left = 8
		row_style.corner_radius_top_right = 8
		row_style.corner_radius_bottom_left = 8
		row_style.corner_radius_bottom_right = 8
		row_style.content_margin_left = 12
		row_style.content_margin_right = 12
		row_style.content_margin_top = 8
		row_style.content_margin_bottom = 8
		row.add_theme_stylebox_override("panel", row_style)
		_players_list.add_child(row)
		var row_content := HBoxContainer.new()
		row_content.add_theme_constant_override("separation", 12)
		row.add_child(row_content)
		var name_label := FFAUIStyle.make_label(Net.get_player_name(peer_id), 23, Color.WHITE)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row_content.add_child(name_label)
		var character_label := FFAUIStyle.make_label(str(FFACharacters.stats(Net.get_player_character(peer_id))["name"]), 18, FFAUIStyle.TEXT_DIM)
		character_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row_content.add_child(character_label)
	if _start_btn != null:
		_start_btn.text = "Start match (%d player%s)" % [Net.players.size(), "" if Net.players.size() == 1 else "s"]

# ------------------------------------------------------------------ remember name / IP

func _save_config() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("ffa", "name", Net.local_name)
	cfg.set_value("ffa", "ip", _ip_edit.text)
	cfg.set_value("ffa", "port", _port_edit.text)
	cfg.set_value("ffa", "character", Net.local_character)
	cfg.save(CONFIG_PATH)

func _load_config() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	Net.local_name = str(cfg.get_value("ffa", "name", Net.local_name)).strip_edges()
	if Net.local_name.is_empty():
		Net.local_name = "Player"
	_ip_edit.text = str(cfg.get_value("ffa", "ip", _ip_edit.text))
	_port_edit.text = str(cfg.get_value("ffa", "port", _port_edit.text))
	var saved := str(cfg.get_value("ffa", "character", Net.local_character))
	if FFACharacters.exists(saved):
		Net.local_character = saved
