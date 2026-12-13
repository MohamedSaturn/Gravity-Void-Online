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
const EXPLOSION_SCENE := preload("res://Components/Explosions/Explosion.tscn")
const SFX_BOOM := preload("res://Assets/Sounds/Boom.wav")
const FRAGMENT_SCENE := preload("res://Components/Multiplayer/FFAUltimateFragment.tscn")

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
var tween_manager: TweenManager   # shoot_tween() recoil from the original game
var move_joystick: Joystick
var touch_aim_active := false   # aim mode toggled by the touch button
var _dash_btn: FFATouchButton
var _reload_btn: FFATouchButton
var _aim_btn: FFATouchButton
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

# ultimate fragment
var _ult_countdown := -1.0     # server: seconds until the next fragment (-1 = none scheduled)
var _fragment_alive := false   # server: a fragment is currently waiting to be taken
var _fragment: FFAUltimateFragment
var _frag_code := -1           # all peers: -1 hidden, -2 fragment on the map, >= 0 seconds until it drops
var _last_frag_sent := -99     # server: last value sent

# HUD
var _round_label: Label
var _frag_label: Label
var _banner: Label
var _respawn_label: Label
var _board: RichTextLabel
var _feed: VBoxContainer
var _pause_menu: FFAPauseMenu
var _results: FFAResultsPanel

# ------------------------------------------------------------------ setup

func _ready() -> void:
	Engine.time_scale = 1.0
	touch_mode = FFAConfig.is_touch_device()
	_ensure_input_actions()
	# Allows pressing F6 on this scene in the editor for a quick solo test.
	if not Net.is_online():
		Net.host_game()
		Net.in_match = true
	rounds_to_win = maxi(int(Net.settings.get("rounds_to_win", FFAConfig.ROUNDS_TO_WIN)), 1)
	round_time = maxi(int(Net.settings.get("round_time", FFAConfig.ROUND_TIME_LIMIT)), 0)

	tween_manager = TweenManager.new()
	tween_manager.name = "TweenManager"
	add_child(tween_manager)

	_build_environment()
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
	# FFA has its own dash / aim actions so the single-player controls (gadget = right click / G)
	# stay untouched.
	_ensure_key_action("reload", KEY_R)
	_ensure_key_action("ffa_dash", KEY_SPACE)
	_ensure_mouse_action("ffa_aim", MOUSE_BUTTON_RIGHT)

func _ensure_key_action(action: String, key: Key) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)

func _ensure_mouse_action(action: String, button: MouseButton) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)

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
	env.glow_hdr_luminance_cap = 57.73   # same as your MyWorld environment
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
	outside.color = Color(0.0703, 0.08626, 0.19)
	outside.z_index = -12
	outside.polygon = _rect_points(arena.grow(FFAConfig.MAP_SIZE))
	add_child(outside)

	var floor_poly := Polygon2D.new()
	floor_poly.color = Color(0.0862745, 0.105882, 0.231373)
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
	fill.color = Color(0.16, 0.19, 0.38)
	fill.z_index = -5
	body.add_child(fill)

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
	if open:
		_pause_menu.open("Round %d   |   First to %d" % [maxi(round_number, 1), rounds_to_win])
	else:
		_pause_menu.close()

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

func spawn_bullet(owner_id: int, pos: Vector2, dir: Vector2, ult: bool = false, fx: bool = true) -> void:
	var b: FFABullet = BULLET_SCENE.instantiate()
	b.owner_id = owner_id
	b.position = pos
	b.direction = dir
	b.color = Net.get_player_color(owner_id)
	var shooter_stats: Dictionary = FFACharacters.stats(Net.get_player_character(owner_id))
	b.world = self
	b.damage = shooter_stats["damage"]
	b.speed = FFAConfig.BULLET_SPEED * float(shooter_stats["bullet_speed_mult"])
	b.life = FFAConfig.BULLET_RANGE * float(shooter_stats["range_mult"]) / b.speed   # faster bullets still travel the same distance
	b.damage_far = float(shooter_stats["damage_far"])
	b.base_mult = float(shooter_stats["bullet_scale_mult"])
	b.ult = ult
	b.ult_type = shooter_stats["ult_type"] if ult else ""
	b.scale_mult = float(shooter_stats["ult_bullet_scale"]) if ult else 1.0
	b.impacted.connect(_on_bullet_impact)
	bullets_node.add_child(b)
	var shooter := get_player(owner_id)
	if shooter != null and fx:
		tween_manager.shoot_tween(shooter.body)   # recoil: kick back along the aim + squash (once per shot)
	var sp: CPUParticles2D = SHOOT_PART.instantiate()
	sp.position = pos
	sp.modulate = b.color
	add_child(sp)
	sp.emitting = true
	get_tree().create_timer(2.0).timeout.connect(sp.queue_free)
	if fx:
		play_sfx(SFX_SHOOT, -14.0)

func _on_bullet_impact(pos: Vector2, color: Color) -> void:
	burst(pos, color, 4, 0.45)

