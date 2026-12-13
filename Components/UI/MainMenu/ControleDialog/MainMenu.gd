extends Control

const GAME_SCENE := "res://Components/Modes/MyWorld.tscn"
const FFA_LOBBY_SCENE := preload("res://Components/Multiplayer/FFALobby.tscn")
const SCROLLING_BACKGROUND_MATERIAL := preload("res://Assets/Res/MainMenuScroll.tres")
const USER_ICON := preload("res://Assets/Icons/user-icon.svg")
const PROFILE_PATH := "user://ffa.cfg"
const PLAYER_COLOR := Color("#e07a7a")

var _multiplayer_menu: FFA_LOBBY
var _multiplayer_layer: CanvasLayer
var _character_buttons: Dictionary = {}
var _character_info: Label
var _character_preview: Node2D
var _home_preview: Node2D
var _home_preview_card: Control
var _character_menu: PanelContainer
var _username_label: Label
var _name_input: LineEdit
var _profile_panel: PanelContainer
var _character_transition: Tween
var _return_to_server_menu_after_characters := false

func _ready() -> void:
	_load_profile()
	_build_main_menu()
	_build_scrolling_fragment_background()
	_multiplayer_menu = FFA_LOBBY_SCENE.instantiate() as FFA_LOBBY
	_multiplayer_menu.embedded_in_main_menu = true
	_multiplayer_menu.z_index = 10
	_multiplayer_menu.characters_requested.connect(_open_characters_from_server_menu)
	_multiplayer_layer = CanvasLayer.new()
	_multiplayer_layer.layer = 5
	add_child(_multiplayer_layer)
	_multiplayer_layer.add_child(_multiplayer_menu)
	_multiplayer_menu.hide()
	Net.discovery.stop_listening()

func _build_scrolling_fragment_background() -> void:
	var background := get_node("ColorRect") as ColorRect
	background.color = Color.WHITE
	background.material = SCROLLING_BACKGROUND_MATERIAL

func _process(delta: float) -> void:
	if _home_preview != null:
		_home_preview.rotation -= delta * 0.38
	if _character_preview != null:
		_character_preview.rotation -= delta * 0.38

