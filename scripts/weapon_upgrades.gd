class_name WeaponUpgrades
extends RefCounted
## Weapon upgrades the player buys with XP (the [+] buttons on the weapon specs card). Levels live
## on the Player (`upgrades`: weapon key -> {stat -> level}), so they reset with XP at the start of a game.

const MAX_LEVEL := 5
const BOXES := 6      # boxes under each stat; filling them all upgrades the stat by one level
const BOX_COST := 10  # XP to fill one box

## stat -> label and the change per level (a multiplier step).
const STATS := {
	"mag": {"label": "Magazine", "step": 1.0},         # +1 round per level
	"damage": {"label": "Damage", "step": 0.10},   # +10% damage per level
	"reload": {"label": "Reload speed", "step": 0.10},  # -10% reload time per level
	"delay": {"label": "Shot delay", "step": 0.10},     # -10% time between shots per level
	"accuracy": {"label": "Accuracy", "step": 0.10},    # -10% spread per level
	"range": {"label": "Range", "step": 0.10},          # +10% range per level
}


static func level(upgrades: Dictionary, weapon: String, stat: String) -> int:
	return int((upgrades.get(weapon, {}) as Dictionary).get(stat, 0))


## Boxes filled so far towards the next level of `stat` (0..BOXES-1; all BOXES once maxed).
static func filled(upgrades: Dictionary, weapon: String, stat: String) -> int:
	if level(upgrades, weapon, stat) >= MAX_LEVEL:
		return BOXES
	return int((upgrades.get(weapon, {}) as Dictionary).get(stat + "_boxes", 0))


## Fills the next box of `stat` (the caller pays BOX_COST). The last box upgrades the stat one
## level and empties the boxes again. Returns false when the stat is already maxed.
static func fill_box(upgrades: Dictionary, weapon: String, stat: String) -> bool:
	var lv := level(upgrades, weapon, stat)
	if lv >= MAX_LEVEL:
		return false
	if not upgrades.has(weapon):
		upgrades[weapon] = {}
	var n := filled(upgrades, weapon, stat) + 1
	if n >= BOXES:
		upgrades[weapon][stat] = lv + 1
		n = 0
	upgrades[weapon][stat + "_boxes"] = n
	return true


## Extra magazine rounds from the Magazine upgrade.
static func mag_bonus(upgrades: Dictionary, weapon: String) -> int:
	return level(upgrades, weapon, "mag") * int(STATS["mag"]["step"]) + int(WeaponTree.bonus(upgrades, weapon, "mag"))


static func damage_mul(upgrades: Dictionary, weapon: String) -> float:
	return 1.0 + level(upgrades, weapon, "damage") * float(STATS["damage"]["step"]) + WeaponTree.bonus(upgrades, weapon, "damage")


## Multiplier on the reload time (smaller = faster).
static func reload_mul(upgrades: Dictionary, weapon: String) -> float:
	return maxf(0.2, 1.0 - level(upgrades, weapon, "reload") * float(STATS["reload"]["step"]) - WeaponTree.bonus(upgrades, weapon, "reload"))


## Multiplier on the time between shots (smaller = faster).
static func delay_mul(upgrades: Dictionary, weapon: String) -> float:
	return maxf(0.2, 1.0 - level(upgrades, weapon, "delay") * float(STATS["delay"]["step"]) - WeaponTree.bonus(upgrades, weapon, "delay"))


## Multiplier on the shot spread (smaller = tighter groups).
static func spread_mul(upgrades: Dictionary, weapon: String) -> float:
	return maxf(0.1, 1.0 - level(upgrades, weapon, "accuracy") * float(STATS["accuracy"]["step"]) - WeaponTree.bonus(upgrades, weapon, "accuracy"))


## Multiplier on how far a shot travels.
static func range_mul(upgrades: Dictionary, weapon: String) -> float:
	return 1.0 + level(upgrades, weapon, "range") * float(STATS["range"]["step"]) + WeaponTree.bonus(upgrades, weapon, "range")
