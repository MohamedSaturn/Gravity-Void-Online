class_name FFACharacters
extends RefCounted
## ============================================================================
##  CHARACTERS  -  every character's stats and ultimate live in DATA below.
##  To add a character: add an id to IDS and an entry to DATA. Anything you leave
##  out falls back to the default in FFAConfig.
##
##  GLOBAL modifiers that hit every character (speed and reload time)
##  are in FFAConfig (GLOBAL_SPEED_MULT / GLOBAL_RELOAD_TIME_MULT).
## ============================================================================

const DEFAULT := "bernard"
const IDS: Array[String] = ["bernard", "karar", "raider", "blaster"]

## "speed" in DATA is one of these tiers (multiplies FFAConfig.MOVE_SPEED).
const SPEED_TIERS := {"slow": 0.8, "normal": 1.0, "fast": 1.2}

## ult_type: "pierce"     = bullets can't be destroyed until their range ends
##           "explosive"  = bullets explode (damage falls off from the centre)
##           "max_damage" = bullets always do their maximum damage (no distance falloff)
##           "guard"      = takes less damage (ult_damage_taken_mult) and heals by hitting (ult_lifesteal)
##
## Other optional keys:  pellets / pellet_spread_deg (shotgun), damage_far (damage drops
## from "damage" at the muzzle to this at the end of the range), range_mult (bullet range
## relative to the normal range), random_spread_deg (each bullet flies off-straight by a random
## angle up to this), ult_dash_range_mult, skin (see karar / raider / blaster).
const DATA := {
	"bernard": {
		"name": "Bernard",
		"health": 100,
		"damage": 20,
		"speed": "normal",
		"magazine": 8,
		"reload_time": 2.0,        # seconds, BEFORE the global reload modifier
		"fire_rate": 0.33,         # seconds between shots
		"ult_type": "pierce",
		"ult_duration": 10.0,
		"ult_unlimited_dash": false,
		"ult_bullet_scale": 1.2,   # ultimate bullets are 20% bigger
		"ult_text": "Bullets cannot be destroyed until their range ends",
	},
	"karar": {
		"name": "Karar Kryiker",
		"health": 70,
		"damage": 36,
		"speed": "fast",
		"magazine": 3,
		"reload_time": 4.0,
		"fire_rate": 1.2,              # sniper: 1.2 seconds between bullets
		"body_scale": 0.85,            # skin is 15% smaller than Bernard's
		"bullet_speed_mult": 1.24,     # bullets 24% faster than Bernard's (range stays the same)
		"bullet_scale_mult": 1.15,     # bullets 15% bigger
		"muzzle_distance": 70.0,       # the long nose: bullets leave from its tip
		# Skin SHAPE copied exactly from NewSniperEnemy.tscn (Coll/Sprite/Normal): 3 polygons.
		# Colours come from the player like Bernard's: normal polygons = the player's colour,
		# the "core" polygon = the paler core colour (it also flashes when hit).
		# (Plain arrays: consts cannot hold a PackedVector2Array.)
		"skin": [
			{"position": Vector2(-8, 0), "scale": Vector2(1.01684, 0.804762), "z": 1, "role": "back",
				"polygon": [Vector2(-18.7689, -24.8521), Vector2(20, 0), Vector2(-18.7689, 24.8521)]},
			{"position": Vector2(36.6666, 0), "scale": Vector2(1.01684, 0.804762), "z": 1, "role": "back",
				"polygon": [Vector2(-24.2581, -29.8225), Vector2(42.6157, 0), Vector2(-24.2581, 29.8225)]},
			{"position": Vector2(2.5, 0), "scale": Vector2(1.3, 1.3), "z": 2, "role": "core", "core": true,
				"polygon": [Vector2(-16.5269, -18.4615), Vector2(-8.07692, -24.6154), Vector2(23.4731, 0), Vector2(-8.07692, 24.6154), Vector2(-16.5269, 18.4615)]},
		],
		"ult_type": "explosive",
		"ult_duration": 10.0,
		"ult_unlimited_dash": false,   # no unlimited dash for this character
		"ult_bullet_scale": 1.0,
		"explosion_damage_max": 66,    # right at the explosion's centre ...
		"explosion_damage_min": 22,    # ... down to this at its edge
		"explosion_radius": 144.293,   # same size as the circle in Explosion.tscn
		"explosion_hurts_owner": false,
		"ult_text": "Bullets explode on impact (66 damage at the centre, 22 at the edge)",
	},
	"raider": {
		"name": "Raider",
		"health": 130,
		"damage": 30,                  # damage right at the muzzle ...
		"damage_far": 7,               # ... dropping to this at the end of the bullet's range
		"speed": "normal",
		"magazine": 5,
		"reload_time": 3.5,
		"fire_rate": 0.7,              # shooting cooldown
		"pellets": 3,                  # shotgun: 3 bullets per shot (uses 1 ammo)
		"pellet_spread_deg": 10.0,     # angle between neighbouring bullets
		"range_mult": 0.5,             # bullets travel 50% less far than Bernard's
		"body_scale": 0.64,            # 0.8 x 0.8: 20% smaller, twice
		"muzzle_distance": 40.0,       # the front of the tank skin
		"ult_type": "max_damage",
		"ult_duration": 10.0,
		"ult_unlimited_dash": false,
		"ult_dash_range_mult": 1.5,    # dash goes 50% farther during the ultimate
		"ult_text": "Dash range +50%, every bullet does its maximum damage (30)",
		# Skin SHAPE copied exactly from TankEnemy.tscn (Coll/Sprite scale 2.3 already baked in);
		# colours come from the player, light polygon underneath, darker one on top.
		"skin": [
			{"position": Vector2(7.36, 0), "scale": Vector2(0.69, 0.69), "z": 1, "role": "core",
				"polygon": [Vector2(26.6667, -53.3333), Vector2(-37.3333, -32), Vector2(-37.3333, 32), Vector2(26.6667, 53.3333), Vector2(21.3333, 26.6667), Vector2(53.3333, 32), Vector2(74.6667, 0), Vector2(53.3333, -32), Vector2(21.3333, -26.6667)]},
			{"position": Vector2(-18.4, 0), "scale": Vector2(0.759, 0.759), "z": 2, "role": "back", "core": true,
				"polygon": [Vector2(9.87655, -54.321), Vector2(-14.8148, -39.5062), Vector2(-14.8148, 39.5062), Vector2(14.8148, 54.321), Vector2(67.358, 0)]},
		],
	},
	"blaster": {
		"name": "Blaster",
		# not listed by the design, so copied from Bernard: bullet speed / size / range, ult duration ...
		"health": 120,
		"damage": 10,                  # flat damage (add "damage_far" for a distance falloff)
		"speed": "slow",
		"magazine": 24,
		"reload_time": 5.5,
		"fire_rate": 0.2,              # shooting cooldown
		"random_spread_deg": 7.0,      # bullets do not fly straight: random angle up to +-7 degrees
		"body_scale": 1.1,             # about the same size as Bernard
		"muzzle_distance": 40.0,
		"ult_type": "guard",
		"ult_duration": 10.0,
		"ult_unlimited_dash": false,
		"ult_damage_taken_mult": 0.5,  # 50% damage reduction while the ultimate is active
		"ult_lifesteal": 0.3,          # his bullets heal him for 30% of the damage they deal
		"ult_text": "Takes 50% less damage, his bullets heal him for 30% of their damage",
		# Skin SHAPE copied exactly from NewFastRangeEnemy.tscn (Coll/Sprite scale 0.7 baked in);
		# colours come from the player (the darker enemy polygon = the paler core colour).
		"skin": [
			{"position": Vector2(-8.1667, 0), "scale": Vector2(0.71179, 0.563333), "z": 1, "role": "back",
				"polygon": [Vector2(-18.7689, -24.8521), Vector2(20, 0), Vector2(-18.7689, 24.8521), Vector2(-18.7689, 0.160732)]},
			{"position": Vector2(25.6666, 0), "scale": Vector2(0.71179, 0.563333), "z": 1, "role": "back",
				"polygon": [Vector2(-23.6026, -34.7929), Vector2(9.83443, -16.568), Vector2(3.27817, 0), Vector2(9.83443, 16.568), Vector2(-23.6026, 34.7929), Vector2(-13.1125, 0)]},
			{"position": Vector2(1.75, 0), "scale": Vector2(0.91, 0.91), "z": 2, "role": "core", "core": true,
				"polygon": [Vector2(-15.2564, -23.3333), Vector2(-5.25641, -26.6667), Vector2(23.4731, 0), Vector2(-5.25641, 26.6667), Vector2(-15.2564, 23.3333)]},
		],
	},
}

