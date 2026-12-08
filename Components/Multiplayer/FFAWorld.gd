extends Node2D
class_name FFAWorld
## Free-For-All arena: last player standing wins the ROUND, first to
## `rounds_to_win` round wins takes the GAME. All numbers are in FFAConfig.
##
## Authority model
##   * Every peer moves/aims its own player (replicated by FFAPlayer/Sync).
##   * The server validates shots + ammo, applies damage, decides who is
##     eliminated, runs the round flow and decides when the game ends.

const PLAYER_SCENE := preload("res://Components/Multiplayer/FFAPlayer.tscn")
const BULLET_SCENE := preload("res://Components/Multiplayer/FFABullet.tscn")
const EXPLODE_PAR := preload("res://Components/Explosions/ExplodePar.tscn")
const SHOOT_PART := preload("res://Components/Explosions/shoot_part.tscn")
const NUM_POPUP := preload("res://Components/UI/MyWorldUI/NumPopup.tscn")
const JOYSTICK := preload("res://Components/JoyStick/joystick.tscn")
const GAME_THEME := preload("res://Assets/Res/GameTheme.tres")
const SFX_SHOOT := preload("res://Assets/Sounds/Shoot25.wav")

enum Phase { WAITING, COUNTDOWN, FIGHT, ROUND_END, MATCH_END }

var arena := FFAConfig.map_rect()

var phase := Phase.WAITING
var match_active := false      # true only while the round is being fought
var movement_locked := false   # true during the pre-round countdown
var ended := false             # the whole game is over
var menu_open := false
var touch_mode := false

var rounds_to_win := FFAConfig.ROUNDS_TO_WIN
var round_time := FFAConfig.ROUND_TIME_LIMIT
var round_number := 0
var scores: Dictionary = {}    # peer_id -> {"wins": int}

var players_node: Node2D
var bullets_node: Node2D
var spawner: MultiplayerSpawner
var camera: FFACamera
var move_joystick: Joystick
var aim_joystick: Joystick

# server-only
var _started_with := 0
var _round_over := false
var _time_left := 0.0
var _last_time_sent := -1

var _time_display := -1
var _dash_requested := false
var _reload_requested := false
var _board_cache := ""
var _banner_tween: Tween

# HUD
var _round_label: Label
var _banner: Label
var _respawn_label: Label
var _board: RichTextLabel
var _feed: VBoxContainer
var _health_bar: ProgressBar
var _ammo_label: Label
var _ammo_bar: ProgressBar
var _dash_bar: ProgressBar
var _bars_box: VBoxContainer
var _menu_panel: PanelContainer
var _results_panel: PanelContainer
var _results_title: Label
var _results_board: RichTextLabel
var _results_host_box: HBoxContainer
var _results_wait: Label

# ------------------------------------------------------------------ setup

func _ready() -> void:
	Engine.time_scale = 1.0
	touch_mode = OS.has_feature("mobile")
	_ensure_input_actions()
	# Allows pressing F6 on this scene in the editor for a quick solo test.
	if not Net.is_online():
		Net.host_game()
		Net.in_match = true
	rounds_to_win = maxi(int(Net.settings.get("rounds_to_win", FFAConfig.ROUNDS_TO_WIN)), 1)
	round_time = maxi(int(Net.settings.get("round_time", FFAConfig.ROUND_TIME_LIMIT)), 0)

	#_build_environment()
	_build_camera()
	_build_arena()
	_build_networking()
	_build_hud()
	if touch_mode:
		_build_touch_controls()

	multiplayer.peer_disconnected.connect(_on_peer_left)
	if multiplayer.is_server():
		Net.all_peers_loaded.connect(_begin_match, CONNECT_ONE_SHOT)
	Net.notify_world_ready()

