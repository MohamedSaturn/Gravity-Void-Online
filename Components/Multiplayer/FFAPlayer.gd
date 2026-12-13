extends CharacterBody2D
class_name FFAPlayer
## Player used by the Free-For-All mode. All tuning values are in FFAConfig.
## - Movement/aim/ammo: owned by the player's own peer (position replicated by "Sync").
## - Health/death/round reset: decided by the server, announced through RPCs.
## - The server also keeps its own ammo count and refuses shots the client
##   should not have been able to fire (magazine empty / still reloading).

const SFX_DASH := preload("res://Assets/Sounds/dash.wav")
const SFX_HURT := preload("res://Assets/Sounds/huh.wav")
const SFX_BOOM := preload("res://Assets/Sounds/Boom.wav")
const SFX_ULT := preload("res://Assets/Sounds/Ultimate.wav")
const HP_FONT := preload("res://Assets/Fonts/1LilitaOne-Regular.ttf")
const HP_OUTLINE_GREEN := Color(0.272834, 0.366536, 0.225983)   # outline colour from PlayerHpBar.tscn

var peer_id := 0
var stats: Dictionary = FFACharacters.stats(FFACharacters.DEFAULT)   # this player's character (set in _ready)
var max_health := FFAConfig.PLAYER_MAX_HEALTH
var mag_size := FFAConfig.MAGAZINE_SIZE
var player_name := ""
var color := Color.WHITE
var world: FFAWorld

var health := FFAConfig.PLAYER_MAX_HEALTH
var alive := true

# Ultimate buff (set by the server through activate_ultimate on every peer)
var ult_active := false
var _ult_left := 0.0
var _ult_total := FFAConfig.ULT_DURATION
# Skin polygons that change colour with the ultimate / flash when hit:
# each entry = {"node": Polygon2D, "normal": Color, "ult": Color}
var _parts: Array[Dictionary] = []
var _flash_part: Dictionary = {}
var _flash_tween: Tween

# Ammo (owner peer's view, used for the HUD and for firing)
var ammo := FFAConfig.MAGAZINE_SIZE
var reloading := false

# Replicated by the owner peer
var net_pos := Vector2.ZERO
var aim_angle := 0.0
var dash_angle := 0.0   # direction of the current dash (for the dash effect)
var dashing := false:
	set(value):
		if value and not dashing and is_inside_tree():
			if world != null:
				world.play_sfx(SFX_DASH, -8.0)
			_start_dash_fx()
		dashing = value

var _shoot_cd := 0.0
var _dash_cd := 0.0
var _dash_time := 0.0
var _dash_dir := Vector2.RIGHT
var _reload_left := 0.0
var _reload_total := FFAConfig.RELOAD_TIME
var _last_server_shot := -10.0
var _ignore_net_until := 0.0

# Server-side ammo bookkeeping
var _srv_ammo := FFAConfig.MAGAZINE_SIZE
var _srv_reload_end := 0.0   # 0 = not reloading

@onready var visual: Node2D = $Visual            # rotates toward the aim
@onready var body: Node2D = $Visual/Body        # the ship itself: recoil / squash target
@onready var dash_effect: Polygon2D = $DashEffect
@onready var dash_anim: AnimationPlayer = $DashEffect/DashAnimation
@onready var ult_fire: Node2D = $UltimateFire
@onready var fire_anim: AnimationPlayer = $UltimateFire/FireAnimator
@onready var ult_anim: AnimationPlayer = $UltAnimator
@onready var ult_particles: CPUParticles2D = $UltParticles
@onready var heart: Polygon2D = $Visual/Body/Heart
@onready var core: Polygon2D = $Visual/Body/Core
@onready var back: Polygon2D = $Visual/Body/Back
@onready var name_label: Label = $NameLabel
@onready var sync: MultiplayerSynchronizer = $Sync
@onready var shape: CollisionShape2D = $Shape