func _build_main_menu() -> void:
	var canvas: CanvasLayer = get_node("CanvasLayer")
	(get_node("CanvasLayer/MarginContainer2") as Control).hide()
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)
	_add_title_fragment_light(root)

	var title := FFAUIStyle.make_label("GRAVITY VOID", 108, Color(0.94, 0.95, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 24
	title.offset_bottom = 160
	root.add_child(title)

	_build_profile_controls(root)
	_build_home_character_preview(root)
	_build_character_menu(root)

	var play := FFAUIStyle.make_button("PLAY", "primary", Vector2(360, 62))
	play.add_theme_font_size_override("font_size", 28)
	play.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	play.offset_left = -180
	play.offset_top = -102
	play.offset_right = 180
	play.offset_bottom = -34
	play.pressed.connect(_on_ffa_button_pressed)
	root.add_child(play)

func _add_title_fragment_light(parent: Control) -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.12, 0.38, 0.72, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.58, 0.535, 0.949, 0.82),
		Color(0.52, 0.46, 0.92, 0.5),
		Color(0.46, 0.4, 0.871, 0.12),
		Color(0.35, 0.27, 0.77, 0.015),
		Color(0.35, 0.27, 0.77, 0.0),
	])
	var glow_texture := GradientTexture2D.new()
	glow_texture.gradient = gradient
	glow_texture.width = 512
	glow_texture.height = 512
	glow_texture.fill = GradientTexture2D.FILL_RADIAL
	glow_texture.fill_from = Vector2(0.5, 0.5)
	glow_texture.fill_to = Vector2(0.5, 0.0)

	var light := PointLight2D.new()
	light.name = "UltimateFragmentTitleLight"
	light.position = Vector2(get_viewport_rect().size.x * 0.5, 96.0)
	light.texture = glow_texture
	light.texture_scale = 3.6
	light.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	light.color = Color(0.58, 0.535, 0.949)
	light.energy = 1.8
	light.z_index = -1
	parent.add_child(light)
	var pulse := create_tween().set_loops()
	pulse.tween_property(light, "energy", 2.7, 4.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse.parallel().tween_property(light, "texture_scale", 3.0, 4.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse.tween_property(light, "energy", 1.8, 4.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse.parallel().tween_property(light, "texture_scale", 3.6, 4.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _build_profile_controls(root: Control) -> void:
	var user_row := PanelContainer.new()
	user_row.add_theme_stylebox_override("panel", FFAUIStyle._button_box(Color(0.055, 0.075, 0.14, 0.88)))
	user_row.set_anchors_preset(Control.PRESET_TOP_LEFT)
	user_row.offset_left = 28
	user_row.offset_top = 24
	user_row.offset_right = 350
	user_row.offset_bottom = 96
	root.add_child(user_row)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	user_row.add_child(row)
	var user_icon := FFAUIStyle.make_button("", "secondary", Vector2(58, 58))
	user_icon.icon = USER_ICON
	user_icon.custom_minimum_size = Vector2(58, 58)
	user_icon.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	user_icon.pressed.connect(_toggle_profile_panel)
	row.add_child(user_icon)
	_username_label = FFAUIStyle.make_label(Net.local_name, 27)
	_username_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_username_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_username_label)

	_profile_panel = PanelContainer.new()
	var profile_style := FFAUIStyle.card_style()
	profile_style.content_margin_left = 16
	profile_style.content_margin_right = 16
	profile_style.content_margin_top = 14
	profile_style.content_margin_bottom = 14
	_profile_panel.add_theme_stylebox_override("panel", profile_style)
	_profile_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_profile_panel.offset_left = 28
	_profile_panel.offset_top = 98
	_profile_panel.custom_minimum_size = Vector2(250, 0)
	_profile_panel.hide()
	root.add_child(_profile_panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	_profile_panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)
	content.add_child(FFAUIStyle.make_label("USER MENU", 18, FFAUIStyle.GOLD))
	_name_input = LineEdit.new()
	_name_input.max_length = 16
	_name_input.placeholder_text = "Enter your player name"
	_name_input.text = Net.local_name
	FFAUIStyle.style_line_edit(_name_input, 44, 18)
	content.add_child(_name_input)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	var save := FFAUIStyle.make_button("Save", "primary", Vector2(0, 42))
	save.add_theme_font_size_override("font_size", 17)
	save.pressed.connect(_save_player_name)
	actions.add_child(save)
	var close := FFAUIStyle.make_button("Close", "secondary", Vector2(0, 42))
	close.add_theme_font_size_override("font_size", 17)
	close.pressed.connect(_toggle_profile_panel)
	actions.add_child(close)
	_name_input.text_submitted.connect(func(_text: String) -> void: _save_player_name())

func _build_character_menu(root: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	_character_menu = PanelContainer.new()
	_character_menu.custom_minimum_size = Vector2(856, 390)
	_character_menu.add_theme_stylebox_override("panel", FFAUIStyle.card_style())
	_character_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_character_menu)
	var panel_margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		panel_margin.add_theme_constant_override("margin_" + side, 18)
	_character_menu.add_child(panel_margin)
	var menu_content := VBoxContainer.new()
	menu_content.add_theme_constant_override("separation", 12)
	panel_margin.add_child(menu_content)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	menu_content.add_child(header)
	var heading := FFAUIStyle.make_label("CHARACTERS", 34, FFAUIStyle.GOLD)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(heading)
	var back := FFAUIStyle.make_button("Back", "danger", Vector2(140, 46))
	back.add_theme_font_size_override("font_size", 19)
	back.size_flags_horizontal = Control.SIZE_SHRINK_END
	back.pressed.connect(_close_character_menu)
	header.add_child(back)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu_content.add_child(columns)
	var select_content := VBoxContainer.new()
	select_content.add_theme_constant_override("separation", 10)
	select_content.custom_minimum_size = Vector2(250, 0)
	columns.add_child(select_content)
	var group := ButtonGroup.new()
	for id in FFACharacters.IDS:
		var character_button := FFAUIStyle.make_button(str(FFACharacters.stats(id)["name"]), "secondary", Vector2(0, 54))
		character_button.add_theme_font_size_override("font_size", 20)
		character_button.add_theme_stylebox_override("pressed", FFAUIStyle._button_box(FFAUIStyle.COL_PRIMARY))
		character_button.add_theme_stylebox_override("hover_pressed", FFAUIStyle._button_box(FFAUIStyle.COL_PRIMARY.lightened(0.14)))
		character_button.toggle_mode = true
		character_button.button_group = group
		character_button.pressed.connect(_on_character_selected.bind(id))
		select_content.add_child(character_button)
		_character_buttons[id] = character_button

	var preview_content := VBoxContainer.new()
	preview_content.alignment = BoxContainer.ALIGNMENT_CENTER
	preview_content.add_theme_constant_override("separation", 8)
	preview_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(preview_content)
	var preview_area := Control.new()
	preview_area.custom_minimum_size = Vector2(500, 210)
	preview_area.clip_contents = true
	preview_content.add_child(preview_area)
	_character_preview = Node2D.new()
	_character_preview.position = Vector2(250, 110)
	_character_preview.scale = Vector2(2.5, 2.5)
	preview_area.add_child(_character_preview)
	_character_info = FFAUIStyle.make_label("", 17, Color(0.88, 0.91, 1.0))
	_character_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_content.add_child(_character_info)
	_character_menu.hide()
	_refresh_character_menu(Net.local_character)

func _build_home_character_preview(root: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	var preview_area := Control.new()
	preview_area.custom_minimum_size = Vector2(430, 300)
	preview_area.mouse_filter = Control.MOUSE_FILTER_STOP
	preview_area.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	preview_area.gui_input.connect(_on_home_preview_input)
	center.add_child(preview_area)
	_home_preview_card = preview_area
	_home_preview = Node2D.new()
	_home_preview.position = Vector2(215, 150)
	_home_preview.scale = Vector2(2.8, 2.8)
	preview_area.add_child(_home_preview)
	_update_character_preview(Net.local_character)

func _on_home_preview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_character_menu()
	elif event is InputEventScreenTouch and event.pressed:
		_open_character_menu()

func _open_character_menu() -> void:
	if _character_menu.visible:
		return
	if _character_transition != null and _character_transition.is_running():
		_character_transition.kill()
	_profile_panel.hide()
	_character_menu.show()
	_character_menu.pivot_offset = _character_menu.custom_minimum_size * 0.5
	_character_menu.scale = Vector2(0.96, 0.96)
	_character_menu.modulate = Color(1, 1, 1, 0)
	_home_preview_card.modulate = Color.WHITE
	_character_transition = create_tween().set_parallel(true)
	_character_transition.tween_property(_character_menu, "modulate", Color.WHITE, 0.2)
	_character_transition.tween_property(_character_menu, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_character_transition.tween_property(_home_preview_card, "modulate", Color(1, 1, 1, 0), 0.16)
	_character_transition.set_parallel(false).tween_callback(_finish_character_menu_open)

func _open_characters_from_server_menu() -> void:
	_return_to_server_menu_after_characters = true
	_multiplayer_menu.hide()
	_open_character_menu()

func _close_character_menu() -> void:
	if not _character_menu.visible:
		_home_preview_card.show()
		return
	if _character_transition != null and _character_transition.is_running():
		_character_transition.kill()
	_home_preview_card.show()
	_home_preview_card.modulate = Color(1, 1, 1, 0)
	_character_transition = create_tween().set_parallel(true)
	_character_transition.tween_property(_character_menu, "modulate", Color(1, 1, 1, 0), 0.16)
	_character_transition.tween_property(_character_menu, "scale", Vector2(0.96, 0.96), 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_character_transition.tween_property(_home_preview_card, "modulate", Color.WHITE, 0.2)
	_character_transition.set_parallel(false).tween_callback(_finish_character_menu_close)

func _finish_character_menu_open() -> void:
	_home_preview_card.hide()
	_home_preview_card.modulate = Color.WHITE

func _finish_character_menu_close() -> void:
	_character_menu.hide()
	_character_menu.modulate = Color.WHITE
	_character_menu.scale = Vector2.ONE
	_home_preview_card.show()
	if _return_to_server_menu_after_characters:
		_return_to_server_menu_after_characters = false
		_multiplayer_menu.open_from_main_menu()

func _toggle_profile_panel() -> void:
	_profile_panel.visible = not _profile_panel.visible
	if _profile_panel.visible:
		_name_input.text = Net.local_name
		_name_input.grab_focus()
		_name_input.caret_column = _name_input.text.length()

func _save_player_name() -> void:
	var player_name := _name_input.text.strip_edges()
	if player_name.is_empty():
		player_name = "Player"
	Net.local_name = player_name.left(16)
	_username_label.text = Net.local_name
	if is_instance_valid(_multiplayer_menu):
		_multiplayer_menu.set_player_name_from_menu(Net.local_name)
	_save_profile()
	_profile_panel.hide()

func _on_character_selected(id: String) -> void:
	Net.set_my_character(id)
	_refresh_character_menu(id)
	_save_profile()

func _refresh_character_menu(id: String) -> void:
	for character_id in _character_buttons:
		(_character_buttons[character_id] as Button).set_pressed_no_signal(character_id == id)
	if _character_info != null:
		var stats := FFACharacters.stats(id)
		var damage := str(stats["damage"])
		if float(stats["damage_far"]) >= 0.0:
			damage = "%d–%d" % [stats["damage"], int(stats["damage_far"])]
		if int(stats["pellets"]) > 1:
			damage += " ×%d pellets" % int(stats["pellets"])
		_character_info.text = "HEALTH  %d HP   •   DAMAGE  %s\nSPEED  %s   •   MAGAZINE  %d\nFIRE DELAY  %.2fs   •   RELOAD  %.1fs\nULTIMATE  %s" % [
			int(stats["health"]), damage,
			str(stats["speed_tier"]).capitalize(), int(stats["magazine"]), float(stats["fire_rate"]),
			float(stats["reload_time"]), str(stats["ult_text"])]
		_update_character_preview(id)

func _update_character_preview(id: String) -> void:
	_update_preview_skin(_character_preview, id)
	_update_preview_skin(_home_preview, id)

func _update_preview_skin(preview: Node2D, id: String) -> void:
	if preview == null:
		return
	for child in preview.get_children():
		child.queue_free()
	var stats := FFACharacters.stats(id)
	var skin: Array = stats["skin"]
	var body_scale := float(stats["body_scale"]) * 1.1
	if skin.is_empty():
		skin = [
			{"position": Vector2(-9.63, 0), "scale": Vector2(0.78, 0.62), "z": 1, "role": "back",
				"polygon": [Vector2(-19.03, -26.92), Vector2(4.41, -8.08), Vector2(4.41, 8.08), Vector2(-19.03, 26.92)]},
			{"position": Vector2.ZERO, "scale": Vector2.ONE, "z": 2, "role": "core",
				"polygon": [Vector2(-16, -19), Vector2(-6.18, -23.33), Vector2(22.03, 0), Vector2(-6.18, 23.33), Vector2(-16, 19)]},
			{"position": Vector2(30.4833, 0.641026), "scale": Vector2(0.782184, 0.619048), "z": 1, "role": "back",
				"polygon": [Vector2(-25.5754, -33.3286), Vector2(14.8912, -1.0355), Vector2(-25.5754, 31.2576), Vector2(-40.4755, -1.0355)]},
		]
	for part in skin:
		var polygon := Polygon2D.new()
		polygon.position = part.get("position", Vector2.ZERO) * body_scale
		polygon.scale = part.get("scale", Vector2.ONE) * body_scale
		polygon.z_index = int(part.get("z", 1))
		polygon.polygon = PackedVector2Array(part.get("polygon", []))
		polygon.color = FFAConfig.glow(PLAYER_COLOR.lightened(0.45)) if str(part.get("role", "back")) == "core" else FFAConfig.glow(PLAYER_COLOR)
		preview.add_child(polygon)

func _save_profile() -> void:
	var config := ConfigFile.new()
	config.load(PROFILE_PATH)
	config.set_value("ffa", "name", Net.local_name)
	config.set_value("ffa", "character", Net.local_character)
	config.save(PROFILE_PATH)

func _load_profile() -> void:
	var config := ConfigFile.new()
	if config.load(PROFILE_PATH) != OK:
		return
	Net.local_name = str(config.get_value("ffa", "name", Net.local_name)).strip_edges()
	if Net.local_name.is_empty():
		Net.local_name = "Player"
	var saved_character := str(config.get_value("ffa", "character", Net.local_character))
	if FFACharacters.exists(saved_character):
		Net.local_character = saved_character

func _on_ffa_button_pressed() -> void:
	if _character_menu != null and _character_menu.visible:
		_close_character_menu()
	if is_instance_valid(_multiplayer_menu):
		_multiplayer_menu.open_from_main_menu()

func _on_back_pressed() -> void:
	hide()

func _on_boss_button_pressed() -> void:
	Global.selected_gamemode = "boss"
	get_tree().change_scene_to_file(GAME_SCENE)

func _on_score_button_pressed() -> void:
	Global.selected_gamemode = "score"
	get_tree().change_scene_to_file(GAME_SCENE)

func _on_trainn_button_pressed() -> void:
	Global.selected_gamemode = "train"
	get_tree().change_scene_to_file(GAME_SCENE)