## The "reload" action is also added to project.godot; this is only a safety net.
func _ensure_input_actions() -> void:
	if InputMap.has_action("reload"):
		return
	InputMap.add_action("reload")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_R
	InputMap.action_add_event("reload", ev)

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CANVAS
	env.glow_enabled = true
	env.glow_normalized = true
	env.set_glow_level(1, 2.3)
	env.set_glow_level(2, 5.0)
	env.set_glow_level(3, 11.0)
	env.set_glow_level(4, 0.0)
	env.glow_intensity = 2.04
	env.glow_strength = 0.66
	env.glow_bloom = 0.58
	env.glow_hdr_threshold = 1.08
	env.glow_hdr_scale = 1.54
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

func _build_camera() -> void:
	camera = FFACamera.new()
	camera.name = "Camera"
	camera.world = self
	add_child(camera)

func _rect_points(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])

func _build_arena() -> void:
	var outside := Polygon2D.new()
	outside.color = Color("#121630")
	outside.z_index = -12
	outside.polygon = _rect_points(arena.grow(FFAConfig.MAP_SIZE))
	add_child(outside)

	var floor_poly := Polygon2D.new()
	floor_poly.color = Color("#161b3b")
	floor_poly.z_index = -10
	floor_poly.polygon = _rect_points(arena)
	add_child(floor_poly)

	var t := FFAConfig.WALL_THICKNESS
	_add_wall(Rect2(arena.position.x - t, arena.position.y - t, arena.size.x + t * 2.0, t))
	_add_wall(Rect2(arena.position.x - t, arena.end.y, arena.size.x + t * 2.0, t))
	_add_wall(Rect2(arena.position.x - t, arena.position.y, t, arena.size.y))
	_add_wall(Rect2(arena.end.x, arena.position.y, t, arena.size.y))

	for p in FFAConfig.PILLARS:
		_add_pillar(p[0], p[1])
	queue_redraw()

func _add_wall(rect: Rect2) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = rect.get_center()
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = rect.size
	cs.shape = rs
	body.add_child(cs)
	add_child(body)
	return body

func _add_pillar(center: Vector2, size: Vector2) -> void:
	var body := _add_wall(Rect2(center - size / 2.0, size))
	var h := size / 2.0
	var pts := PackedVector2Array([Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)])
	var fill := Polygon2D.new()
	fill.polygon = pts
	fill.color = Color("#121630")
	fill.z_index = -5
	body.add_child(fill)
	var outline := Line2D.new()
	outline.points = pts
	outline.closed = true
	outline.width = 5.0
	outline.default_color = Color(0.135, 0.15, 0.25, 0.0) #outline
	outline.z_index = -4
	body.add_child(outline)

func _draw() -> void:
	var grid := Color(1.0, 1.0, 1.0, 0.0)
	var cells := maxi(roundi(arena.size.x / 200.0), 1)
	var step := arena.size.x / cells
	for i in cells + 1:
		var x := arena.position.x + step * i
		var y := arena.position.y + step * i
		draw_line(Vector2(x, arena.position.y), Vector2(x, arena.end.y), grid, 2.0)
		draw_line(Vector2(arena.position.x, y), Vector2(arena.end.x, y), grid, 2.0)
	draw_rect(arena, Color(0.135, 0.15, 0.25, 0.0), false, 6.0) #outline

func _build_networking() -> void:
	players_node = Node2D.new()
	players_node.name = "Players"
	add_child(players_node)
	bullets_node = Node2D.new()
	bullets_node.name = "Bullets"
	add_child(bullets_node)
	spawner = MultiplayerSpawner.new()
	spawner.name = "Spawner"
	add_child(spawner)
	spawner.spawn_path = spawner.get_path_to(players_node)
	spawner.spawn_function = _spawn_player

## Runs on every peer whenever the server spawns a player.
func _spawn_player(data: Variant) -> Node:
	var p: FFAPlayer = PLAYER_SCENE.instantiate()
	p.name = str(int(data["id"]))
	p.position = data["pos"]
	p.net_pos = data["pos"]
	p.world = self
	return p