func _enter_tree() -> void:
	peer_id = name.to_int()
	# The server owns the player node itself, the owning peer owns the input sync.
	$Sync.set_multiplayer_authority(peer_id)
	var cfg := SceneReplicationConfig.new()
	for prop in [".:net_pos", ".:aim_angle", ".:dash_angle", ".:dashing"]:
		var path := NodePath(prop)
		cfg.add_property(path)
		cfg.property_set_spawn(path, false)
		cfg.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	$Sync.replication_config = cfg

func _ready() -> void:
	player_name = Net.get_player_name(peer_id)
	color = Net.get_player_color(peer_id)
	# character stats (the lobby choice is synced to every peer through Net.players)
	stats = FFACharacters.stats(Net.get_player_character(peer_id))
	max_health = stats["health"]
	mag_size = stats["magazine"]
	health = max_health
	ammo = mag_size
	_srv_ammo = mag_size
	_reload_total = stats["reload_time"]
	# character look: overall size (bernard = 1.0)
	var body_scale := float(stats["body_scale"])
	visual.scale = Vector2.ONE * body_scale
	dash_effect.scale *= body_scale
	# the ultimate "heart" keeps Bernard's on-screen size and position on every character
	heart.scale /= body_scale
	heart.position /= body_scale
	_flash_part = {"node": core, "normal": FFAConfig.glow(color.lightened(0.45)), "ult": FFAConfig.glow(color)}
	_parts = [_flash_part]
	core.color = _flash_part["normal"]
	back.color = FFAConfig.glow(color)
	name_label.text = player_name
	name_label.add_theme_color_override("font_color", color.lightened(0.3))
	(shape.shape as CircleShape2D).radius = FFAConfig.PLAYER_RADIUS
	$Visual/Body/attack_type_visible/RangeSprite.color = FFAConfig.glow(color)
	dash_effect.color = Color(color.r, color.g, color.b, 0.3)
	var skin: Array = stats["skin"]
	if not skin.is_empty():
		_apply_skin(skin)
	# ultimate look: the fire / heart / particles use the player's color
	heart.color = color.darkened(0.45)
	ult_particles.modulate = color.lightened(0.2)
	($UltimateFire/Polygon2D as Polygon2D).color = Color(color.darkened(0.6), 0.82)
	($UltimateFire/Polygon2D2 as Polygon2D).color = Color(color.darkened(0.15), 0.42)
	ult_anim.animation_finished.connect(_on_ult_anim_finished)
	_build_bars()
	if net_pos == Vector2.ZERO:
		net_pos = position

func is_local() -> bool:
	return peer_id == multiplayer.get_unique_id()

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

# ---------------------------------------------------------------- per-frame

func _process(delta: float) -> void:
	visual.rotation = aim_angle
	if ult_active:
		_ult_left -= delta
		if _ult_left <= 0.0:
			_end_ultimate(false)
	if dashing:
		dash_effect.rotation = dash_angle
	_update_bars()

## Same effect as DashEffect / "start_dash" in Player.tscn.
func _start_dash_fx() -> void:
	if dash_anim == null:
		return
	dash_effect.color = Color(color.r, color.g, color.b, 0.3)
	dash_effect.rotation = dash_angle
	dash_anim.play("start_dash")

func _stop_dash_fx() -> void:
	if dash_anim == null:
		return
	dash_anim.stop()
	dash_effect.hide()

func _physics_process(delta: float) -> void:
	if not alive:
		return
	if is_local():
		_local_control(delta)
		net_pos = position
	else:
		if _now() >= _ignore_net_until:
			if position.distance_to(net_pos) > 250.0:
				position = net_pos
			else:
				position = position.lerp(net_pos, clampf(20.0 * delta, 0.0, 1.0))

