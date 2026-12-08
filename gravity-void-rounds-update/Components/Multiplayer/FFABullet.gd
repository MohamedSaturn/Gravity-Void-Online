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
var _dead := false

@onready var visual: Node2D = $Visual
@onready var core: Polygon2D = $Visual/NormalSprite/Core
@onready var trail: Polygon2D = $Visual/NormalSprite/Core/TrailDef
@onready var particles: CPUParticles2D = $Particles
@onready var anim: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	rotation = direction.angle()
	z_index = -1
	core.color = FFAConfig.glow(color.lightened(0.5), FFAConfig.GLOW_BOOST * 1.5)
	trail.color = FFAConfig.glow(Color(color.r, color.g, color.b, 0.84))
	particles.modulate = FFAConfig.glow(color)
	anim.speed_scale = ANIM_LENGTH / maxf(life, 0.05)
	anim.play(ANIM_NAME)
	body_entered.connect(_on_body_entered)

func _physics_process(delta: float) -> void:
	if _dead:
		return
	position += direction * speed * delta
	life -= delta
	if life <= 0.0:
		_retire()

func _on_body_entered(body: Node2D) -> void:
	if _dead:
		return
	if body is FFAPlayer:
		var target := body as FFAPlayer
		if target.peer_id == owner_id or not target.alive:
			return
		if multiplayer.is_server():
			target.server_take_damage(damage, owner_id)
	impacted.emit(global_position, color)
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
