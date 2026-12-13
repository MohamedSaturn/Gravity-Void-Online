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

# ------------------------------------------------------------------ GLOBAL MODIFIERS (every character)
## Movement speed multiplier (history: 1.25 -> x0.8 = 1.0 -> x0.8 again = 0.8).
const GLOBAL_SPEED_MULT := 0.8
## Reload TIME multiplier (0.5 = every reload takes half as long).
const GLOBAL_RELOAD_TIME_MULT := 0.5

# ------------------------------------------------------------------ DEFAULT CHARACTER STATS
# Characters (FFACharacters.gd) set their own stats; these are only the fallbacks
# for anything a character does not define.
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
const BULLET_DAMAGE := 20
const BULLET_SPEED := 960.0
## How far a bullet flies before it disappears, in world units.
const BULLET_RANGE := 1620.0
## Derived: seconds a bullet lives. Changing BULLET_SPEED keeps the range the same.
const BULLET_LIFETIME := BULLET_RANGE / BULLET_SPEED
## Visual + hitbox size of a bullet (0.7 = 30% smaller than the original).
const BULLET_SCALE := 0.7
## Seconds between two shots.
const FIRE_RATE := 0.33
## Distance from the player centre where bullets appear.
const MUZZLE_DISTANCE := 48.0

# ------------------------------------------------------------------ ULTIMATE
## An Ultimate Fragment spawns in the middle of the map. Whoever touches it gets the
## buff: bullets that cannot be destroyed (until their range ends) + unlimited dash.
## Seconds after the FIGHT starts until the first fragment appears (every round).
const ULT_FIRST_SPAWN_DELAY := 15.0
## Seconds after someone TAKES the fragment until the next one appears.
const ULT_RESPAWN_DELAY := 20.0
## Seconds the buff lasts.
const ULT_DURATION := 10.0
## Where the fragment appears (0,0 = map centre).
const ULT_SPAWN_POSITION := Vector2.ZERO
## Ultimate bullets fly through players (each player is hit once) ...
const ULT_BULLET_PIERCES_PLAYERS := true
## ... and through walls/pillars.
const ULT_BULLET_PIERCES_WALLS := true
## No dash cooldown while the ultimate is active.
const ULT_UNLIMITED_DASH := false   # default; each character can override it
## Ultimate bullets are this much bigger than normal bullets (1.2 = 20% bigger).
const ULT_BULLET_SCALE_MULT := 1.2
## Reload time multiplier while the ultimate is active (0.5 = reloads in half the time).
## Use a value above 1.0 if you want it slower instead.
const ULT_RELOAD_TIME_MULT := 0.5
## Default explosion radius for explosive ultimates (matches the circle in Explosion.tscn).
const ULT_EXPLOSION_RADIUS := 144.293

# ------------------------------------------------------------------ RELOAD
## Bullets per magazine.
const MAGAZINE_SIZE := 8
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
## AIM MODE (hold right mouse button): zoom out + look further toward the mouse.
## 0.5 = zoom out 100% (twice as much of the map is visible).
const CAMERA_AIM_ZOOM_MULT := 0.5
## While aiming the camera moves this fraction of the way to the mouse, up to the max (world units).
const CAMERA_AIM_LOOK_AHEAD_FACTOR := 0.6
const CAMERA_AIM_LOOK_AHEAD_MAX := 700.0
## The camera may show this much more past the map edge while aiming (the view is bigger).
const CAMERA_AIM_EDGE_MARGIN := 1100.0
## How fast aim mode blends in and out (higher = quicker).
const CAMERA_AIM_BLEND_SPEED := 6.0

# ------------------------------------------------------------------ PLAYER BARS (visual only)
## Size of the ammo / reload / dash bars above a player.
const BAR_SIZE := Vector2(90, 13)
## The health bar is this much bigger than the other bars (1.2 = 20% bigger).
const HP_BAR_SIZE_MULT := 1.2
## Gap in pixels between the bars.
const BAR_SEPARATION := 5

# ------------------------------------------------------------------ GLOW
## The WorldEnvironment glow only lights up colors BRIGHTER than 1.0 (threshold is 1.08).
## Ships, bullets and the map border are multiplied by this so they bloom.
## 1.0 = exact player colors, no extra glow (default).
## Above ~1.2 colors start to wash out toward white, because every channel is pushed past 1.0.
const GLOW_BOOST := 1.0

# ------------------------------------------------------------------ DEBUG
## Set to true to get the touch controls (joysticks + buttons) on PC. Use the mouse as a finger.
## Alternative without editing code: run the game with the launch argument  -- --touch
const FORCE_TOUCH_MODE := false

# ------------------------------------------------------------------ helpers (don't tune)
## True on phones/tablets, or when touch mode is forced for testing on PC.
static func is_touch_device() -> bool:
	return OS.has_feature("mobile") or FORCE_TOUCH_MODE or "--touch" in OS.get_cmdline_user_args()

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
