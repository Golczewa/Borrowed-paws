extends SceneTree
## godot --headless --path . --script res://verification/validate_catalog.gd

var problems := PackedStringArray()
var heists: Dictionary[StringName, PawHeist] = {}
var unlocked: Dictionary[StringName, bool] = {}
var attainable: Dictionary[StringName, bool] = {}

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var catalog: PawCatalog = load("res://content/catalog.tres")
	for entry in catalog.heists:
		if entry == null:
			problems.append("catalog.heists: brak zasobu")
			continue
		if entry.id == &"" or heists.has(entry.id):
			problems.append("%s: niepoprawne lub powtórzone id %s" % [entry.resource_path, entry.id])
		heists[entry.id] = entry
		await check_board(entry)
	claim_reachable()
	for id in heists:
		if not unlocked.has(id):
			problems.append("%s: brak drogi od pustego profilu" % id)
	for problem in problems:
		push_error(problem)
	print("Catalog: %d heists, %d errors" % [heists.size(), problems.size()])
	quit(0 if problems.is_empty() else 1)

func check_board(heist: PawHeist) -> void:
	if heist.board == null or heist.security == null:
		problems.append("%s: brak board / security" % heist.resource_path)
		return
	var board := heist.board.instantiate()
	var markers: Dictionary = {}
	for node in board.find_children("*", "Marker3D", true, false):
		if node is PawMarker:
			if node.id == &"" or markers.has(node.id):
				problems.append("%s: powtórzony lub pusty marker %s" % [heist.board.resource_path, node.id])
			markers[node.id] = node
	var required: Array[StringName] = [&"pedestal", &"stash", &"evidence", &"cat_main",
		heist.security.report_marker_id, heist.security.release_marker_id, heist.security.alarm_marker_id]
	if &"crate" in heist.preparation_ids:
		required.append(&"prepared_stash")
	if &"side" in heist.preparation_ids:
		required.append(&"cat_side")
	var ids: Dictionary = {}
	var roles: Dictionary = {}
	for member in heist.cast:
		if not member or not member.species or not member.species.body_scene or not member.role:
			problems.append("%s.cast: brak postaci, sceny gatunku lub roli" % heist.id)
			continue
		if ids.has(member.body_id) or member.body_id == &"":
			problems.append("%s.cast: powtórzone lub puste body_id %s" % [heist.id, member.body_id])
		ids[member.body_id] = true
		roles[member.role.id] = true
		required.append(member.spawn_id)
		required.append_array(member.routine_stops)
	for id in [heist.guard_id, heist.starting_body]:
		if not ids.has(id):
			problems.append("%s.cast: brak ciała %s" % [heist.id, id])
	for relation in heist.security.relationships:
		if not ids.has(relation.requester_id) or not ids.has(relation.target_id):
			problems.append("%s.security: relacja poza obsadą" % heist.id)
	var request_ids: Dictionary = {}
	for request in heist.requests:
		if not request or request.variants.is_empty() or not request.variants.back().is_fallback():
			problems.append("%s.requests: brak ostatniej odpowiedzi domyślnej" % heist.id)
			continue
		if request_ids.has(request.id):
			problems.append("%s.requests: powtórzona prośba %s" % [heist.id, request.id])
		request_ids[request.id] = true
		for role in request.target_role_ids:
			if not roles.has(role):
				problems.append("%s.%s.target_role_ids: brak %s" % [heist.id, request.id, role])
		for variant in request.variants:
			if variant.marker_id != &"":
				required.append(variant.marker_id)
			if variant.requires_access_marker_id != &"":
				required.append(variant.requires_access_marker_id)
	for key in required:
		if not markers.has(key):
			problems.append("%s: brak markera %s" % [heist.board.resource_path, key])
	if heist.loot_id == &"" or heist.loot_scene == null:
		problems.append("%s: brak łupu" % heist.id)
	var map: RID = root.world_3d.navigation_map
	NavigationServer3D.map_set_use_async_iterations(map, false)
	for region in board.find_children("*", "NavigationRegion3D", true, false):
		NavigationServer3D.region_set_use_async_iterations(region.get_rid(), false)
	root.add_child(board)
	for step in 8:
		await physics_frame
	var hero := heist.cast.filter(func(member): return member != null and member.body_id == heist.starting_body)
	if not hero.is_empty() and markers.has(hero[0].spawn_id):
		var start: Vector3 = markers[hero[0].spawn_id].global_position
		NavigationServer3D.map_force_update(map)
		var destinations: Array[Node3D] = []
		for id in [&"pedestal", &"cat_main", &"cat_side"]:
			if markers.has(id):
				destinations.append(markers[id])
		for fixture in board.find_children("*", "StaticBody3D", true, false):
			if fixture is PawDisplayCase:
				destinations.erase(markers.get(&"pedestal"))
				if fixture.pedal == null or fixture.return_gate == null or fixture.pickup_approach == null:
					problems.append("%s: gablota wymaga pedału i kraty" % heist.id)
					continue
				destinations.append(fixture.pedal)
				destinations.append(fixture.pickup_approach)
		for destination in destinations:
			var point := destination.global_position
			var path := NavigationServer3D.map_get_path(map, start, point, true, 0xFFFFFFFF)
			if path.is_empty() or path[-1].distance_to(point) > 0.95:
				problems.append("%s.%s: brak przejścia z punktu startu" % [heist.board.resource_path, destination.name])
	board.free()

func claim_reachable() -> void:
	var updated := true
	while updated:
		updated = false
		for heist in heists.values():
			if unlocked.has(heist.id):
				continue
			if not heist.unlock_all.all(func(key): return attainable.has(key)):
				continue
			if not heist.unlock_any.is_empty() and not heist.unlock_any.any(func(key): return attainable.has(key)):
				continue
			unlocked[heist.id] = true
			attainable[heist.loot_id] = true
			attainable[StringName("completed." + String(heist.id))] = true
			for discovery in heist.discoveries:
				attainable[discovery] = true
			updated = true
