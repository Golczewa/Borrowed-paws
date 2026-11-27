extends SceneTree
## godot --headless --path . --fixed-fps 60 --script res://verification/campaign_flow.gd

const GAME := preload("res://scenes/game.tscn")
const CATALOG := preload("res://content/catalog.tres")
const STATION_REACH := 1.65
const STATIONS := [&"Map", &"Cat", &"Collection"]

var _path := ProjectSettings.globalize_path("res://.godot/campaign_test_%s.json" %
		Crypto.new().generate_random_bytes(8).hex_encode())
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_verify_migration_and_saves()
	_verify_unlock_orders()
	await _verify_game_flow()
	for suffix in ["", ".bak", ".tmp", ".bak.tmp"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)
	if _failures == 0:
		print("PASS campaign migration, interrupted save, alternate unlocks, preparations, replay, restart and walkable hideout")
	quit(1 if _failures else 0)


func _verify_migration_and_saves() -> void:
	var store := CampaignSaveStore.new(_path)
	_check(not store.load_profile().blocked, "A missing profile starts a new campaign")
	var legacy := {
		"schema_version": 1,
		"loot": ["bell", "loot.known_only_to_old_release"],
		"completed": ["heist.night_exhibition"],
		"discoveries": ["postal_tip"],
		"results": [{
			"attempt_id": "old-attempt", "heist_id": "heist.night_exhibition",
			"success": true, "loot_id": "bell",
		}],
	}
	_write(_path, JSON.stringify(legacy))
	var loaded := store.load_profile()
	var migrated: CampaignState = loaded.profile
	_check(migrated.owns_loot(&"loot.bell") and migrated.completed(&"night_exhibition") and
		migrated.has_fact(&"story.postal_tip") and migrated.latest_result().prep_id == "info", "Legacy fields and IDs migrate")
	_check(migrated.owns_loot(&"loot.known_only_to_old_release"), "Unrecognized IDs survive migration")
	_check(store.save_profile(migrated) == OK, "Verified profile can replace an older profile on disk")

	_write(_path + ".tmp", "{improperly interrupted")
	_check(store.load_profile().profile.owns_loot(&"loot.bell"), "A partial temporary write cannot replace the committed save")
	_write(_path, "{invalid")
	loaded = store.load_profile()
	_check(not loaded.blocked and not loaded.message.is_empty() and loaded.profile.owns_loot(&"loot.bell"), "A damaged primary falls back to the previous valid save")
	_check(store.save_profile(migrated) == OK and store.load_profile().profile.owns_loot(&"loot.bell"), "A recovered profile can replace the damaged primary")

	var future := '{"schema_version": 99, "flag": "untouched"}'
	_write(_path, future)
	_check(store.load_profile().blocked and store.save_profile(migrated) != OK and FileAccess.get_file_as_string(_path) == future,
		"Future schema is protected from overwrite even with a valid backup")
	DirAccess.remove_absolute(_path)
	DirAccess.remove_absolute(_path + ".bak")


func _verify_unlock_orders() -> void:
	var exhibition: PawHeist = CATALOG.find_heist(&"night_exhibition")
	var depot: PawHeist = CATALOG.find_heist(&"depot")
	var sorting: PawHeist = CATALOG.find_heist(&"sorting_office")
	var empty := CampaignState.new()
	_check(empty.is_available(exhibition) and empty.is_available(depot) and not empty.is_available(sorting), "Starting map has both entry heists and hides the sorting office")
	var earned_bell := empty.after_attempt(_result("bell", exhibition, true), exhibition)
	var earned_tip := empty.after_attempt(_result("tip", depot, true), depot)
	_check(earned_bell.is_available(sorting), "Bell alone unlocks sorting office on the first profile")
	_check(earned_tip.is_available(sorting) and not earned_tip.owns_loot(exhibition.loot_id), "The depot clue independently unlocks sorting office")
	var both := earned_tip.after_attempt(_result("bell", exhibition, true), exhibition)
	var both_reverse := earned_bell.after_attempt(_result("tip", depot, true), depot)
	_check(both.is_available(sorting) and both_reverse.is_available(sorting), "Both acquisition orders unlock the same target")

	var gated := PawHeist.new()
	gated.id = &"test.all_and_any"
	gated.unlock_all = [&"completed.night_exhibition", &"story.postal_tip"]
	gated.unlock_any = [&"loot.bell", &"loot.unavailable"]
	_check(not earned_bell.is_available(gated) and not earned_tip.is_available(gated) and both.is_available(gated), "All mandatory facts and at least one alternative are required")
	var with_seal := both.after_attempt(_result("seal", sorting, true), sorting)
	_check(with_seal.has_fact(&"story.returned_letters"), "The seal reveals the returned letters")