func get_player(id: int) -> FFAPlayer:
	return players_node.get_node_or_null(str(id)) as FFAPlayer

func get_local_player() -> FFAPlayer:
	return get_player(multiplayer.get_unique_id())

## Living players, sorted by peer id (used by the spectator camera and round logic).
func get_alive_players() -> Array[FFAPlayer]:
	var out: Array[FFAPlayer] = []
	for child in players_node.get_children():
		var p := child as FFAPlayer
		if p != null and p.alive and not p.is_queued_for_deletion():
			out.append(p)
	out.sort_custom(func(a: FFAPlayer, b: FFAPlayer) -> bool: return a.peer_id < b.peer_id)
	return out

# ------------------------------------------------------------------ input helpers

func get_move_input() -> Vector2:
	if touch_mode and move_joystick != null:
		return move_joystick.pos_vector
	return Input.get_vector("move left", "move right", "move up", "move down")

func consume_dash_request() -> bool:
	var r := _dash_requested
	_dash_requested = false
	return r

func consume_reload_request() -> bool:
	var r := _reload_requested
	_reload_requested = false
	return r

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not ended:
		_set_menu(not menu_open)

func _set_menu(open: bool) -> void:
	menu_open = open
	_menu_panel.visible = open

# ------------------------------------------------------------------ effects