static func exists(id: String) -> bool:
	return DATA.has(id)

## Final stats of a character (character values + the global modifiers).
static func stats(id: String) -> Dictionary:
	if not DATA.has(id):
		id = DEFAULT
	var d: Dictionary = DATA[id]
	var speed_tier: String = d.get("speed", "normal")
	return {
		"id": id,
		"name": d.get("name", id),
		"health": int(d.get("health", FFAConfig.PLAYER_MAX_HEALTH)),
		"damage": int(d.get("damage", FFAConfig.BULLET_DAMAGE)),
		"speed_tier": speed_tier,
		"move_speed": FFAConfig.MOVE_SPEED * float(SPEED_TIERS.get(speed_tier, 1.0)) * FFAConfig.GLOBAL_SPEED_MULT,
		"magazine": int(d.get("magazine", FFAConfig.MAGAZINE_SIZE)),
		"reload_time": float(d.get("reload_time", FFAConfig.RELOAD_TIME)) * FFAConfig.GLOBAL_RELOAD_TIME_MULT,
		"fire_rate": float(d.get("fire_rate", FFAConfig.FIRE_RATE)),
		"ult_type": str(d.get("ult_type", "pierce")),
		"ult_duration": float(d.get("ult_duration", FFAConfig.ULT_DURATION)),
		"ult_unlimited_dash": bool(d.get("ult_unlimited_dash", FFAConfig.ULT_UNLIMITED_DASH)),
		"ult_bullet_scale": float(d.get("ult_bullet_scale", FFAConfig.ULT_BULLET_SCALE_MULT)),
		"ult_reload_time_mult": float(d.get("ult_reload_time_mult", FFAConfig.ULT_RELOAD_TIME_MULT)),
		"explosion_damage_max": int(d.get("explosion_damage_max", 66)),
		"explosion_damage_min": int(d.get("explosion_damage_min", 22)),
		"explosion_radius": float(d.get("explosion_radius", FFAConfig.ULT_EXPLOSION_RADIUS)),
		"explosion_hurts_owner": bool(d.get("explosion_hurts_owner", false)),
		"ult_text": str(d.get("ult_text", "")),
		"body_scale": float(d.get("body_scale", 1.0)),
		"bullet_speed_mult": float(d.get("bullet_speed_mult", 1.0)),
		"bullet_scale_mult": float(d.get("bullet_scale_mult", 1.0)),
		"muzzle_distance": float(d.get("muzzle_distance", FFAConfig.MUZZLE_DISTANCE)),
		"skin": d.get("skin", []),
		"pellets": int(d.get("pellets", 1)),
		"pellet_spread_deg": float(d.get("pellet_spread_deg", 0.0)),
		"random_spread_deg": float(d.get("random_spread_deg", 0.0)),
		"damage_far": float(d.get("damage_far", -1.0)),
		"range_mult": float(d.get("range_mult", 1.0)),
		"ult_dash_range_mult": float(d.get("ult_dash_range_mult", 1.0)),
		"ult_damage_taken_mult": float(d.get("ult_damage_taken_mult", 1.0)),
		"ult_lifesteal": float(d.get("ult_lifesteal", 0.0)),
	}

## Short text for the lobby.
static func describe(id: String) -> String:
	var s := stats(id)
	var dmg := str(s["damage"])
	if float(s["damage_far"]) >= 0.0:
		dmg = "%d-%d" % [s["damage"], int(s["damage_far"])]   # falls off with distance
	if int(s["pellets"]) > 1:
		dmg += " x%d" % s["pellets"]
	return "HP %d   |   Damage %s   |   Speed %s\nMagazine %d   |   Reload %.2fs   |   Shot delay %.2fs\nULTIMATE: %s" % [
		s["health"], dmg, str(s["speed_tier"]).capitalize(), s["magazine"], s["reload_time"], s["fire_rate"], s["ult_text"]]
