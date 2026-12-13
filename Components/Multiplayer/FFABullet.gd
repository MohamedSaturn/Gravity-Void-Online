extends Area2D
class_name FFABullet
## Bullets are simulated on every peer, but only the server applies damage.
## Damage / speed / lifetime come from FFAConfig.
## Visuals follow the original Bullet.tscn: the "bullet_move" animation (swell, then
## shrink + fade while the trail stretches) and a particle trail. The animation is
## stretched so it ends exactly when the bullet's lifetime ends.

signal impacted(pos: Vector2, color: Color)

const ANIM_NAME := "bullet_move"
const ANIM_LENGTH := 0.7   # length of "bullet_move" in the scene

var owner_id := 0
var damage := FFAConfig.BULLET_DAMAGE
var speed := FFAConfig.BULLET_SPEED
var direction := Vector2.RIGHT
var color := Color.WHITE
var life := FFAConfig.BULLET_LIFETIME
var world: FFAWorld
var ult := false          # fired while the owner's ultimate is active
var ult_type := ""        # "pierce" / "explosive" (the owner's character decides)
var scale_mult := 1.0     # ultimate bullets can be bigger
var damage_far := -1.0     # >= 0: damage fades from `damage` (new bullet) to this (end of range)
var max_life := 0.0
var base_mult := 1.0      # the character's own bullet size (sniper = 1.15)
var piercing := false     # ult_type == "pierce": not destroyed by hits
var explosive := false    # ult_type == "explosive": explodes where it ends
var _dead := false
var _hit_ids: Array[int] = []

@onready var visual: Node2D = $Visual
@onready var core: Polygon2D = $Visual/NormalSprite/Core
@onready var trail: Polygon2D = $Visual/NormalSprite/Core/TrailDef
@onready var trail_abi: Polygon2D = $Visual/NormalSprite/TrailAbi
@onready var heart: Polygon2D = $Visual/NormalSprite/Heart
@onready var particles: CPUParticles2D = $Particles
@onready var anim: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	rotation = direction.angle()
	max_life = life
	if ult and ult_type == "max_damage":
		damage_far = -1.0   # ultimate: always the maximum damage
	piercing = ult and ult_type == "pierce"
	explosive = ult and ult_type == "explosive"
	scale = Vector2.ONE * FFAConfig.BULLET_SCALE * base_mult * scale_mult
	z_index = -1
	# Same colour logic as the original: the bullet core uses the ship's core colour.
	# Normal = pale core; ultimate = the player's full colour, plus the original
	# ability form (long translucent TrailAbi + dark Heart).
	var core_color := FFAConfig.glow(color) if ult else FFAConfig.glow(color.lightened(0.45))
	core.color = core_color
	trail.color = FFAConfig.glow(Color(color.r, color.g, color.b, 0.84))
	particles.modulate = core_color
	if ult:
		trail_abi.color = Color(color.r, color.g, color.b, 0.19)
		heart.color = color.darkened(0.45)
		trail_abi.show()
		heart.show()
	anim.speed_scale = ANIM_LENGTH / maxf(life, 0.05)
	anim.play(ANIM_NAME)
	body_entered.connect(_on_body_entered)

func _physics_process(delta: float) -> void:
	if _dead:
		return
	position += direction * speed * delta
	life -= delta
	if life <= 0.0:
		if explosive:
			_detonate()   # explosive bullets also go off at the end of their range
		else:
			_retire()

func _on_body_entered(body: Node2D) -> void:
	if _dead:
		return
	if body is FFAPlayer:
		var target := body as FFAPlayer
		if target.peer_id == owner_id or not target.alive or target.peer_id in _hit_ids:
			return
		_hit_ids.append(target.peer_id)   # an ultimate bullet hurts each player only once
		if explosive:
			_detonate()   # the explosion does the damage, not the bullet
			return
		if multiplayer.is_server():
			target.server_take_damage(_current_damage(), owner_id)
		if piercing and FFAConfig.ULT_BULLET_PIERCES_PLAYERS:
			return   # flies on: not destroyed, so no destroy particles
	else:
		if explosive:
			_detonate()
			return
		if piercing and FFAConfig.ULT_BULLET_PIERCES_WALLS:
			return
	impacted.emit(global_position, color)   # destroy particles, only when it really is destroyed
	_retire()

## Shotgun-style falloff: full damage when the bullet is fresh, `damage_far` at the end of its range.
func _current_damage() -> int:
	if damage_far < 0.0:
		return damage
	var age := clampf(1.0 - life / maxf(max_life, 0.01), 0.0, 1.0)
	return roundi(lerpf(float(damage), damage_far, age))

## Explosive ultimate: the server applies the explosion damage and tells everyone to show it.
func _detonate() -> void:
	if _dead:
		return
	if multiplayer.is_server() and world != null:
		world.server_explode(global_position, owner_id)
	_retire()

## Stop the bullet but let the last trail particles fade out before freeing it.
func _retire() -> void:
	if _dead:
		return
	_dead = true
	set_deferred("monitoring", false)
	anim.stop()
	visual.hide()
	particles.emitting = false
	get_tree().create_timer(particles.lifetime).timeout.connect(queue_free)