func play_sfx(stream: AudioStream, volume_db: float = -6.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = volume_db
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

func burst(pos: Vector2, color: Color, amount: int, s: float) -> void:
	var p: CPUParticles2D = EXPLODE_PAR.instantiate()
	p.position = pos
	p.modulate = color
	p.amount = amount
	p.scale = Vector2(s, s)
	add_child(p)
	p.emitting = true
	get_tree().create_timer(3.0).timeout.connect(p.queue_free)

func popup_text(pos: Vector2, text: String, color: Color) -> void:
	var pop: PopupText = NUM_POPUP.instantiate()
	pop.popup(pos, text, color)
	add_child(pop)

func shake(strength: float) -> void:
	if camera != null:
		camera.apply_shake(strength)

# ------------------------------------------------------------------ bullets

func spawn_bullet(owner_id: int, pos: Vector2, dir: Vector2) -> void:
	var b: FFABullet = BULLET_SCENE.instantiate()
	b.owner_id = owner_id
	b.position = pos
	b.direction = dir
	b.color = Net.get_player_color(owner_id)
	b.impacted.connect(_on_bullet_impact)
	bullets_node.add_child(b)
	var sp: CPUParticles2D = SHOOT_PART.instantiate()
	sp.position = pos
	sp.modulate = b.color
	add_child(sp)
	sp.emitting = true
	get_tree().create_timer(2.0).timeout.connect(sp.queue_free)
	play_sfx(SFX_SHOOT, -14.0)

func _on_bullet_impact(pos: Vector2, color: Color) -> void:
	burst(pos, color, 4, 0.45)

@rpc("authority", "call_local", "reliable")
func broadcast_bullet(owner_id: int, pos: Vector2, dir: Vector2) -> void:
	# The shooter's own client already showed this shot immediately.
	if owner_id == multiplayer.get_unique_id() and not multiplayer.is_server():
		return
	spawn_bullet(owner_id, pos, dir)

# ------------------------------------------------------------------ match flow (server)

func _begin_match() -> void:
	var ids: Array = Net.players.keys()
	ids.sort()
	_started_with = ids.size()
	scores.clear()
	var spots := _assign_spawns(ids)
	for id in ids:
		scores[id] = {"wins": 0}
		spawner.spawn({"id": id, "pos": spots[id]})
	_sync_scores.rpc(scores)
	round_number = 0
	_start_round(false)

## Gives every player a spawn point; the first points are far apart, and the
## layout is randomly mirrored so rounds don't always start the same way.
func _assign_spawns(ids: Array) -> Dictionary:
	var order := FFAConfig.spawn_points()
	var flip := Vector2(1.0 if randf() < 0.5 else -1.0, 1.0 if randf() < 0.5 else -1.0)
	var spots: Array[Vector2] = []
	for i in ids.size():
		spots.append(order[i % order.size()] * flip)
	spots.shuffle()
	var out := {}
	for i in ids.size():
		out[ids[i]] = spots[i]
	return out

func _start_round(reset_players: bool) -> void:
	round_number += 1
	_round_over = false
	if reset_players:
		var ids: Array = scores.keys()
		ids.sort()
		var spots := _assign_spawns(ids)
		for id in ids:
			var p := get_player(id)
			if p != null:
				p.reset_for_round.rpc(spots[id])
	_new_round.rpc(round_number)
	_set_phase.rpc(Phase.COUNTDOWN)
	_show_banner.rpc("ROUND %d" % round_number, FFAConfig.ROUND_INTRO_TIME, Color.WHITE, 110)
	await get_tree().create_timer(FFAConfig.ROUND_INTRO_TIME).timeout
	for i in range(FFAConfig.COUNTDOWN, 0, -1):
		if ended or not is_inside_tree():
			return
		_show_banner.rpc(str(i), 0.9, Color.WHITE, 150)
		await get_tree().create_timer(1.0).timeout
	if ended or not is_inside_tree():
		return
	_time_left = float(round_time)
	_last_time_sent = -1
	_sync_time.rpc(round_time if round_time > 0 else -1)
	_show_banner.rpc("FIGHT!", 1.0, Color.WHITE, 150)
	_set_phase.rpc(Phase.FIGHT)
	_check_round_end()   # covers someone leaving during the countdown

## Called by FFAPlayer on the server when a player's health hits 0.
func server_player_died(victim: int, killer: int) -> void:
	if ended or _round_over:
		return
	_announce_kill.rpc(killer, victim)
	var p := get_player(victim)
	if p != null:
		p.die.rpc(killer)
	_check_round_end()

func _check_round_end() -> void:
	if ended or _round_over or phase != Phase.FIGHT or _started_with < 2:
		return
	var alive: Array[FFAPlayer] = []
	for p in get_alive_players():
		if scores.has(p.peer_id):
			alive.append(p)
	if alive.size() > 1:
		return
	_end_round(alive[0].peer_id if alive.size() == 1 else -1)

func _end_round(winner: int) -> void:
	if ended or _round_over:
		return
	_round_over = true
	_set_phase.rpc(Phase.ROUND_END)
	if winner != -1 and scores.has(winner):
		scores[winner]["wins"] = int(scores[winner]["wins"]) + 1
	_sync_scores.rpc(scores)
	if winner == -1 or not scores.has(winner):
		_show_banner.rpc("ROUND DRAW", FFAConfig.ROUND_END_DELAY, Color(0.8, 0.8, 0.8), 80)
	else:
		_show_banner.rpc("%s WINS THE ROUND" % Net.get_player_name(winner).to_upper(),
			FFAConfig.ROUND_END_DELAY, Net.get_player_color(winner).lightened(0.3), 70)
		if int(scores[winner]["wins"]) >= rounds_to_win:
			await get_tree().create_timer(minf(FFAConfig.ROUND_END_DELAY, 2.0)).timeout
			_finish_match(winner)
			return
	await get_tree().create_timer(FFAConfig.ROUND_END_DELAY).timeout
	if ended or not is_inside_tree():
		return
	_start_round(true)

func _finish_match(winner: int) -> void:
	if ended:
		return
	ended = true
	_end_match.rpc(winner, scores)

func _on_peer_left(id: int) -> void:
	if not multiplayer.is_server():
		return
	var p := get_player(id)
	if p != null:
		p.queue_free()
	scores.erase(id)
	_sync_scores.rpc(scores)
	if ended or _started_with < 2:
		return
	if scores.size() <= 1:
		# everybody else left: the last one standing takes the game
		_finish_match(scores.keys()[0] if scores.size() == 1 else -1)
		return
	_check_round_end()

func _process(delta: float) -> void:
	if multiplayer.is_server() and phase == Phase.FIGHT and not _round_over and round_time > 0:
		_time_left -= delta
		var secs := int(ceil(maxf(_time_left, 0.0)))
		if secs != _last_time_sent:
			_last_time_sent = secs
			_sync_time.rpc(secs)
		if _time_left <= 0.0:
			_end_round(-1)
	_update_hud()

# ------------------------------------------------------------------ match flow (RPCs)

@rpc("authority", "call_local", "reliable")
func _sync_scores(data: Dictionary) -> void:
	scores = data

@rpc("authority", "call_local", "unreliable")
func _sync_time(seconds: int) -> void:
	_time_display = seconds

@rpc("authority", "call_local", "reliable")
func _set_phase(value: int) -> void:
	phase = value as Phase
	match_active = phase == Phase.FIGHT
	movement_locked = phase == Phase.COUNTDOWN

@rpc("authority", "call_local", "reliable")
func _new_round(n: int) -> void:
	round_number = n
	for b in bullets_node.get_children():
		b.queue_free()

@rpc("authority", "call_local", "reliable")
func _show_banner(text: String, seconds: float, tint: Color, font_size: int) -> void:
	_banner.text = text
	_banner.add_theme_font_size_override("font_size", font_size)
	_banner.add_theme_color_override("font_color", tint)
	_banner.show()
	_banner.modulate.a = 1.0
	_banner.pivot_offset = _banner.size / 2.0
	_banner.scale = Vector2(1.5, 1.5)
	if _banner_tween != null:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "scale", Vector2.ONE, 0.2)
	_banner_tween.tween_interval(maxf(seconds - 0.5, 0.1))
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.3)
	_banner_tween.tween_callback(_banner.hide)

