class_name FFAConfig
extends RefCounted
## ============================================================================
##  FFA BALANCE & TUNING  -  every gameplay number lives in THIS file.
##  Change a value here and it applies everywhere (player, bullets, world, HUD).
##  Nothing else in the project needs to be touched to rebalance the game.
## ============================================================================

# ------------------------------------------------------------------ MATCH / ROUNDS
## Rounds a player must win to win the whole game (host can override in the lobby).
const ROUNDS_TO_WIN := 5
## Seconds of "3, 2, 1" before every round (movement is locked during it).
const COUNTDOWN := 3
## Seconds the "ROUND n" intro banner shows before the countdown.
const ROUND_INTRO_TIME := 1.0
## Seconds the round result is shown before the next round starts.
const ROUND_END_DELAY := 3.0
## Max seconds per round. 0 = no limit. If time runs out the round is a draw
## (nobody scores). Host can override in the lobby.
const ROUND_TIME_LIMIT := 0
## Max players in a lobby.
const MAX_PLAYERS := 8

# ------------------------------------------------------------------ PLAYER
const PLAYER_MAX_HEALTH := 100
const PLAYER_RADIUS := 24.0
const MOVE_SPEED := 300.0
const ACCELERATION := 2500.0
const FRICTION := 1700.0

# ------------------------------------------------------------------ DASH
const DASH_SPEED := 950.0
const DASH_TIME := 0.16
const DASH_COOLDOWN := 1.2

# ------------------------------------------------------------------ WEAPON
const BULLET_DAMAGE := 12
const BULLET_SPEED := 900.0
## Seconds a bullet lives (range = speed * lifetime).
const BULLET_LIFETIME := 1.8
## Seconds between two shots.
const FIRE_RATE := 0.33
## Distance from the player centre where bullets appear.
const MUZZLE_DISTANCE := 34.0

# ------------------------------------------------------------------ RELOAD
## Bullets per magazine.
const MAGAZINE_SIZE := 6
## Seconds a reload takes.
const RELOAD_TIME := 1.5
## Reload by itself when the magazine hits 0.
const AUTO_RELOAD := true
## Extra seconds the server forgives for network lag when checking reloads.
const RELOAD_LAG_TOLERANCE := 0.15

# ------------------------------------------------------------------ MAP (always square)
## Side length of the square arena, in world units.
const MAP_SIZE := 2400.0
## How far from the map edge the spawn points sit.
const SPAWN_INSET := 300.0
## Thickness of the invisible walls around the map.
const WALL_THICKNESS := 300.0
## Cover blocks: [centre, size]. Keep the list symmetrical for fair play.
const PILLARS: Array = [
	[Vector2(0, 0), Vector2(220, 220)],
	[Vector2(-560, -560), Vector2(170, 170)], [Vector2(560, -560), Vector2(170, 170)],
	[Vector2(-560, 560), Vector2(170, 170)], [Vector2(560, 560), Vector2(170, 170)],
	[Vector2(-900, -400), Vector2(130, 130)], [Vector2(-900, 400), Vector2(130, 130)],
	[Vector2(900, -400), Vector2(130, 130)], [Vector2(900, 400), Vector2(130, 130)],
	[Vector2(-400, -900), Vector2(130, 130)], [Vector2(400, -900), Vector2(130, 130)],
	[Vector2(-400, 900), Vector2(130, 130)], [Vector2(400, 900), Vector2(130, 130)],
]

# ------------------------------------------------------------------ CAMERA
## Bigger = closer. 1.0 shows 1600x720 world units on the default window.
const CAMERA_ZOOM := 0.8
const CAMERA_ZOOM_MOBILE := 0.8
## How fast the camera catches up to the player (higher = snappier).
const CAMERA_FOLLOW_SPEED := 9.0
## Camera leans toward where you aim: fraction of the aim distance, and its cap (world units).
const CAMERA_LOOK_AHEAD_FACTOR := 0.25
const CAMERA_LOOK_AHEAD_MAX := 260.0
## Extra space the camera may show past the map edge.
const CAMERA_EDGE_MARGIN := 120.0
const CAMERA_SHAKE_FADE := 5.0

# ------------------------------------------------------------------ GLOW
## The WorldEnvironment glow only lights up colors BRIGHTER than 1.0 (threshold is 1.08).
## Ships, bullets and the map border are multiplied by this so they bloom.
## 1.0 = no glow, 2.0 = nice glow, 3.0+ = very strong.
const GLOW_BOOST := 2.0

# ------------------------------------------------------------------ helpers (don't tune)
static func glow(c: Color, k: float = GLOW_BOOST) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)

static func map_rect() -> Rect2:
	var h := MAP_SIZE / 2.0
	return Rect2(-h, -h, MAP_SIZE, MAP_SIZE)

## Spawn points ordered so the first ones are far apart (2 players start in opposite corners).
static func spawn_points() -> Array[Vector2]:
	var h := MAP_SIZE / 2.0 - SPAWN_INSET
	return [
		Vector2(-h, -h), Vector2(h, h), Vector2(h, -h), Vector2(-h, h),
		Vector2(0, -h), Vector2(0, h), Vector2(-h, 0), Vector2(h, 0),
	]