@rpc("authority", "call_local", "reliable")
func broadcast_bullet(owner_id: int, pos: Vector2, dir: Vector2, ult: bool, fx: bool) -> void:
	# The shooter's own client already showed this shot immediately.
	if owner_id == multiplayer.get_unique_id() and not multiplayer.is_server():
		return
	spawn_bullet(owner_id, pos, dir, ult, fx)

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
	_clear_fragment()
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
	_ult_countdown = FFAConfig.ULT_FIRST_SPAWN_DELAY   # first fragment comes later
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
	_clear_fragment()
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
	if multiplayer.is_server() and phase == Phase.FIGHT and not _round_over and _ult_countdown >= 0.0:
		_ult_countdown -= delta
		if _ult_countdown <= 0.0:
			_spawn_fragment()
	if multiplayer.is_server():
		var code := -1
		if phase == Phase.FIGHT and not _round_over:
			if _fragment_alive:
				code = -2
			elif _ult_countdown >= 0.0:
				code = ceili(_ult_countdown)
		if code != _last_frag_sent:
			_last_frag_sent = code
			_sync_frag_timer.rpc(code)
	if multiplayer.is_server() and phase == Phase.FIGHT and not _round_over and round_time > 0:
		_time_left -= delta
		var secs := int(ceil(maxf(_time_left, 0.0)))
		if secs != _last_time_sent:
			_last_time_sent = secs
			_sync_time.rpc(secs)
		if _time_left <= 0.0:
			_end_round(-1)
	_update_hud()

# ------------------------------------------------------------------ ultimate fragment (server)

func _spawn_fragment() -> void:
	_ult_countdown = -1.0
	_fragment_alive = true
	_show_fragment.rpc(FFAConfig.ULT_SPAWN_POSITION)
	_show_banner.rpc("Fragment Dropped!", 1.8, Color(0.78, 0.68, 1.0), 56)

## Called by the fragment (server only) when a living player touches it.
func server_ultimate_taken(p: FFAPlayer) -> void:
	if not _fragment_alive or phase != Phase.FIGHT or _round_over or not p.alive:
		return
	_fragment_alive = false
	_hide_fragment.rpc(p.peer_id)
	p.activate_ultimate.rpc(float(p.stats["ult_duration"]))
	_announce_ult.rpc(p.peer_id)
	_ult_countdown = FFAConfig.ULT_RESPAWN_DELAY   # next fragment, counted from the pickup

## Explosive ultimate (server): damage every living player near the blast. The damage
## falls off linearly from explosion_damage_max at the centre to explosion_damage_min
## at the edge of the radius. The effect itself uses Explosion.tscn.
func server_explode(pos: Vector2, owner_id: int) -> void:
	if ended or _round_over or phase != Phase.FIGHT:
		return
	var st: Dictionary = FFACharacters.stats(Net.get_player_character(owner_id))
	var radius: float = st["explosion_radius"]
	_show_explosion.rpc(pos, owner_id, radius)
	for p in get_alive_players():
		if p.peer_id == owner_id and not st["explosion_hurts_owner"]:
			continue
		var d := p.global_position.distance_to(pos)
		if d > radius + FFAConfig.PLAYER_RADIUS:
			continue
		var t := clampf(d / radius, 0.0, 1.0)
		var dmg := roundi(lerpf(float(st["explosion_damage_max"]), float(st["explosion_damage_min"]), t))
		if p.alive:
			p.server_take_damage(dmg, owner_id)

func _clear_fragment() -> void:
	_fragment_alive = false
	_ult_countdown = -1.0
	_hide_fragment.rpc(-1)

# ------------------------------------------------------------------ match flow (RPCs)

@rpc("authority", "call_local", "reliable")
func _sync_frag_timer(code: int) -> void:
	_frag_code = code

@rpc("authority", "call_local", "reliable")
func _show_explosion(pos: Vector2, owner_id: int, radius: float) -> void:
	var e := EXPLOSION_SCENE.instantiate() as Area2D
	e.collision_layer = 0   # visual only: Explosion.tscn's own damage code is for single-player
	e.collision_mask = 0
	e.position = pos
	e.scale = Vector2.ONE * (radius / 144.293)
	e.modulate = Net.get_player_color(owner_id).lightened(0.25)
	add_child(e)
	play_sfx(SFX_BOOM, -6.0)
	var me := get_local_player()
	if me != null and me.alive:
		shake(clampf(36.0 * (1.0 - me.global_position.distance_to(pos) / 700.0), 0.0, 36.0))

@rpc("authority", "call_local", "reliable")
func _show_fragment(pos: Vector2) -> void:
	if is_instance_valid(_fragment):
		_fragment.queue_free()
	_fragment = FRAGMENT_SCENE.instantiate()
	_fragment.world = self
	_fragment.position = pos
	add_child(_fragment)

## taker = -1: just remove it (round change). Otherwise play the pickup animation.
@rpc("authority", "call_local", "reliable")
func _hide_fragment(taker: int) -> void:
	if not is_instance_valid(_fragment):
		return
	if taker == -1:
		_fragment.queue_free()
	else:
		_fragment.collect()
	_fragment = null