@rpc("authority", "call_local", "reliable")
func _announce_kill(killer: int, victim: int) -> void:
	var line := RichTextLabel.new()
	line.bbcode_enabled = true
	line.fit_content = true
	line.scroll_active = false
	line.custom_minimum_size = Vector2(380, 0)
	line.add_theme_font_size_override("normal_font_size", 24)
	if killer == victim:
		line.append_text("%s [color=#aaaaaa]self-destructed[/color]" % _colored_name(victim))
	else:
		line.append_text("%s [color=#aaaaaa]eliminated[/color] %s" % [_colored_name(killer), _colored_name(victim)])
	_feed.add_child(line)
	while _feed.get_child_count() > 5:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	var tw := create_tween()
	tw.tween_interval(4.0)
	tw.tween_property(line, "modulate:a", 0.0, 0.5)
	tw.tween_callback(line.queue_free)

@rpc("authority", "call_local", "reliable")
func _end_match(winner: int, data: Dictionary) -> void:
	ended = true
	phase = Phase.MATCH_END
	match_active = false
	movement_locked = false
	scores = data
	_set_menu(false)
	_banner.hide()
	if winner == -1:
		_results_title.text = "DRAW"
		_results_title.remove_theme_color_override("font_color")
	else:
		_results_title.text = "%s WINS THE GAME!" % Net.get_player_name(winner).to_upper()
		_results_title.add_theme_color_override("font_color", Net.get_player_color(winner).lightened(0.3))
	_results_board.text = ""
	_results_board.append_text(_board_bbcode(scores, false))
	_results_host_box.visible = multiplayer.is_server()
	_results_wait.visible = not multiplayer.is_server()
	_results_panel.show()

# ------------------------------------------------------------------ HUD

func _colored_name(id: int) -> String:
	return "[color=#%s]%s[/color]" % [Net.get_player_color(id).to_html(false),
		Net.get_player_name(id).replace("[", "[lb]")]

