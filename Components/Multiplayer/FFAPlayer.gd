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

var peer_id := 0
var player_name := ""
var color := Color.WHITE
var world: FFAWorld

var health := FFAConfig.PLAYER_MAX_HEALTH
var alive := true

# Ammo (owner peer's view, used for the HUD and for firing)
var ammo := FFAConfig.MAGAZINE_SIZE
var reloading := false

# Replicated by the owner peer
var net_pos := Vector2.ZERO
var aim_angle := 0.0
var dashing := false:
	set(value):
		if value and not dashing and world != null and is_inside_tree():
			world.play_sfx(SFX_DASH, -8.0)
		dashing = value

var _shoot_cd := 0.0
var _dash_cd := 0.0
var _dash_time := 0.0
var _dash_dir := Vector2.RIGHT
var _reload_left := 0.0
var _last_server_shot := -10.0
var _ignore_net_until := 0.0

# Server-side ammo bookkeeping
var _srv_ammo := FFAConfig.MAGAZINE_SIZE
var _srv_reload_end := 0.0   # 0 = not reloading

@onready var visual: Node2D = $Visual
@onready var core: Polygon2D = $Visual/Core
@onready var back: Polygon2D = $Visual/Back
@onready var name_label: Label = $NameLabel
@onready var sync: MultiplayerSynchronizer = $Sync
@onready var shape: CollisionShape2D = $Shape

func _enter_tree() -> void:
	peer_id = name.to_int()
	# The server owns the player node itself, the owning peer owns the input sync.
	$Sync.set_multiplayer_authority(peer_id)
	var cfg := SceneReplicationConfig.new()
	for prop in [".:net_pos", ".:aim_angle", ".:dashing"]:
		var path := NodePath(prop)
		cfg.add_property(path)
		cfg.property_set_spawn(path, false)
		cfg.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	$Sync.replication_config = cfg

func _ready() -> void:
	player_name = Net.get_player_name(peer_id)
	color = Net.get_player_color(peer_id)
	core.color = FFAConfig.glow(color.lightened(0.45))
	back.color = FFAConfig.glow(color, 1.3)
	name_label.text = player_name
	name_label.add_theme_color_override("font_color", color.lightened(0.3))
	(shape.shape as CircleShape2D).radius = FFAConfig.PLAYER_RADIUS
	if net_pos == Vector2.ZERO:
		net_pos = position
	queue_redraw()

func is_local() -> bool:
	return peer_id == multiplayer.get_unique_id()

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

# ---------------------------------------------------------------- per-frame

func _process(_delta: float) -> void:
	visual.rotation = aim_angle
	visual.modulate.a = 0.45 if dashing else 1.0
	if is_local() and alive:
		queue_redraw()   # keeps the ammo / reload / dash bars up to date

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
			velocity = velocity.move_toward(move_input * FFAConfig.MOVE_SPEED, FFAConfig.ACCELERATION * delta)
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
	var dash_pressed := Input.is_action_just_pressed("gadget") or world.consume_dash_request()

	if can_act:
		if reload_pressed:
			_begin_reload()
		if want_fire and _shoot_cd <= 0.0 and not reloading and ammo > 0:
			ammo -= 1
			_shoot_cd = FFAConfig.FIRE_RATE
			_fire_local()
			if ammo <= 0 and FFAConfig.AUTO_RELOAD:
				_begin_reload()
		if dash_pressed and _dash_cd <= 0.0 and _dash_time <= 0.0:
			_dash_dir = move_input if move_input != Vector2.ZERO else Vector2.from_angle(aim_angle)
			_dash_time = FFAConfig.DASH_TIME
			_dash_cd = FFAConfig.DASH_COOLDOWN
			dashing = true

func get_dash_ratio() -> float:
	return 1.0 - clampf(_dash_cd / FFAConfig.DASH_COOLDOWN, 0.0, 1.0)

func get_reload_ratio() -> float:
	if not reloading:
		return 1.0
	return 1.0 - clampf(_reload_left / FFAConfig.RELOAD_TIME, 0.0, 1.0)

# ---------------------------------------------------------------- reload

func _begin_reload() -> void:
	if reloading or ammo >= FFAConfig.MAGAZINE_SIZE:
		return
	reloading = true
	_reload_left = FFAConfig.RELOAD_TIME
	if multiplayer.is_server():
		_server_begin_reload()
	else:
		request_reload.rpc_id(1)

func _finish_reload() -> void:
	reloading = false
	_reload_left = 0.0
	ammo = FFAConfig.MAGAZINE_SIZE
	queue_redraw()

@rpc("any_peer", "call_remote", "reliable")
func request_reload() -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != peer_id:
		return
	_server_begin_reload()

func _server_begin_reload() -> void:
	if _srv_reload_end > 0.0 or _srv_ammo >= FFAConfig.MAGAZINE_SIZE:
		return
	_srv_reload_end = _now() + FFAConfig.RELOAD_TIME

# ---------------------------------------------------------------- shooting