func _local_control(delta: float) -> void:
	var can_act := world != null and world.match_active and not world.menu_open
	var can_move := world != null and not world.menu_open and not world.movement_locked
	_shoot_cd = maxf(_shoot_cd - delta, 0.0)
	_dash_cd = maxf(_dash_cd - delta, 0.0)

	if reloading:
		_reload_left -= delta
		if _reload_left <= 0.0:
			_finish_reload()

	var move_input := world.get_move_input() if can_move else Vector2.ZERO
	if _dash_time > 0.0:
		_dash_time -= delta
		velocity = _dash_dir * FFAConfig.DASH_SPEED
		if _dash_time <= 0.0:
			dashing = false
	else:
		if move_input != Vector2.ZERO:
			velocity = velocity.move_toward(move_input * float(stats["move_speed"]), FFAConfig.ACCELERATION * delta)
		else:
			velocity = velocity.move_toward(Vector2.ZERO, FFAConfig.FRICTION * delta)
	move_and_slide()

	var want_fire := false
	if world != null and world.touch_mode:
		if world.aim_joystick.is_pressing and world.aim_joystick.pos_vector != Vector2.ZERO:
			aim_angle = world.aim_joystick.pos_vector.angle()
			want_fire = true
	elif world != null and not world.menu_open:
		aim_angle = (get_global_mouse_position() - global_position).angle()
		want_fire = Input.is_action_pressed("attack")

	# consume touch button presses even when we cannot act, so they don't pile up
	var reload_pressed := Input.is_action_just_pressed("reload") or world.consume_reload_request()
	var dash_pressed := Input.is_action_just_pressed("ffa_dash") or world.consume_dash_request()

	if can_act:
		if reload_pressed:
			_begin_reload()
		if want_fire and _shoot_cd <= 0.0 and not reloading and ammo > 0:
			ammo -= 1
			_shoot_cd = float(stats["fire_rate"])
			_fire_local()
			if ammo <= 0 and FFAConfig.AUTO_RELOAD:
				_begin_reload()
		var ult_dash := ult_active and bool(stats["ult_unlimited_dash"])
		if dash_pressed and (ult_dash or _dash_cd <= 0.0) and _dash_time <= 0.0:
			_dash_dir = move_input if move_input != Vector2.ZERO else Vector2.from_angle(aim_angle)
			dash_angle = _dash_dir.angle()
			_dash_time = FFAConfig.DASH_TIME * (float(stats["ult_dash_range_mult"]) if ult_active else 1.0)
			_dash_cd = 0.0 if ult_dash else FFAConfig.DASH_COOLDOWN
			dashing = true

func get_dash_ratio() -> float:
	return 1.0 - clampf(_dash_cd / FFAConfig.DASH_COOLDOWN, 0.0, 1.0)

func get_reload_ratio() -> float:
	if not reloading:
		return 1.0
	return 1.0 - clampf(_reload_left / maxf(_reload_total, 0.01), 0.0, 1.0)

# ---------------------------------------------------------------- reload

func _reload_time() -> float:
	return float(stats["reload_time"]) * (float(stats["ult_reload_time_mult"]) if ult_active else 1.0)

func _begin_reload() -> void:
	if reloading or ammo >= mag_size:
		return
	reloading = true
	_reload_total = _reload_time()
	_reload_left = _reload_total
	if multiplayer.is_server():
		_server_begin_reload()
	else:
		request_reload.rpc_id(1)

func _finish_reload() -> void:
	reloading = false
	_reload_left = 0.0
	ammo = mag_size

@rpc("any_peer", "call_remote", "reliable")
func request_reload() -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != peer_id:
		return
	_server_begin_reload()

func _server_begin_reload() -> void:
	if _srv_reload_end > 0.0 or _srv_ammo >= mag_size:
		return
	_srv_reload_end = _now() + _reload_time()

# ---------------------------------------------------------------- shooting

## Angles of the bullets of one shot (a single angle for normal guns, a fan for the shotgun).
## `spread_seed` makes the random part identical on the shooter's client and on the server.
func _pellet_angles(angle: float, spread_seed: int) -> Array[float]:
	var n := int(stats["pellets"])
	var fan := deg_to_rad(float(stats["pellet_spread_deg"]))
	var jitter := deg_to_rad(float(stats["random_spread_deg"]))
	var rng := RandomNumberGenerator.new()
	rng.seed = spread_seed
	var out: Array[float] = []
	for i in n:
		var a := angle + fan * (i - (n - 1) / 2.0)
		if jitter > 0.0:
			a += rng.randf_range(-jitter, jitter)   # the bullet does not fly perfectly straight
		out.append(a)
	return out