func _board_bbcode(data: Dictionary, show_dead: bool = true) -> String:
	var ids: Array = data.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		var wa := int(data[a]["wins"])
		var wb := int(data[b]["wins"])
		return wa > wb if wa != wb else a < b)
	var out := ""
	for id in ids:
		var me: bool = id == multiplayer.get_unique_id()
		var name_bb := _colored_name(id)
		var p := get_player(id)
		if show_dead and p != null and not p.alive and phase in [Phase.FIGHT, Phase.ROUND_END]:
			name_bb = "[s]%s[/s]" % name_bb
		var line: String = "%s   %d / %d" % [name_bb, int(data[id]["wins"]), rounds_to_win]
		out += ("[b]%s[/b]" % line if me else line) + "\n"
	return out.strip_edges()

func _make_label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var root := Control.new()
	root.theme = GAME_THEME
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_round_label = _make_label(34)
	_round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_round_label)
	_round_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_round_label.custom_minimum_size = Vector2(600, 0)
	_round_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_round_label.offset_top = 10

	_banner = _make_label(130)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner.hide()
	root.add_child(_banner)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner.custom_minimum_size = Vector2(700, 200)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH

	_respawn_label = _make_label(34)
	_respawn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_respawn_label.hide()
	root.add_child(_respawn_label)
	_respawn_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_respawn_label.custom_minimum_size = Vector2(900, 0)
	_respawn_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_respawn_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_respawn_label.offset_bottom = -24

	_board = RichTextLabel.new()
	_board.bbcode_enabled = true
	_board.fit_content = true
	_board.scroll_active = false
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.add_theme_font_size_override("normal_font_size", 24)
	_board.add_theme_font_size_override("bold_font_size", 24)
	root.add_child(_board)
	_board.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_board.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_board.offset_left = -420
	_board.offset_right = -14
	_board.offset_top = 12

	_feed = VBoxContainer.new()
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)
	_feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_feed.offset_left = 14
	_feed.offset_top = 76

	_bars_box = VBoxContainer.new()
	_bars_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars_box.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(_bars_box)
	_bars_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_bars_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_bars_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bars_box.offset_bottom = -18
	_ammo_label = _make_label(26)
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bars_box.add_child(_ammo_label)
	_health_bar = ProgressBar.new()
	_health_bar.custom_minimum_size = Vector2(380, 26)
	_health_bar.max_value = FFAConfig.PLAYER_MAX_HEALTH
	_health_bar.show_percentage = false
	_health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars_box.add_child(_health_bar)
	_ammo_bar = ProgressBar.new()
	_ammo_bar.custom_minimum_size = Vector2(380, 14)
	_ammo_bar.max_value = FFAConfig.MAGAZINE_SIZE
	_ammo_bar.step = 0.01
	_ammo_bar.show_percentage = false
	_ammo_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars_box.add_child(_ammo_bar)
	_dash_bar = ProgressBar.new()
	_dash_bar.custom_minimum_size = Vector2(380, 12)
	_dash_bar.max_value = 1.0
	_dash_bar.show_percentage = false
	_dash_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars_box.add_child(_dash_bar)

	_menu_panel = _make_panel(root)
	var mv := _menu_panel.get_child(0) as VBoxContainer
	mv.add_child(_title_label("Paused menu"))
	mv.add_child(_make_button("Resume", func(): _set_menu(false)))
	mv.add_child(_make_button("Leave match", _leave))

	_results_panel = _make_panel(root)
	var rv := _results_panel.get_child(0) as VBoxContainer
	_results_title = _title_label("")
	rv.add_child(_results_title)
	_results_board = RichTextLabel.new()
	_results_board.bbcode_enabled = true
	_results_board.fit_content = true
	_results_board.scroll_active = false
	_results_board.custom_minimum_size = Vector2(520, 0)
	_results_board.add_theme_font_size_override("normal_font_size", 26)
	rv.add_child(_results_board)
	_results_host_box = HBoxContainer.new()
	_results_host_box.add_theme_constant_override("separation", 12)
	_results_host_box.add_child(_make_button("Rematch", Net.start_match))
	_results_host_box.add_child(_make_button("Back to lobby", Net.return_to_lobby))
	rv.add_child(_results_host_box)
	_results_wait = _make_label(24)
	_results_wait.text = "Waiting for the host..."
	_results_wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(_results_wait)
	rv.add_child(_make_button("Leave", _leave))