func _verify_game_flow() -> void:
	var game = GAME.instantiate()
	game.campaign_path = _path
	root.add_child(game)
	await _ticks(10)

	var hub = _slot(game)
	if not await _verify_hideout_controls(hub):
		return
	if not await _open_station(hub, &"Map"):
		return
	_check(hub.get_node("%Map").get_child_count() == 2, "The starting map offers the two entry heists")
	_check(hub.get_node("%Launch").disabled and hub.get_node("%Diorama").exhibited.is_empty(), "Start requires a preparation and staged exhibits are empty")
	await _choose_prep(hub, 2)
	_check(not hub.get_node("%Launch").disabled, "Selecting a preparation enables the heist")
	var session = await _launch_from_map(game, hub)
	if session == null:
		return
	_check(session.heist_id == &"night_exhibition" and session.prep_id == &"side", "The hideout hands the selected preparation to the session")
	var abandoned: String = session.attempt_id
	session.restart_requested.emit()
	await process_frame
	session = _slot(game)
	_check(session.attempt_id != abandoned and session.prep_id == &"side" and game.profile.latest_result().is_empty(), "In-heist restart uses a fresh attempt with the same preparation")

	session.record_fact(&"alarm")
	session.fail_attempt()
	await _ticks(10)
	hub = _slot(game)
	if not await _verify_arrival(hub) or not await _open_station(hub, &"Cat"):
		return
	_check("alarmie" in hub.get_node("%NoteBody").text, "The cat describes the failed attempt when approached")
	_check(not game.profile.latest_result().success and not game.profile.has_fact(&"alarm"), "Failure is recorded without retaining attempt facts as campaign progress")
	_check(hub.get_node("%Diorama").exhibited.is_empty(), "Failure earns no exhibits")

	await _tap(KEY_ESCAPE)
	if not await _open_station(hub, &"Map"):
		return
	_check(hub.get_node("%Launch").text == "Ponów próbę", "The map offers a retry after a failed attempt")
	session = await _launch_from_map(game, hub)
	if session == null:
		return
	_check(session.prep_id == &"side", "Retry from the result preserves the last preparation")
	var result := _result(session.attempt_id, CATALOG.find_heist(session.heist_id), true, "side",
			["alarm", "confiscated", "recovered", "seen_swap", "exit.side"])
	for fact in result.facts:
		session.record_fact(StringName(fact))
	DirAccess.make_dir_absolute(_path + ".tmp")
	session.complete_attempt()
	session.attempt_finished.emit(result)
	await process_frame
	var save_failed_correctly := _check(_slot(game) == session and game.has_node("SaveError") and not game.profile.owns_loot(&"loot.bell"),
		"Save error retains the finished session and keeps committed progress unchanged")
	DirAccess.remove_absolute(_path + ".tmp")
	if not save_failed_correctly:
		return
	var retry: Button = game.get_node("SaveError").find_child("RetrySave", true, false)
	retry.pressed.emit()
	await _ticks(10)
	hub = _slot(game)
	if not await _verify_arrival(hub) or not await _open_station(hub, &"Collection"):
		return
	var collection: String = hub.get_node("%NoteBody").text
	var bell := CATALOG.find_heist(&"night_exhibition").loot_name
	_check(bell in collection and "mimo alarmu" not in collection, "The collection lists the earned bell and the cat keeps the result commentary")
	await _tap(KEY_ESCAPE)
	if not await _open_station(hub, &"Cat"):
		return
	_check(game.profile.to_dict().attempts.size() == 2 and game.profile.has_attempt(result.attempt_id), "Repeated completion settles the same attempt once")
	var note: String = hub.get_node("%NoteBody").text
	_check("mimo alarmu" in note and "Odzyskałeś" in note and "bocznym" in note and "Ktoś widział" in note, "Cat comments reflect the actual alarm, recovery, swap and exit")

	await _tap(KEY_ESCAPE)
	if not await _open_station(hub, &"Map"):
		return
	_check(hub.get_node("%Map").get_child_count() == 3 and hub.get_node("%Diorama").exhibited.size() == 1, "Retry exposes the sorting office and shows exactly one exhibit")
	await _choose_prep(hub, 1)
	session = await _launch_from_map(game, hub)
	if session == null:
		return
	_check(session.prep_id == &"crate", "Replaying a completed heist allows a different preparation")
	session.complete_attempt()
	await _ticks(10)
	hub = _slot(game)
	if not await _verify_arrival(hub) or not await _open_station(hub, &"Cat"):
		return
	_check("bez alarmu" in hub.get_node("%NoteBody").text and hub.get_node("%Diorama").exhibited.size() == 1, "Quiet replay changes the comment without duplicating the exhibit")

	await _tap(KEY_ESCAPE)
	if not await _open_station(hub, &"Map"):
		return
	var sorting_button: Button = hub.get_node("%Map").get_child(2)
	await _click(sorting_button)
	await _choose_prep(hub, 0)
	session = await _launch_from_map(game, hub)
	if session == null:
		return
	_check(session.heist_id == &"sorting_office" and session.prep_id == &"info", "The newly unlocked heist is playable with the information preparation")
	session.complete_attempt()
	await _ticks(10)
	hub = _slot(game)
	if not await _verify_arrival(hub) or not await _open_station(hub, &"Cat"):
		return
	_check("brata" in hub.get_node("%NoteBody").text and hub.get_node("%Diorama").exhibited.size() == 2, "The ending includes a readable letter and exhibits the seal")

	game.queue_free()
	await process_frame
	game = GAME.instantiate()
	game.campaign_path = _path
	root.add_child(game)
	await _ticks(10)
	hub = _slot(game)
	if not await _verify_arrival(hub) or not await _open_station(hub, &"Cat"):
		return
	_check(hub.get_node("%Map").get_child_count() == 3 and hub.get_node("%Diorama").exhibited.size() == 2 and
		"brata" in hub.get_node("%NoteBody").text and game.profile.to_dict().attempts.size() == 4, "Reload restores each exhibit, the ending and a unique committed history")
	game.queue_free()
	await process_frame