func _fire_local() -> void:
	var spread_seed := randi()
	if multiplayer.is_server():
		_server_fire(aim_angle, spread_seed)
	else:
		# Show the shot immediately, the server decides whether it really counts.
		var first := true
		for a in _pellet_angles(aim_angle, spread_seed):
			var dir := Vector2.from_angle(a)
			world.spawn_bullet(peer_id, global_position + dir * float(stats["muzzle_distance"]), dir, ult_active, first)
			first = false
		request_fire.rpc_id(1, aim_angle, spread_seed)

@rpc("any_peer", "call_remote", "reliable")
func request_fire(angle: float, spread_seed: int) -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != peer_id:
		return
	_server_fire(angle, spread_seed)

func _server_fire(angle: float, spread_seed: int) -> void:
	if not alive or world == null or not world.match_active:
		return
	var now := _now()
	if now - _last_server_shot < float(stats["fire_rate"]) * 0.8:
		return
	# Reload finished? (small tolerance for network lag)
	if _srv_reload_end > 0.0:
		if now + FFAConfig.RELOAD_LAG_TOLERANCE < _srv_reload_end:
			return
		_srv_reload_end = 0.0
		_srv_ammo = mag_size
	if _srv_ammo <= 0:
		return
	_srv_ammo -= 1
	_last_server_shot = now
	if _srv_ammo <= 0 and FFAConfig.AUTO_RELOAD:
		_server_begin_reload()
	var first := true
	for a in _pellet_angles(angle, spread_seed):
		var dir := Vector2.from_angle(a)
		world.broadcast_bullet.rpc(peer_id, global_position + dir * float(stats["muzzle_distance"]), dir, ult_active, first)
		first = false

# ---------------------------------------------------------------- health (server decides)

func server_take_damage(amount: int, attacker: int) -> void:
	if not multiplayer.is_server() or not alive or world == null or not world.match_active:
		return
	# ultimate damage reduction (Blaster takes 50% less)
	if ult_active:
		amount = maxi(roundi(amount * float(stats["ult_damage_taken_mult"])), 1)
	var dealt := mini(amount, health)
	health = maxi(health - amount, 0)
	_damaged.rpc(health, amount)
	# ultimate life steal: the attacker heals a share of the damage dealt (Blaster 30%)
	var shooter := world.get_player(attacker)
	if shooter != null and shooter != self and shooter.alive and shooter.ult_active:
		var steal := float(shooter.stats["ult_lifesteal"])
		if steal > 0.0:
			shooter.server_heal(roundi(dealt * steal))
	if health <= 0:
		alive = false
		world.server_player_died(peer_id, attacker)

func server_heal(amount: int) -> void:
	if not multiplayer.is_server() or not alive or amount <= 0:
		return
	var healed := mini(amount, max_health - health)
	if healed <= 0:
		return
	health += healed
	_healed.rpc(health, healed)

@rpc("authority", "call_local", "reliable")
func _healed(new_health: int, amount: int) -> void:
	health = new_health
	if world != null:
		world.popup_text(global_position, "+%d" % amount, Color(0.5, 0.9, 0.5))

@rpc("authority", "call_local", "reliable")
func _damaged(new_health: int, amount: int) -> void:
	health = new_health
	if world != null:
		world.popup_text(global_position, str(amount), Color(0.88, 0.45, 0.45))
		world.play_sfx(SFX_HURT, -10.0)
		if is_local():
			world.shake(14.0)
	if _flash_tween != null:
		_flash_tween.kill()
	var flash_node := _flash_part["node"] as Polygon2D
	_flash_tween = create_tween()
	_flash_tween.tween_property(flash_node, "color", Color.WHITE, 0.04)
	_flash_tween.tween_property(flash_node, "color", _part_color(_flash_part), 0.12)

