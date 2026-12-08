extends SceneTree


func _init() -> void:
	var d := MapData.empty("fantasy")
	var pts := PackedVector2Array([Vector2(300, 300), Vector2(700, 300), Vector2(700, 520), Vector2(300, 520)])
	var p := MapData.new_poly("carpet_persian_red", pts)
	p["fray"] = false
	d["polygons"].append(p)
	var back := MapData.from_dict(MapData.to_dict(d))
	print("round-trip fray: ", back["polygons"][0].get("fray", "default on"))
	MapData.working = d
	var ed: Node = load("res://scenes/map_editor.tscn").instantiate()
	root.add_child(ed)
	for i in 8:
		await process_frame
	print("editor ok")
	quit()
