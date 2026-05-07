extends RefCounted
class_name BattleMvpScorer

##
## BattleMvpScorer — pure-function helpers for the MVP-of-the-battle row
## on BattleResultPanel (v0.0.14 T122-C).
##
## A "MVP unit" is the friendly unit with the highest weighted contribution
## across kills, damage dealt, and damage absorbed (only counted if the
## unit survived to the end of the battle — dying disqualifies the
## damage-soaked bonus, otherwise a frontline tank that gets stomped early
## "wins" mvp every fight, which playtested poorly).
##
## Why a separate helper class:
##   - Same RefCounted + static pattern BattleHudTopBar uses, so unit tests
##     can call BattleMvpScorer.compute_score(...) directly without booting
##     SceneTree, autoloads, or BattleResultPanel itself.
##   - Keeps the "what does MVP mean numerically" decision in one auditable
##     place. Product is going to want to tweak the weights — putting them
##     in BattleScene or BattleResultPanel scatters the formula across two
##     unrelated files.
##   - Tie-breaking ("two units have the same score, who wins?") needs a
##     deterministic policy so the same battle replay always picks the
##     same MVP. Easier to assert in unit tests when the function is pure.
##
## Reference: docs/10-development-plan/task-backlog.md T122-C.

## Score-formula weights. Tweaking these is product's job; if they change,
## update the unit tests' expected scores in lock-step.
##
## Rationale:
##   - kills × 100      → the cleanest, most legible contribution.
##                         Killing one unit is roughly equivalent to dealing
##                         100 damage *and* removing a future-damage source,
##                         so the multiplier reflects "kill = compounding
##                         value", not just "amount of damage to land the
##                         killing blow".
##   - dmg_dealt × 1.0  → linear, plays well with high-damage casters that
##                         soften enemies for melee finishers.
##   - dmg_absorbed × 0.3 → only awarded if the unit is still alive at end-
##                          of-battle. Enables tank MVPs ("Silver Knight
##                          held the line, ate 800 HP, still standing")
##                          without letting a unit that "tanked" by dying
##                          steal the award from the actual closer.
const W_KILL: float = 100.0
const W_DMG_DEALT: float = 1.0
const W_DMG_TAKEN_ALIVE: float = 0.3


## Compute the MVP score for one unit's stats.
##
## Inputs:
##   kills       : how many enemies this unit killed
##   dmg_dealt   : total damage this unit dealt (raw, pre-armor)
##   dmg_taken   : total damage this unit absorbed
##   alive       : whether the unit is alive at end-of-battle
##
## Negative inputs are clamped to 0 (defensive — a regression that
## decremented somewhere shouldn't produce nonsense MVP scores).
static func compute_score(
	kills: int, dmg_dealt: int, dmg_taken: int, alive: bool
) -> float:
	var k: int = max(0, kills)
	var dd: int = max(0, dmg_dealt)
	var dt: int = max(0, dmg_taken)
	var taken_term: float = 0.0
	if alive:
		taken_term = float(dt) * W_DMG_TAKEN_ALIVE
	return float(k) * W_KILL + float(dd) * W_DMG_DEALT + taken_term


## Pick the highest-scoring entry from a per-unit stats dict.
##
## Input dict shape (each value):
##   {
##     "instance_id": String,        # unique key, e.g. "@Knight@123"
##     "unit_id":     String,        # e.g. "h2_silver_knight"
##     "display_name": String,
##     "race":        int,           # GameEnums.Race
##     "faction":     int,           # GameEnums.Faction
##     "kills":       int,
##     "dmg_dealt":   int,
##     "dmg_taken":   int,
##     "alive":       bool,
##   }
##
## faction_filter: only consider entries whose ".faction" == this value.
##                 Pass GameEnums.Faction.FRIENDLY for "MVP of our side".
##
## Returns the winning entry as a Dictionary augmented with:
##   { ..., "score": float }
## or an empty Dictionary {} if no candidate exists (empty input, no
## faction match, or every candidate has 0 kills/0 dmg_dealt — we
## explicitly suppress "MVP" when nobody contributed anything to avoid
## awarding the title to a unit that just stood there).
##
## Tie-breaking (deterministic):
##   1. higher score wins
##   2. higher dmg_dealt wins
##   3. higher kills wins
##   4. lexicographic instance_id wins (final unique tiebreaker)
static func pick_mvp(
	per_unit_stats: Dictionary, faction_filter: int
) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = -INF
	# Collect+sort to make the tiebreaker walk deterministic regardless
	# of dict-iteration order (GDScript Dictionary preserves insertion
	# order in practice, but spelling it out keeps tests stable).
	var keys: Array = per_unit_stats.keys()
	keys.sort()
	for k in keys:
		var entry: Dictionary = per_unit_stats[k]
		if int(entry.get("faction", -1)) != faction_filter:
			continue
		var kills: int = int(entry.get("kills", 0))
		var dd: int = int(entry.get("dmg_dealt", 0))
		var dt: int = int(entry.get("dmg_taken", 0))
		var alive: bool = bool(entry.get("alive", false))
		# Skip pure non-contributors — a unit that never touched anyone
		# and tanked nothing isn't an MVP.
		if kills <= 0 and dd <= 0 and (not alive or dt <= 0):
			continue
		var score: float = compute_score(kills, dd, dt, alive)
		if score > best_score:
			best_score = score
			best = entry.duplicate()
			best["score"] = score
		elif is_equal_approx(score, best_score) and not best.is_empty():
			# Tiebreak path — apply secondary keys.
			if dd > int(best.get("dmg_dealt", 0)):
				best = entry.duplicate(); best["score"] = score
			elif dd == int(best.get("dmg_dealt", 0)) and kills > int(best.get("kills", 0)):
				best = entry.duplicate(); best["score"] = score
			elif dd == int(best.get("dmg_dealt", 0)) and kills == int(best.get("kills", 0)):
				if String(entry.get("instance_id", "")) > String(best.get("instance_id", "")):
					best = entry.duplicate(); best["score"] = score
	return best


## Format the MVP row's three-stat micro-line (kills / damage / taken)
## the way BattleResultPanel displays it under the unit name.
##
## Example: format_mvp_microline(5, 240, 80) → "K 5 · D 240 · T 80"
##
## We don't use the same " · " separator gimmick the dual-faction stat
## rows use because this is a single-row breakdown, not a faction
## comparison. The "K/D/T" prefixes carry the semantic load instead.
static func format_mvp_microline(kills: int, dmg_dealt: int, dmg_taken: int) -> String:
	var k: int = max(0, kills)
	var dd: int = max(0, dmg_dealt)
	var dt: int = max(0, dmg_taken)
	return "K %d · D %d · T %d" % [k, dd, dt]
