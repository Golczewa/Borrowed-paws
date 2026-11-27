extends SceneTree
## godot --headless --path . --fixed-fps 60 --script res://verification/campaign_flow.gd

const GAME := preload("res://scenes/game.tscn")
const CATALOG := preload("res://content/catalog.tres")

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
		print("PASS campaign migration, interrupted save, alternate unlocks, preparations, replay, restart and hideout")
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
	await process_frame

	var hub = _slot(game)
	_check(hub.name == &"Hideout" and hub.get_node("%Map").get_child_count() == 2, "The production entry opens the initial hideout")
	_check(hub.get_node("%Launch").disabled and hub.get_node("%Diorama").exhibited.is_empty(), "Start requires a preparation and staged exhibits are empty")
	hub.get_node("%Talk").pressed.emit()
	_check("zaginionych listów" in hub.get_node("%NoteBody").text, "The cat gives the opening story clue")
	_choose_prep(hub, 2)
	_check(not hub.get_node("%Launch").disabled, "Selecting a preparation enables the heist")
	hub.get_node("%Launch").pressed.emit()
	await process_frame
	var session = _slot(game)
	_check(session.heist_id == &"night_exhibition" and session.prep_id == &"side", "The hideout hands the selected preparation to the session")
	var abandoned: String = session.attempt_id
	session.restart_requested.emit()
	await process_frame
	session = _slot(game)
	_check(session.attempt_id != abandoned and session.prep_id == &"side" and game.profile.latest_result().is_empty(), "In-heist restart uses a fresh attempt with the same preparation")

	session.record_fact(&"alarm")
	session.fail_attempt()
	await process_frame
	hub = _slot(game)
	_check(hub.get_node("%Launch").text == "Ponów próbę" and "alarmie" in hub.get_node("%NoteBody").text, "Failure returns to the cat with the outcome and a retry")
	_check(not game.profile.latest_result().success and not game.profile.has_fact(&"alarm"), "Failure is recorded without retaining attempt facts as campaign progress")
	_check(hub.get_node("%Diorama").exhibited.is_empty(), "Failure earns no exhibits")

	hub.get_node("%Launch").pressed.emit()
	await process_frame
	session = _slot(game)
	_check(session.prep_id == &"side", "Retry from the result preserves the last preparation")
	var result := _result(session.attempt_id, CATALOG.find_heist(session.heist_id), true, "side",
			["alarm", "confiscated", "recovered", "seen_swap", "exit.side"])
	for fact in result.facts:
		session.record_fact(StringName(fact))
	DirAccess.make_dir_absolute(_path + ".tmp")
	session.complete_attempt()
	session.attempt_finished.emit(result)
	await process_frame
	_check(_slot(game) == session and game.has_node("SaveError") and not game.profile.owns_loot(&"loot.bell"),
		"Save error retains the finished session and keeps committed progress unchanged")
	DirAccess.remove_absolute(_path + ".tmp")
	var retry: Button = game.get_node("SaveError").find_child("RetrySave", true, false)
	retry.pressed.emit()
	await process_frame
	hub = _slot(game)
	_check(hub.get_node("%Map").get_child_count() == 3 and hub.get_node("%Diorama").exhibited.size() == 1, "Retry exposes the sorting office and shows exactly one exhibit")
	_check(game.profile.to_dict().attempts.size() == 2 and game.profile.has_attempt(result.attempt_id), "Repeated completion settles the same attempt once")
	var note: String = hub.get_node("%NoteBody").text
	_check("mimo alarmu" in note and "Odzyskałeś" in note and "bocznym" in note and "Ktoś widział" in note, "Cat comments reflect the actual alarm, recovery, swap and exit")

	_choose_prep(hub, 1)
	hub.get_node("%Launch").pressed.emit()
	await process_frame
	session = _slot(game)
	_check(session.prep_id == &"crate", "Replaying a completed heist allows a different preparation")
	session.complete_attempt()
	await process_frame
	hub = _slot(game)
	_check("bez alarmu" in hub.get_node("%NoteBody").text and hub.get_node("%Diorama").exhibited.size() == 1, "Quiet replay changes the comment without duplicating the exhibit")

	var sorting_button: Button = hub.get_node("%Map").get_child(2)
	sorting_button.pressed.emit()
	_choose_prep(hub, 0)
	hub.get_node("%Launch").pressed.emit()
	await process_frame
	session = _slot(game)
	_check(session.heist_id == &"sorting_office" and session.prep_id == &"info", "The newly unlocked heist is playable with the information preparation")
	session.complete_attempt()
	await process_frame
	hub = _slot(game)
	_check("brata" in hub.get_node("%NoteBody").text and hub.get_node("%Diorama").exhibited.size() == 2, "The ending includes a readable letter and exhibits the seal")

	game.queue_free()
	await process_frame
	game = GAME.instantiate()
	game.campaign_path = _path
	root.add_child(game)
	await process_frame
	hub = _slot(game)
	hub.get_node("%Talk").pressed.emit()
	_check(hub.get_node("%Map").get_child_count() == 3 and hub.get_node("%Diorama").exhibited.size() == 2 and
		"brata" in hub.get_node("%NoteBody").text and game.profile.to_dict().attempts.size() == 4, "Reload restores each exhibit, the ending and a unique committed history")
	game.queue_free()
	await process_frame


func _choose_prep(hub: Node, index: int) -> void:
	var button: Button = hub.get_node("%Preparations").get_child(index)
	button.pressed.emit()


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


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error(message)