@rpc("authority", "call_local", "reliable")
func die(_killer: int) -> void:
	alive = false
	health = 0
	dashing = false
	reloading = false
	_dash_time = 0.0
	velocity = Vector2.ZERO
	_stop_dash_fx()
	_end_ultimate(true)
	hide()
	shape.set_deferred("disabled", true)
	if world != null:
		world.burst(global_position, color, 20, 1.0)
		world.play_sfx(SFX_BOOM, -6.0)
		world.shake(26.0 if is_local() else 10.0)

## Called by the server at the start of every round (after the first one):
## full health, full magazine, new spawn point.
@rpc("authority", "call_local", "reliable")
func reset_for_round(pos: Vector2) -> void:
	position = pos
	net_pos = pos
	velocity = Vector2.ZERO
	_ignore_net_until = _now() + 0.3
	health = max_health
	alive = true
	dashing = false
	_stop_dash_fx()
	_end_ultimate(true)
	_dash_time = 0.0
	_dash_cd = 0.0
	_shoot_cd = 0.0
	ammo = mag_size
	reloading = false
	_reload_left = 0.0
	_srv_ammo = mag_size
	_srv_reload_end = 0.0
	_last_server_shot = -10.0
	show()
	shape.set_deferred("disabled", false)
	if world != null and world.camera != null:
		world.camera.snap()

# ---------------------------------------------------------------- ultimate

func _part_color(part: Dictionary) -> Color:
	return part["ult"] if ult_active else part["normal"]

## Replaces the default ship polygons with the character's own skin (see FFACharacters).
## role "back" = the player's colour, role "core" = the paler core colour. While the
## ultimate is on, every "core" polygon becomes the player's full colour (like Bernard's
## core does), so the whole skin ends up in one colour.
func _apply_skin(skin: Array) -> void:
	back.hide()
	core.hide()
	$Visual/Body/attack_type_visible.hide()
	_parts.clear()
	var found_flash := false
	var at := heart.get_index()   # keep the ultimate "heart" drawn on top of the skin
	for part in skin:
		var poly := Polygon2D.new()
		poly.position = part["position"]
		poly.scale = part["scale"]
		var role: String = part.get("role", "core" if part.get("core", false) else "back")
		var normal := FFAConfig.glow(color.lightened(0.45)) if role == "core" else FFAConfig.glow(color)
		var entry := {"node": poly, "normal": normal, "ult": FFAConfig.glow(color) if role == "core" else normal}
		poly.color = normal
		poly.z_index = int(part["z"])
		poly.polygon = PackedVector2Array(part["polygon"])
		body.add_child(poly)
		body.move_child(poly, at)
		at += 1
		_parts.append(entry)
		if part.get("core", false):
			_flash_part = entry   # this polygon flashes when hit
			found_flash = true
	if not found_flash and not _parts.is_empty():
		_flash_part = _parts[0]

var _core_tween: Tween

## Fade all skin polygons to the colours of the current state (ultimate on / off).
func _tween_parts(time: float) -> void:
	if _core_tween != null:
		_core_tween.kill()
	_core_tween = create_tween().set_parallel()
	for part in _parts:
		_core_tween.tween_property(part["node"], "color", _part_color(part), time)

## Server tells every peer that this player took the Ultimate Fragment.
@rpc("authority", "call_local", "reliable")
func activate_ultimate(duration: float) -> void:
	ult_active = true
	_ult_left = duration
	_ult_total = duration
	_dash_cd = 0.0
	fire_anim.stop()
	ult_anim.play("activate_ultimate")   # fire + heart + particles fade in (like Player.tscn)
	_tween_parts(0.25)
	if world != null:
		world.burst(global_position, color, 16, 1.0)
		world.play_sfx(SFX_ULT, -8.0)
		world.popup_text(global_position + Vector2(0, -20), "ULTIMATE!", color.lightened(0.35))
		if is_local():
			world.shake(18.0)

