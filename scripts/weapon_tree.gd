class_name WeaponTree
extends RefCounted
## The upgrade tree every ranged weapon has (opened from the weapon customization screen).
## Each node is bought level by level with XP and is locked until its prerequisite nodes reach
## the level listed in "needs". Levels live on the Player: upgrades[weapon]["tree"][node id] -> level.
## Stat nodes feed the multipliers in WeaponUpgrades (see WeaponUpgrades.tree_bonus), so the specs
## card and the gameplay code pick them up without further changes.
##
## Layout (col/row place the card on the tree screen; "needs" draws the arrows):
##   Power ──┐
##           ├─> Steady Aim ─> Quick Hands ─> Long Barrel ─> Extra Round
##   Handling┘

const NODES := [
	{"id": "power", "label": "Power", "stat": "damage", "step": 0.03, "max": 10, "cost": 5,
			"col": 0, "row": 0.0, "needs": {}, "color": Color(0.85, 0.3, 0.25),
			"desc": "+3% damage per level."},
	{"id": "handling", "label": "Handling", "stat": "reload", "step": 0.03, "max": 10, "cost": 5,
			"col": 0, "row": 1.0, "needs": {}, "color": Color(0.35, 0.65, 0.9),
			"desc": "-3% reload time per level."},
	{"id": "steady", "label": "Steady Aim", "stat": "accuracy", "step": 0.05, "max": 5, "cost": 10,
			"col": 1, "row": 0.5, "needs": {"power": 5, "handling": 5}, "color": Color(0.5, 0.85, 0.5),
			"desc": "-5% spread per level."},
	{"id": "quick", "label": "Quick Hands", "stat": "delay", "step": 0.03, "max": 10, "cost": 10,
			"col": 2, "row": 0.5, "needs": {"steady": 5}, "color": Color(0.9, 0.75, 0.3),
			"desc": "-3% time between shots per level."},
	{"id": "barrel", "label": "Long Barrel", "stat": "range", "step": 0.04, "max": 5, "cost": 15,
			"col": 3, "row": 0.5, "needs": {"quick": 5}, "color": Color(0.8, 0.6, 0.35),
			"desc": "+4% range per level."},
	{"id": "round", "label": "Extra Round", "stat": "mag", "step": 1.0, "max": 1, "cost": 50,
			"col": 4, "row": 0.5, "needs": {"barrel": 5}, "color": Color(0.95, 0.85, 0.5),
			"desc": "+1 round in the magazine."},
]


static func node(id: String) -> Dictionary:
	for n in NODES:
		if str(n["id"]) == id:
			return n
	return {}


static func level(upgrades: Dictionary, weapon: String, id: String) -> int:
	var tree: Dictionary = (upgrades.get(weapon, {}) as Dictionary).get("tree", {})
	return int(tree.get(id, 0))


## Total bonus the tree gives `stat` (e.g. 0.15 = 5 levels of a 0.03 node). Magazine is in rounds.
static func bonus(upgrades: Dictionary, weapon: String, stat: String) -> float:
	var total := 0.0
	for n in NODES:
		if str(n["stat"]) == stat:
			total += level(upgrades, weapon, str(n["id"])) * float(n["step"])
	return total


## Prerequisites still unmet, as readable text ("" when the node is unlocked).
static func missing(upgrades: Dictionary, weapon: String, id: String) -> String:
	var parts: PackedStringArray = []
	var needs: Dictionary = node(id).get("needs", {})
	for req in needs:
		var have := level(upgrades, weapon, str(req))
		if have < int(needs[req]):
			parts.append("%s %d/%d" % [node(str(req))["label"], have, int(needs[req])])
	return ", ".join(parts)


static func is_unlocked(upgrades: Dictionary, weapon: String, id: String) -> bool:
	return missing(upgrades, weapon, id) == ""


static func is_maxed(upgrades: Dictionary, weapon: String, id: String) -> bool:
	return level(upgrades, weapon, id) >= int(node(id)["max"])


## Buys one level of `id` if it is unlocked and not maxed. The caller pays the node's "cost" XP.
static func buy(upgrades: Dictionary, weapon: String, id: String) -> bool:
	if node(id).is_empty() or is_maxed(upgrades, weapon, id) or not is_unlocked(upgrades, weapon, id):
		return false
	if not upgrades.has(weapon):
		upgrades[weapon] = {}
	if not (upgrades[weapon] as Dictionary).has("tree"):
		upgrades[weapon]["tree"] = {}
	upgrades[weapon]["tree"][id] = level(upgrades, weapon, id) + 1
	return true
