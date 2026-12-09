class_name WeaponTree
extends RefCounted
## Per-weapon-type upgrade trees (opened from the weapon customization screen or the inventory "+").
## Each weapon type has one branch per stat (Accuracy, Damage, Rate of Fire, Reload, Capacity,
## Range). A branch is a chain of named gunsmith parts: each part is bought once with XP and is
## locked until the part before it in the same branch is owned.
## Ownership lives on the Player: upgrades[weapon]["tree"][part id] -> 1. Part ids are
## "<stat>_<index>" (e.g. "accuracy_0"), unique within one weapon's tree.
## Stat bonuses feed the multipliers in WeaponUpgrades, so gameplay and the specs card pick them up.

## Branch order (one row each on the tree screen) and their captions.
const BRANCHES := ["accuracy", "damage", "delay", "reload", "mag", "range"]
const BRANCH_LABELS := {
	"accuracy": "Accuracy", "damage": "Damage", "delay": "Rate of Fire",
	"reload": "Reload", "mag": "Capacity", "range": "Range",
}
const BRANCH_COLORS := {
	"accuracy": Color(0.5, 0.85, 0.5), "damage": Color(0.85, 0.3, 0.25), "delay": Color(0.9, 0.75, 0.3),
	"reload": Color(0.35, 0.65, 0.9), "mag": Color(0.95, 0.85, 0.5), "range": Color(0.68, 0.45, 0.95),
}

## XP price of a part by its position in the branch (1st, 2nd, ...). Capacity parts cost more.
const TIER_COST := [10, 20, 35, 50, 75]
const MAG_COST_MUL := 1.5

## Weapon type -> stat -> parts in unlock order: [name, step]. Step is the stat change of that one
## part: a fraction (0.08 = 8%) for every stat except "mag", which is extra rounds.
const TREES := {
	"pistol": {  # Revolver
		"accuracy": [["Nickel Plating", 0.08], ["Dovetail Front Sight", 0.10], ["Cylinder Flute Milling", 0.12]],
		"damage": [["Reboring", 0.08], ["High Velocity Loads", 0.10], ["Magnum Loads", 0.12], ["Hollow Point", 0.15]],
		"delay": [["Custom Ivory", 0.05], ["Double Action Tuning", 0.05], ["Hair Trigger", 0.06],
				["Trigger Guard Removal", 0.07], ["Hammerless Mechanisms", 0.07]],
		"reload": [["Spare Cylinder", 0.06], ["Swing-out Cylinder", 0.07], ["Moon Clips", 0.08], ["Speed Loader", 0.09]],
		"mag": [["Expanded Cylinder", 1], ["Enhanced Expanded Cylinder", 1], ["Improved Cylinder", 1]],
		"range": [["Extra Powder", 0.08], ["Extended Barrel", 0.10], ["Improved Rifling", 0.12]],
	},
	"rifle": {
		"accuracy": [["Muzzle Brake", 0.05], ["Adjustable Sights", 0.06], ["Heavy Barrel", 0.06],
				["Scope Mount", 0.07], ["Improved Rifling", 0.08]],
		"damage": [["Reboring", 0.08], ["High Velocity Loads", 0.10], ["Cartridge Conversion", 0.12], ["High Brass Load", 0.15]],
		"delay": [["Custom Stock", 0.08], ["Conversion to Breechloader", 0.10], ["Automatic Ejectors", 0.12]],
		"reload": [["Speed Strips", 0.06], ["Extended Baseplates", 0.07], ["Improved Barrel Twist", 0.08], ["Top-break Frame", 0.09]],
		"mag": [["Extended Magazine", 1], ["High-capacity Detachable Magazine", 1], ["Double Stack Magazine", 2], ["Drum Magazine", 3]],
		"range": [["Heavy Stock", 0.05], ["Improved Sights", 0.06], ["Improved Muzzle Crown", 0.06],
				["Extra-long Barrel", 0.07], ["Two-Stage Trigger", 0.08]],
	},
	"shotgun": {
		"accuracy": [["Vertical Grip", 0.08], ["Ported Barrel", 0.10], ["Barrel Relining", 0.12]],
		"damage": [["Reboring", 0.08], ["Hot Loads", 0.10], ["Improved Buckshot", 0.12], ["High Pressure Load", 0.15]],
		"delay": [["Custom Checkering", 0.08], ["Barrel Bubbing (Cutting)", 0.10], ["Precision Trigger", 0.12]],
		"reload": [["Side Saddle", 0.06], ["Enhanced Loading Ejector", 0.07], ["Shell Caddie", 0.08], ["Dual-Loading", 0.09]],
		"mag": [["Shorter Shells", 1], ["Extended Tube", 1], ["Improved Tube", 1]],
		"range": [["Choke Boring", 0.08], ["Enhanced Choke", 0.10], ["Recoil Compensator", 0.12]],
	},
}