func _on_ult_anim_finished(anim_name: StringName) -> void:
	if anim_name == "activate_ultimate" and ult_active:
		fire_anim.play("fire_loop")   # flame keeps flickering while the buff lasts
	elif anim_name == "end_ultimate":
		fire_anim.stop()

## instant = true when the player dies / the round resets (no fade-out).
func _end_ultimate(instant: bool) -> void:
	var was_active := ult_active
	ult_active = false
	_ult_left = 0.0
	if instant:
		fire_anim.stop()
		ult_anim.play("RESET")
		if _core_tween != null:
			_core_tween.kill()
		for part in _parts:
			(part["node"] as Polygon2D).color = part["normal"]
	elif was_active:
		ult_anim.play("end_ultimate")
		_tween_parts(0.25)

# ---------------------------------------------------------------- bars above the ship
# Same look as the bars in Player.tscn: rounded flat style boxes with a soft shadow.
# Health (everyone)  >  ammo / reload progress (you)  >  dash cooldown (you, only while recharging)

const COL_HP_BG := Color(0.1867, 0.25, 0.155, 0.678)
const COL_HP_GREEN := Color(0.5333, 0.6667, 0.4667)
const COL_HP_BG_ENEMY := Color(0.25, 0.09, 0.08, 0.68)
const COL_HP_RED := Color(0.8, 0.31, 0.28)
const COL_AMMO_BG := Color(0.22, 0.0617, 0.0374, 0.49)
const COL_AMMO_FILL := Color(0.7988, 0.4371, 0.376)
const COL_RELOAD_FILL := Color(0.92, 0.72, 0.32)
const COL_DASH_BG := Color(0.0617, 0.0874, 0.22, 0.49)
const COL_DASH_FILL := Color(0.4, 0.5, 0.85)
const COL_ULT_BG := Color(0.14, 0.06, 0.25, 0.5)
const COL_ULT_FILL := Color(0.66, 0.5, 0.96)

var _bars: VBoxContainer
var _hp_bar: ProgressBar
var _hp_fill: StyleBoxFlat
var _hp_label: Label
var _hp_label_settings: LabelSettings
var _hp_shown := -1
var _ammo_bar: ProgressBar
var _dash_bar: ProgressBar
var _ult_bar: ProgressBar
var _ammo_ticks: Control
var _ammo_style_reload := false
var _style_ammo_fill: StyleBoxFlat
var _style_reload_fill: StyleBoxFlat

