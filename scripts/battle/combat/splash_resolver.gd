extends RefCounted
class_name SplashResolver
##
## Stateless service that resolves AoE/splash damage for a single explosion.
##
## Called by Projectile (or directly by AttackResolver for instant AoE) when
## a SPLASH attack lands. Iterates units in the battle scene, applies damage
## to enemies of the attacker within radius_px.
##
## Tile-to-pixel: caller passes radius_px (already converted from splash_radius
## tiles × HEX_SIZE, typically 32 px/tile).
##
## Returns: Array of [unit, damage_dealt] pairs for VFX hooks / logging.

## v0.0.5: alias to HexGrid canonical tile size for grid-scale-aware splash radii.
const TILE_SIZE_PX: float = HexGrid.DEFAULT_TILE_SIZE


static func tiles_to_px(tiles: float) -> float:
	return tiles * TILE_SIZE_PX


static func resolve(
		center: Vector2,
		radius_px: float,
		attacker_faction: int,
		attacker_data: UnitData,
		candidate_units: Array,
) -> Array:
	var hits: Array = []
	if attacker_data == null or radius_px <= 0.0:
		return hits

	var radius_sq: float = radius_px * radius_px
	for u in candidate_units:
		if u == null or not is_instance_valid(u):
			continue
		if not u.has_method("is_alive") or not u.call("is_alive"):
			continue
		# Only damage opposing factions (faction enum: 0=NEUTRAL, 1=FRIENDLY, 2=ENEMY).
		var u_faction: int = -1
		if "faction" in u:
			u_faction = u.faction
		if u_faction == attacker_faction:
			continue

		var to_unit: Vector2 = u.global_position - center
		if to_unit.length_squared() > radius_sq:
			continue

		var target_data: UnitData = u.data if "data" in u else null
		if target_data == null:
			continue
		var dmg: int = attacker_data.compute_damage_to(
			target_data.armor_type, target_data.armor_value
		)
		if u.has_method("take_damage"):
			u.take_damage(dmg, null)
		hits.append([u, dmg])
	return hits
