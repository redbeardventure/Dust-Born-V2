class_name WeaponUpgrades
extends RefCounted
## Stat multipliers from the weapon upgrade trees (see WeaponTree). Parts owned live on the Player
## (`upgrades`: weapon key -> {"tree": {part id -> 1}}), so they reset with XP at the start of a game.


## Extra magazine rounds from Capacity parts.
static func mag_bonus(upgrades: Dictionary, weapon: String) -> int:
	return int(WeaponTree.bonus(upgrades, weapon, "mag"))


static func damage_mul(upgrades: Dictionary, weapon: String) -> float:
	return 1.0 + WeaponTree.bonus(upgrades, weapon, "damage")


## Multiplier on the reload time (smaller = faster).
static func reload_mul(upgrades: Dictionary, weapon: String) -> float:
	return maxf(0.2, 1.0 - WeaponTree.bonus(upgrades, weapon, "reload"))


## Multiplier on the time between shots (smaller = faster). Driven by the Rate of Fire branch.
static func delay_mul(upgrades: Dictionary, weapon: String) -> float:
	return maxf(0.2, 1.0 - WeaponTree.bonus(upgrades, weapon, "delay"))


## Multiplier on the shot spread (smaller = tighter groups).
static func spread_mul(upgrades: Dictionary, weapon: String) -> float:
	return maxf(0.1, 1.0 - WeaponTree.bonus(upgrades, weapon, "accuracy"))


## Multiplier on how far a shot travels.
static func range_mul(upgrades: Dictionary, weapon: String) -> float:
	return 1.0 + WeaponTree.bonus(upgrades, weapon, "range")