func _verify_hideout_controls(hub: Node) -> bool:
	if not await _verify_arrival(hub):
		return false
	var hero := _hero(hub)
	var basis := root.get_camera_3d().global_basis
	var right := basis.x.slide(Vector3.UP).normalized()
	var forward := -basis.z.slide(Vector3.UP).normalized()
	for key in [KEY_D, KEY_A, KEY_W, KEY_S]:
		var direction: Vector3 = {KEY_D: right, KEY_A: -right, KEY_W: forward, KEY_S: -forward}[key]
		var start := hero.global_position
		_set_key(key, true)
		await _ticks(16)
		_set_key(key, false)
		await _ticks(10)
		_check((hero.global_position - start).dot(direction) > 0.25 and hero.is_on_floor(), "WASD moves the raccoon across the floor")

	var floor_height := hero.global_position.y
	_set_key(KEY_SPACE, true)
	await _ticks(12)
	_set_key(KEY_SPACE, false)
	_check(not hero.is_on_floor() and hero.global_position.y > floor_height + 0.25, "Space lifts the raccoon off the floor")
	await _ticks(100)
	_check(hero.is_on_floor() and absf(hero.global_position.y - floor_height) < 0.1, "The raccoon lands on the hideout floor")

	if not await _open_station(hub, &"Map"):
		return false
	var at_map := hero.global_position
	_set_key(KEY_S, true)
	_set_key(KEY_SPACE, true)
	await _ticks(16)
	_set_key(KEY_SPACE, false)
	_check(hero.global_position.distance_to(at_map) < 0.05 and hero.is_on_floor(), "The open map blocks walking and jumping")
	await _tap(KEY_ESCAPE)
	_check(_panels_closed(hub), "Escape closes the map")
	await _ticks(14)
	_set_key(KEY_S, false)
	await _ticks(10)
	_check((hero.global_position - at_map).dot(-forward) > 0.25 and hero.is_on_floor(), "Closing the map restores the held movement key")
	if not await _open_station(hub, &"Map"):
		return false
	await _click(hub.get_node("%CloseMap"))
	_check(_panels_closed(hub), "The map close button returns to movement")

	if not await _open_station(hub, &"Cat"):
		return false
	_check("zaginionych listów" in hub.get_node("%NoteBody").text, "The cat gives the opening story clue")
	var at_cat := hero.global_position
	_set_key(KEY_S, true)
	await _ticks(16)
	_set_key(KEY_S, false)
	_check(hero.global_position.distance_to(at_cat) < 0.05, "The open cat dialogue blocks walking")
	await _tap(KEY_ESCAPE)
	_check(_panels_closed(hub), "Escape closes the cat dialogue")

	if not await _open_station(hub, &"Collection"):
		return false
	_check("Na półce jest miejsce" in hub.get_node("%NoteBody").text, "The empty collection opens at the shelf")
	await _click(hub.get_node("%CloseNote"))
	return _check(_panels_closed(hub), "The collection close button returns to movement")


