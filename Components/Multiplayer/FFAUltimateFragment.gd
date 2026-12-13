extends Area2D
class_name FFAUltimateFragment
## The pickup that spawns in the middle of the map. Only the SERVER decides who
## grabs it (FFAWorld.server_ultimate_taken); every peer just shows it.
## (Separate from the single-player UltimateFragment.gd on purpose.)

var world: FFAWorld
var ambient_mode := false
var ambient_scale := 1.0
var ambient_alpha := 1.0

@onready var animation_player: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	animation_player.animation_finished.connect(func(_n: StringName) -> void: animation_player.play("move"))
	animation_player.play("move")
	if ambient_mode:
		monitoring = false
		monitorable = false
		scale = Vector2.ONE * ambient_scale
		modulate = Color(1, 1, 1, ambient_alpha)
		var particles := get_node_or_null("Collision/Node2D/AbilityPart") as CPUParticles2D
		if particles != null:
			particles.amount = 6
			particles.lifetime = 0.75
			particles.speed_scale = 0.65
			particles.emitting = true
			particles.restart()
		return
	# pop-in
	scale = Vector2(0.2, 0.2)
	modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.25)

func _on_body_entered(body: Node2D) -> void:
	if world == null or not multiplayer.is_server():
		return
	if body is FFAPlayer and (body as FFAPlayer).alive:
		world.server_ultimate_taken(body as FFAPlayer)

## Pickup animation, then remove.
func collect() -> void:
	set_deferred("monitoring", false)
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "scale", Vector2(1.8, 1.8), 0.25)
	tw.tween_property(self, "modulate:a", 0.0, 0.25)
	tw.chain().tween_callback(queue_free)