func _bar_style(c: Color, with_shadow: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(5)
	if with_shadow:
		sb.shadow_color = Color(0, 0, 0, 0.11)
		sb.shadow_size = 3
	return sb

func _make_bar(bar_size: Vector2, bg: Color, fill: StyleBoxFlat, parent: Node = null) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = bar_size
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.show_percentage = false
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_theme_stylebox_override("background", _bar_style(bg, true))
	b.add_theme_stylebox_override("fill", fill)
	(parent if parent != null else _bars).add_child(b)
	return b

func _build_bars() -> void:
	var hp_size := FFAConfig.BAR_SIZE * FFAConfig.HP_BAR_SIZE_MULT
	_bars = VBoxContainer.new()
	_bars.name = "Bars"
	_bars.z_index = 3
	_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars.add_theme_constant_override("separation", FFAConfig.BAR_SEPARATION)
	_bars.custom_minimum_size = Vector2(hp_size.x, 0)
	_bars.position = Vector2(-hp_size.x / 2.0, -90.0)
	add_child(_bars)

	_style_ammo_fill = _bar_style(COL_AMMO_FILL, false)
	_style_reload_fill = _bar_style(COL_RELOAD_FILL, false)

	# green bar = the character you play, red bar = enemies
	var mine := is_local()
	_hp_fill = _bar_style(COL_HP_GREEN if mine else COL_HP_RED, false)
	_hp_bar = _make_bar(hp_size, COL_HP_BG if mine else COL_HP_BG_ENEMY, _hp_fill)
	_hp_bar.max_value = max_health
	_hp_bar.step = 1.0
	_hp_bar.value = health
	# health number: same look as the Label in PlayerHpBar.tscn (Lilita One 27, thick outline,
	# anchored to the bottom-centre of the bar so it sits just above it)
	_hp_label_settings = LabelSettings.new()
	_hp_label_settings.font = HP_FONT
	_hp_label_settings.font_size = 27
	_hp_label_settings.outline_size = 22
	_hp_label_settings.outline_color = HP_OUTLINE_GREEN if mine else COL_HP_RED.darkened(0.48)
	_hp_label_settings.shadow_color = Color(0, 0, 0, 0.105882)
	_hp_label = Label.new()
	_hp_label.text = str(health)
	_hp_label.label_settings = _hp_label_settings
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_label.z_index = 2
	_hp_bar.add_child(_hp_label)
	_hp_label.anchor_left = 0.5
	_hp_label.anchor_right = 0.5
	_hp_label.anchor_top = 1.0
	_hp_label.anchor_bottom = 1.0
	_hp_label.offset_left = -27.0
	_hp_label.offset_top = -39.0
	_hp_label.offset_right = 27.0
	_hp_label.offset_bottom = -1.0
	_hp_shown = health

	_ammo_bar = _make_bar(FFAConfig.BAR_SIZE, COL_AMMO_BG, _style_ammo_fill)
	_ammo_bar.max_value = mag_size
	_ammo_bar.value = ammo
	_ammo_bar.visible = is_local()
	# thin dividers so you can count the bullets
	_ammo_ticks = Control.new()
	_ammo_ticks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ammo_ticks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ammo_ticks.draw.connect(_draw_ammo_ticks)
	_ammo_bar.add_child(_ammo_ticks)
	_ammo_bar.resized.connect(_ammo_ticks.queue_redraw)

	_dash_bar = _make_bar(FFAConfig.BAR_SIZE, COL_DASH_BG, _bar_style(COL_DASH_FILL, false))
	_dash_bar.max_value = 1.0
	_dash_bar.visible = false

	# the ultimate timer sits UNDER the ship, not in the stack above it
	_ult_bar = _make_bar(FFAConfig.BAR_SIZE, COL_ULT_BG, _bar_style(COL_ULT_FILL, false), self)
	_ult_bar.position = Vector2(-FFAConfig.BAR_SIZE.x / 2.0, 40.0)
	_ult_bar.z_index = 3
	_ult_bar.max_value = 1.0
	_ult_bar.visible = false

func _draw_ammo_ticks() -> void:
	var n := mag_size
	if n < 2 or n > 12:
		return
	var sz := _ammo_ticks.size
	for i in range(1, n):
		var x := sz.x * i / n
		_ammo_ticks.draw_line(Vector2(x, 2.0), Vector2(x, sz.y - 2.0), Color(0, 0, 0, 0.45), 2.0)

func _update_bars() -> void:
	if _hp_bar == null:
		return
	_hp_bar.value = health
	if health != _hp_shown:
		_hp_shown = health
		_hp_label.text = str(health)
	if not is_local():
		return
	_ammo_bar.visible = true
	if reloading != _ammo_style_reload:
		_ammo_style_reload = reloading
		_ammo_bar.add_theme_stylebox_override("fill", _style_reload_fill if reloading else _style_ammo_fill)
		_ammo_ticks.visible = not reloading
	if reloading:
		_ammo_bar.max_value = 1.0
		_ammo_bar.value = get_reload_ratio()
	else:
		_ammo_bar.max_value = mag_size
		_ammo_bar.value = ammo
	_dash_bar.visible = _dash_cd > 0.0
	_dash_bar.value = get_dash_ratio()
	_ult_bar.visible = ult_active
	if ult_active:
		_ult_bar.value = clampf(_ult_left / maxf(_ult_total, 0.01), 0.0, 1.0)