func _make_panel(root: Control) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.hide()
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var margin_box := VBoxContainer.new()
	margin_box.add_theme_constant_override("separation", 14)
	panel.add_child(margin_box)
	return panel

func _title_label(text: String) -> Label:
	var l := _make_label(48)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _make_button(text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(220, 56)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(callback)
	return b

func _update_hud() -> void:
	# top bar: round + goal (+ round clock)
	var top := "ROUND %d   |   First to %d" % [maxi(round_number, 1), rounds_to_win]
	if round_time > 0 and _time_display >= 0 and phase == Phase.FIGHT:
		top += "   |   %d:%02d" % [_time_display / 60, _time_display % 60]
	_round_label.text = top

	# scoreboard (rebuilt only when it changes)
	var bb := _board_bbcode(scores)
	if bb != _board_cache:
		_board_cache = bb
		_board.text = ""
		_board.append_text(bb)

	var me := get_local_player()
	var show_bars := me != null and me.alive and not ended
	_bars_box.visible = show_bars
	if show_bars:
		_health_bar.value = me.health
		_dash_bar.value = me.get_dash_ratio()
		if me.reloading:
			_ammo_bar.value = me.get_reload_ratio() * FFAConfig.MAGAZINE_SIZE
			_ammo_bar.modulate = Color(1.0, 0.8, 0.4)
			_ammo_label.text = "RELOADING..."
		else:
			_ammo_bar.value = me.ammo
			_ammo_bar.modulate = Color.WHITE
			_ammo_label.text = "%d / %d" % [me.ammo, FFAConfig.MAGAZINE_SIZE]
	var spectating := me != null and not me.alive and not ended and phase in [Phase.FIGHT, Phase.ROUND_END]
	_respawn_label.visible = spectating
	if spectating:
		_respawn_label.text = "Eliminated - spectating (%s to switch)" % ("tap" if touch_mode else "click")

func _leave() -> void:
	Net.leave()
	get_tree().change_scene_to_file(Net.MENU_SCENE)

func _build_touch_controls() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	move_joystick = JOYSTICK.instantiate()
	move_joystick.modulate = Color(0.463749, 0.716895, 0.861328, 1)
	move_joystick.position = Global.controles_data.move
	layer.add_child(move_joystick)
	aim_joystick = JOYSTICK.instantiate()
	aim_joystick.joy_type = "aim"
	aim_joystick.modulate = Color(0.8, 0.397978, 0.376471, 1)
	aim_joystick.position = Global.controles_data.aim
	layer.add_child(aim_joystick)

	var dash := Button.new()
	dash.text = "DASH"
	dash.custom_minimum_size = Vector2(120, 120)
	dash.position = Global.controles_data.dash - Vector2(60, 60)
	dash.modulate.a = 0.7
	dash.button_down.connect(func(): _dash_requested = true)
	layer.add_child(dash)

	var reload := Button.new()
	reload.text = "RELOAD"
	reload.custom_minimum_size = Vector2(120, 120)
	reload.position = Global.controles_data.get("ult", Vector2(1141, 375)) - Vector2(60, 60)
	reload.modulate.a = 0.7
	reload.button_down.connect(func(): _reload_requested = true)
	layer.add_child(reload)

	# phones have no Escape key: small pause button
	var pause_btn := Button.new()
	pause_btn.text = "II"
	pause_btn.custom_minimum_size = Vector2(70, 54)
	pause_btn.position = Vector2(14, 10)
	pause_btn.modulate.a = 0.7
	pause_btn.pressed.connect(func(): if not ended: _set_menu(not menu_open))
	layer.add_child(pause_btn)