func _fire_local() -> void:
	if multiplayer.is_server():
		_server_fire(aim_angle)
	else:
		# Show the shot immediately, the server decides whether it really counts.
		var dir := Vector2.from_angle(aim_angle)
		world.spawn_bullet(peer_id, global_position + dir * FFAConfig.MUZZLE_DISTANCE, dir)
		request_fire.rpc_id(1, aim_angle)

@rpc("any_peer", "call_remote", "reliable")
func request_fire(angle: float) -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != peer_id:
		return
	_server_fire(angle)

func _server_fire(angle: float) -> void:
	if not alive or world == null or not world.match_active:
		return
	var now := _now()
	if now - _last_server_shot < FFAConfig.FIRE_RATE * 0.8:
		return
	# Reload finished? (small tolerance for network lag)
	if _srv_reload_end > 0.0:
		if now + FFAConfig.RELOAD_LAG_TOLERANCE < _srv_reload_end:
			return
		_srv_reload_end = 0.0
		_srv_ammo = FFAConfig.MAGAZINE_SIZE
	if _srv_ammo <= 0:
		return
	_srv_ammo -= 1
	_last_server_shot = now
	if _srv_ammo <= 0 and FFAConfig.AUTO_RELOAD:
		_server_begin_reload()
	var dir := Vector2.from_angle(angle)
	world.broadcast_bullet.rpc(peer_id, global_position + dir * FFAConfig.MUZZLE_DISTANCE, dir)

# ---------------------------------------------------------------- health (server decides)

func server_take_damage(amount: int, attacker: int) -> void:
	if not multiplayer.is_server() or not alive or world == null or not world.match_active:
		return
	health = maxi(health - amount, 0)
	_damaged.rpc(health, amount)
	if health <= 0:
		alive = false
		world.server_player_died(peer_id, attacker)

@rpc("authority", "call_local", "reliable")
func _damaged(new_health: int, amount: int) -> void:
	health = new_health
	queue_redraw()
	if world != null:
		world.popup_text(global_position, str(amount), Color(0.88, 0.45, 0.45))
		world.play_sfx(SFX_HURT, -10.0)
		if is_local():
			world.shake(14.0)
	var tw := create_tween()
	tw.tween_property(core, "color", Color.WHITE, 0.04)
	tw.tween_property(core, "color", FFAConfig.glow(color.lightened(0.45)), 0.12)

@rpc("authority", "call_local", "reliable")
func die(_killer: int) -> void:
	alive = false
	health = 0
	dashing = false
	reloading = false
	_dash_time = 0.0
	velocity = Vector2.ZERO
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
	health = FFAConfig.PLAYER_MAX_HEALTH
	alive = true
	dashing = false
	_dash_time = 0.0
	_dash_cd = 0.0
	_shoot_cd = 0.0
	ammo = FFAConfig.MAGAZINE_SIZE
	reloading = false
	_reload_left = 0.0
	_srv_ammo = FFAConfig.MAGAZINE_SIZE
	_srv_reload_end = 0.0
	_last_server_shot = -10.0
	show()
	shape.set_deferred("disabled", false)
	queue_redraw()
	if world != null and world.camera != null:
		world.camera.snap()

# ---------------------------------------------------------------- drawing
# Bars stacked above the ship:  health (everyone)  >  ammo / reload  >  dash cooldown (you only)

const BAR_W := 90.0

func _draw_bar(rect: Rect2, ratio: float, fill: Color) -> void:
	draw_rect(rect.grow(2.0), Color(0, 0, 0, 0.45))
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(ratio, 0.0, 1.0), rect.size.y)), fill)

func _draw() -> void:
	if not alive:
		return
	var half := BAR_W / 2.0

	# 1) health
	var ratio := clampf(float(health) / FFAConfig.PLAYER_MAX_HEALTH, 0.0, 1.0)
	_draw_bar(Rect2(-half, -58.0, BAR_W, 10.0), ratio,
		Color(0.35, 0.8, 0.45).lerp(Color(0.9, 0.35, 0.35), 1.0 - ratio))

	if not is_local():
		return

	# 2) bullets left, or the reload progress while reloading
	var ammo_rect := Rect2(-half, -45.0, BAR_W, 7.0)
	if reloading:
		_draw_bar(ammo_rect, get_reload_ratio(), Color(1.0, 0.8, 0.35))
	elif FFAConfig.MAGAZINE_SIZE <= 12:
		var n := FFAConfig.MAGAZINE_SIZE
		var gap := 3.0
		var seg_w := (BAR_W - gap * (n - 1)) / n
		for i in n:
			var r := Rect2(-half + i * (seg_w + gap), ammo_rect.position.y, seg_w, ammo_rect.size.y)
			draw_rect(r.grow(1.5), Color(0, 0, 0, 0.45))
			if i < ammo:
				draw_rect(r, Color(0.95, 0.95, 0.95))
	else:
		_draw_bar(ammo_rect, float(ammo) / FFAConfig.MAGAZINE_SIZE, Color(0.95, 0.95, 0.95))

	# 3) dash: only while it is recharging
	if _dash_cd > 0.0:
		_draw_bar(Rect2(-half, -35.0, BAR_W, 5.0), get_dash_ratio(), Color(0.4, 0.8, 1.0))