## Weapons that share another weapon's tree (and its bought parts).
const SHARED := {"flintlock": "rifle"}

## Weapon type -> name shown on the Skill Tree screens, in the order they are listed there.
const TYPE_LABELS := {"pistol": "Revolver", "rifle": "Rifle", "shotgun": "Shotgun"}


static func type_label(weapon: String) -> String:
	return str(TYPE_LABELS.get(tree_key(weapon), Weapons.label(weapon)))


## The tree type used by `weapon` ("" when it has no tree, e.g. dynamite or bottles).
static func tree_key(weapon: String) -> String:
	var k: String = SHARED.get(weapon, weapon)
	return k if TREES.has(k) else ""


static func has_tree(weapon: String) -> bool:
	return tree_key(weapon) != ""


## Every part of `weapon`'s tree as a Dictionary: id, label, stat, step, cost, tier, needs, color, desc.
static func nodes(weapon: String) -> Array:
	var out: Array = []
	var k := tree_key(weapon)
	if k == "":
		return out
	var tree: Dictionary = TREES[k]
	for stat in BRANCHES:
		var parts: Array = tree.get(stat, [])
		for i in parts.size():
			out.append(_make(stat, i, parts[i]))
	return out


## Parts of one branch, in unlock order.
static func branch(weapon: String, stat: String) -> Array:
	var out: Array = []
	var k := tree_key(weapon)
	if k == "":
		return out
	var parts: Array = (TREES[k] as Dictionary).get(stat, [])
	for i in parts.size():
		out.append(_make(stat, i, parts[i]))
	return out


static func _make(stat: String, i: int, part: Array) -> Dictionary:
	var step := float(part[1])
	var cost := int(TIER_COST[mini(i, TIER_COST.size() - 1)])
	if stat == "mag":
		cost = roundi(cost * MAG_COST_MUL)
	return {
		"id": "%s_%d" % [stat, i], "label": str(part[0]), "stat": stat, "step": step,
		"cost": cost, "tier": i, "needs": "" if i == 0 else "%s_%d" % [stat, i - 1],
		"color": BRANCH_COLORS[stat], "desc": effect_text(stat, step),
	}


## What one part does, e.g. "-8% spread" or "+2 rounds".
static func effect_text(stat: String, step: float) -> String:
	var pct := roundi(step * 100.0)
	match stat:
		"accuracy": return "-%d%% spread" % pct
		"damage": return "+%d%% damage" % pct
		"delay": return "-%d%% time between shots" % pct
		"reload": return "-%d%% reload time" % pct
		"mag": return "+%d round%s" % [int(step), "" if int(step) == 1 else "s"]
		"range": return "+%d%% range" % pct
	return ""


static func node(weapon: String, id: String) -> Dictionary:
	for n in nodes(weapon):
		if str(n["id"]) == id:
			return n
	return {}


## Parts are stored under the weapon type (tree_key), so weapons sharing a tree share the parts.
static func is_owned(upgrades: Dictionary, weapon: String, id: String) -> bool:
	var tree: Dictionary = (upgrades.get(tree_key(weapon), {}) as Dictionary).get("tree", {})
	return int(tree.get(id, 0)) > 0


## Total bonus the tree gives `stat` (e.g. 0.18 = 8% + 10%). Capacity is in rounds.
static func bonus(upgrades: Dictionary, weapon: String, stat: String) -> float:
	var total := 0.0
	for n in branch(weapon, stat):
		if is_owned(upgrades, weapon, str(n["id"])):
			total += float(n["step"])
	return total


## Parts owned and parts in total for one branch.
static func progress(upgrades: Dictionary, weapon: String, stat: String) -> Vector2i:
	var parts := branch(weapon, stat)
	var owned := 0
	for n in parts:
		if is_owned(upgrades, weapon, str(n["id"])):
			owned += 1
	return Vector2i(owned, parts.size())


## The part that must be bought first, as readable text ("" when the part is unlocked).
static func missing(upgrades: Dictionary, weapon: String, id: String) -> String:
	var req := str(node(weapon, id).get("needs", ""))
	if req == "" or is_owned(upgrades, weapon, req):
		return ""
	return str(node(weapon, req)["label"])


static func is_unlocked(upgrades: Dictionary, weapon: String, id: String) -> bool:
	return missing(upgrades, weapon, id) == ""


## Buys part `id` if it exists, is unlocked and not owned yet. The caller pays the part's "cost" XP.
static func buy(upgrades: Dictionary, weapon: String, id: String) -> bool:
	if node(weapon, id).is_empty() or is_owned(upgrades, weapon, id) or not is_unlocked(upgrades, weapon, id):
		return false
	var k := tree_key(weapon)
	if not upgrades.has(k):
		upgrades[k] = {}
	if not (upgrades[k] as Dictionary).has("tree"):
		upgrades[k]["tree"] = {}
	upgrades[k]["tree"][id] = 1
	return true