@rpc("authority", "call_local", "reliable")
func _announce_ult(taker: int) -> void:
	_push_feed("%s [color=#d4c2ff]took the ULTIMATE![/color]" % _colored_name(taker))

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
	touch_aim_active = false
	if _aim_btn != null:
		_aim_btn.active = false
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
	if killer == victim:
		_push_feed("%s [color=#aaaaaa]self-destructed[/color]" % _colored_name(victim))
	else:
		_push_feed("%s [color=#aaaaaa]eliminated[/color] %s" % [_colored_name(killer), _colored_name(victim)])

func _push_feed(bbcode: String) -> void:
	var line := RichTextLabel.new()
	line.bbcode_enabled = true
	line.fit_content = true
	line.scroll_active = false
	line.custom_minimum_size = Vector2(380, 0)
	line.add_theme_font_size_override("normal_font_size", 24)
	line.append_text(bbcode)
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
	_results.show_results(winner, data, rounds_to_win, multiplayer.get_unique_id(), multiplayer.is_server())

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

	_frag_label = _make_label(26)
	_frag_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_frag_label.add_theme_color_override("font_color", Color(0.78, 0.68, 1.0))
	_frag_label.hide()
	root.add_child(_frag_label)
	_frag_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_frag_label.custom_minimum_size = Vector2(600, 0)
	_frag_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_frag_label.offset_top = 52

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

	_pause_menu = FFAPauseMenu.new()
	root.add_child(_pause_menu)
	_pause_menu.resume_pressed.connect(func() -> void: _set_menu(false))
	_pause_menu.leave_pressed.connect(_leave)

	_results = FFAResultsPanel.new()
	root.add_child(_results)
	_results.rematch_pressed.connect(Net.start_match)
	_results.lobby_pressed.connect(Net.return_to_lobby)
	_results.leave_pressed.connect(_leave)

func _update_hud() -> void:
	# top bar: round + goal (+ round clock)
	var top := "ROUND %d   |   First to %d" % [maxi(round_number, 1), rounds_to_win]
	if round_time > 0 and _time_display >= 0 and phase == Phase.FIGHT:
		top += "   |   %d:%02d" % [_time_display / 60, _time_display % 60]
	_round_label.text = top

	# fragment timer
	var show_frag := phase == Phase.FIGHT and _frag_code != -1 and not ended
	_frag_label.visible = show_frag
	if show_frag:
		_frag_label.text = "Fragment on the map!" if _frag_code == -2 else "Next fragment in %ds" % _frag_code

	# scoreboard (rebuilt only when it changes)
	var bb := _board_bbcode(scores)
	if bb != _board_cache:
		_board_cache = bb
		_board.text = ""
		_board.append_text(bb)

	var me := get_local_player()
	if touch_mode and _dash_btn != null:
		var alive_me := me != null and me.alive
		_dash_btn.progress = me.get_dash_ratio() if alive_me else 1.0
		_reload_btn.progress = me.get_reload_ratio() if alive_me else 1.0
	var spectating := me != null and not me.alive and not ended and phase in [Phase.FIGHT, Phase.ROUND_END]
	_respawn_label.visible = spectating
	if spectating:
		_respawn_label.text = "Eliminated - spectating (%s to switch)" % ("tap" if touch_mode else "click")

func _leave() -> void:
	Net.leave()
	Net.go_to_main_menu()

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

	var opacity := float(Global.controles_data.get("opacity", 1.0))
	# dash / reload / aim on the right, pause in the top-left corner
	_dash_btn = _make_touch_button(layer, FFATouchButton.Icon.DASH, Global.controles_data.dash, 120.0, opacity)
	_dash_btn.pressed.connect(func() -> void: _dash_requested = true)
	_reload_btn = _make_touch_button(layer, FFATouchButton.Icon.RELOAD, Global.controles_data.get("ult", Vector2(1141, 375)), 120.0, opacity)
	_reload_btn.pressed.connect(func() -> void: _reload_requested = true)
	_aim_btn = _make_touch_button(layer, FFATouchButton.Icon.AIM, Vector2(1130, 245), 120.0, opacity)
	_aim_btn.toggle_mode = true   # tap = aim mode on, tap again = off (a hold would need a third finger)
	_aim_btn.toggled.connect(func(on: bool) -> void: touch_aim_active = on)
	var pause_btn := _make_touch_button(layer, FFATouchButton.Icon.PAUSE, Vector2(46, 42), 64.0, opacity)
	pause_btn.pressed.connect(func() -> void: if not ended: _set_menu(not menu_open))

func _make_touch_button(layer: CanvasLayer, icon: FFATouchButton.Icon, center: Vector2, diameter: float, opacity: float) -> FFATouchButton:
	var b := FFATouchButton.new()
	b.icon = icon
	b.world = self
	b.custom_minimum_size = Vector2(diameter, diameter)
	b.size = Vector2(diameter, diameter)
	b.position = center - Vector2(diameter, diameter) / 2.0
	b.modulate.a = opacity
	layer.add_child(b)
	return b
