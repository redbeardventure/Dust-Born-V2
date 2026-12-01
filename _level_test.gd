extends SceneTree

func _init() -> void:
	for f in ["map_data", "map_renderer", "map_editor", "game_view", "player", "npc_node", "animal_node", "stairs_node", "minimap", "opening_node", "combat", "prop_node", "projectile", "shot_preview"]:
		var s: GDScript = load("res://scripts/%s.gd" % f)
		print("load ", f, " ok=", s != null and s.can_instantiate())

	var d := MapData.empty("town")
	d["polygons"].append(_lv(MapData.new_poly("wood", PackedVector2Array([Vector2(100, 100), Vector2(400, 100), Vector2(400, 400), Vector2(100, 400)])), 1))
	d["polygons"].append(_lv(MapData.new_poly("stone", PackedVector2Array([Vector2(100, 100), Vector2(400, 100), Vector2(400, 400), Vector2(100, 400)])), 0))
	d["roofs"].append(_lv(MapData.new_roof("roof_shingle", PackedVector2Array([Vector2(100, 100), Vector2(400, 100), Vector2(400, 400), Vector2(100, 400)])), 1))
	d["walls"].append(_lv(MapData.new_wall(PackedVector2Array([Vector2(100, 100), Vector2(400, 100), Vector2(400, 400), Vector2(100, 400)]), true), 1))
	d["walls"].append(_lv(MapData.new_wall(PackedVector2Array([Vector2(100, 500), Vector2(400, 500)]), false), 0))
	d["props"].append(_lv(MapData.new_prop("crate", Vector2(250, 250)), 0))
	d["props"].append(_lv(MapData.new_prop("tree", Vector2(700, 700)), 1))
	d["props"].append(_lv(MapData.new_prop("rock", Vector2(800, 700)), 2))
	var n := MapData.new_npc("A", Vector2(250, 250), "pistol", "none", "hostile")
	d["npcs"].append(_lv(n, 1))
	var n2 := MapData.new_npc("B", Vector2(900, 900), "pistol", "none", "hostile")
	d["npcs"].append(_lv(n2, 2))
	d["openings"].append(_lv(MapData.new_opening("door", Vector2(250, 100)), 1))
	d["stairs"].append(MapData.new_stairs(Vector2(500, 500), 0.0, 1, 2))
	d["stairs"].append(MapData.new_stairs(Vector2(600, 500), 0.0, 0, 1))
	d["spawn_level"] = 2

	# round trip
	var txt := JSON.stringify(MapData.to_dict(d))
	var d2 := MapData.from_dict(JSON.parse_string(txt))
	print("stairs ", d2["stairs"].size(), " spawn_level ", d2["spawn_level"])
	print("levels polys ", d2["polygons"].map(func(p): return MapData.level_of(p)), " props ", d2["props"].map(func(p): return MapData.level_of(p)), " npcs ", d2["npcs"].map(func(p): return MapData.level_of(p)))
	print("shown 1->2 inside building(1) ", MapData.level_shown(d2, 2, 1, Vector2(250, 250)), " outdoors ", MapData.level_shown(d2, 2, 1, Vector2(700, 700)), " base0 ", MapData.level_shown(d2, 1, 0, Vector2(700, 700)))

	var r := MapRenderer.new()
	r.physics_enabled = true
	root.add_child(r)
	r.build(d2)
	await process_frame
	for lvl in [1, 2, 0, 1]:
		r.set_level(lvl)
		await process_frame
		var vis_roofs := 0
		for it in r._roof_items:
			if not it["hidden"]:
				vis_roofs += 1
		var solid := 0
		for e in r._lv:
			if e["body"] and (e["n"] as CollisionObject2D).collision_layer != 0:
				solid += 1
		print("level ", lvl, " roofs visible ", vis_roofs, " solid bodies ", solid, " dirt ", r._dirt_node.visible, " bg ", r._bg_node.visible,
				" npcs off ", r._npcs.get_children().map(func(c): return c.off_level), " stairs vis ", r._stairs.get_children().map(func(c): return c.visible))
	r.set_show_all_levels(true)
	print("show all ok")
	quit()


func _lv(o: Dictionary, l: int) -> Dictionary:
	o["level"] = l
	return o