func _verify_arrival(hub: Node) -> bool:
	if not _check(hub.name == &"Hideout" and _hero(hub) != null, "The game opens the playable hideout"):
		return false
	var hero := _hero(hub)
	var camera := root.get_camera_3d()
	if not _check(camera != null and hub.is_ancestor_of(camera) and hero.is_on_floor(), "The hideout has an active world camera and the raccoon stands on the floor"):
		return false
	_check(_panels_closed(hub), "Arrival leaves the map and result dialogue closed")
	for station in STATIONS:
		var marker := _station(hub, station)
		if not _check(marker != null, "The hideout has a %s station" % station):
			return false
		_check(_horizontal_offset(hero, marker).length() > STATION_REACH, "The raccoon spawns away from %s" % station)
	await _tap(KEY_X)
	return _check(_panels_closed(hub), "X cannot open any station panel from a distance")


func _open_station(hub: Node, station: StringName) -> bool:
	if not _check(_panels_closed(hub), "The raccoon can walk to %s with the panels closed" % station):
		return false
	var hero := _hero(hub)
	var marker := _station(hub, station)
	if not await _walk_to(hero, marker):
		return false
	await _tap(KEY_X)
	var map_visible: bool = hub.get_node("%MapPanel").is_visible_in_tree()
	var note_visible: bool = hub.get_node("%Note").is_visible_in_tree()
	return _check(map_visible == (station == &"Map") and note_visible == (station != &"Map"),
			"X opens just the nearby %s panel" % station)


func _walk_to(hero: AnimalCharacter, marker: Node3D) -> bool:
	var held: Array[Key] = []
	for _tick in 240:
		var offset := _horizontal_offset(hero, marker)
		if offset.length() < 1.0 or not hero.is_on_floor():
			break
		var basis := root.get_camera_3d().global_basis
		var side := offset.dot(basis.x.slide(Vector3.UP).normalized())
		var front := offset.dot(-basis.z.slide(Vector3.UP).normalized())
		var wanted: Array[Key] = []
		if absf(side) > absf(front) * 0.5:
			wanted.append(KEY_A if side < 0.0 else KEY_D)
		if absf(front) > absf(side) * 0.5:
			wanted.append(KEY_S if front < 0.0 else KEY_W)
		for key in held:
			if key not in wanted:
				_set_key(key, false)
		for key in wanted:
			if key not in held:
				_set_key(key, true)
		held = wanted
		await physics_frame
	for key in held:
		_set_key(key, false)
	var kept_contact := hero.is_on_floor()
	await _ticks(10)
	return _check(kept_contact and hero.is_on_floor() and _horizontal_offset(hero, marker).length() <= STATION_REACH,
			"WASD reaches %s on the floor (%s to %s)" % [marker.name, hero.global_position, marker.global_position])


func _hero(hub: Node) -> AnimalCharacter:
	return hub.get_node_or_null("%Diorama/Raccoon") as AnimalCharacter


func _station(hub: Node, station: StringName) -> Node3D:
	return hub.get_node_or_null("%Diorama/Stations/" + String(station)) as Node3D


func _horizontal_offset(hero: AnimalCharacter, marker: Node3D) -> Vector3:
	return (marker.global_position - hero.global_position).slide(Vector3.UP)


func _panels_closed(hub: Node) -> bool:
	return not hub.get_node("%MapPanel").is_visible_in_tree() and not hub.get_node("%Note").is_visible_in_tree()


func _ticks(count: int) -> void:
	for _tick in count:
		await physics_frame


func _tap(key: Key) -> void:
	_set_key(key, true)
	await _ticks(2)
	_set_key(key, false)
	await _ticks(3)


func _set_key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _click(button: Button) -> void:
	if not _check(button.is_visible_in_tree() and not button.disabled, "The button '%s' is available to click" % button.text):
		return
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = pressed
		root.push_input(event, true)
		await _ticks(2)


func _choose_prep(hub: Node, index: int) -> void:
	await _click(hub.get_node("%Preparations").get_child(index))


func _launch_from_map(game: Node, hub: Node) -> Node:
	await _click(hub.get_node("%Launch"))
	var session := _slot(game)
	return session if _check(session.has_signal(&"attempt_finished"), "Clicking Launch on the map enters the heist") else null


func _slot(game: Node) -> Node:
	return game.get_node("SceneSlot").get_child(0)


func _result(id: String, heist: PawHeist, success: bool, prep: String = "info", facts: Array = []) -> Dictionary:
	return {
		"attempt_id": id, "heist_id": String(heist.id), "success": success,
		"loot_id": String(heist.loot_id) if success else "", "facts": facts, "prep_id": prep,
	}


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_check(false, "Test preparation cannot write its temporary profile")
		return
	file.store_string(text)
	file.close()


func _check(ok: bool, message: String) -> bool:
	if not ok:
		_failures += 1
		push_error(message)
	return ok
