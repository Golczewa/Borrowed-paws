extends SceneTree
## Run with --headless --fixed-fps 60 --script res://verification/loot_heist.gd -- --heist.

const Registry := preload("res://scripts/items/loot_registry.gd")
const ITEM := &"loot.bell"
const STASH := &"stash"
const EVIDENCE := &"evidence"

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, explanation: String) -> void:
	if not value:
		failures += 1
		push_error(explanation)


func _ticks(count: int) -> void:
	for index in count:
		await physics_frame


func _press(action: StringName) -> void:
	Input.action_press(action)
	await _ticks(2)
	Input.action_release(action)
	await _ticks(2)


func _location(loot: PawLootSystem, place: Registry.Place, owner: StringName = &"") -> bool:
	var current := loot.registry.location_of(ITEM)
	return current != null and current.place == place and current.owner == owner


func _test_registry() -> void:
	var registry := Registry.new()
	var first: StringName = &"first"
	var second: StringName = &"second"
	_check(registry.register_world(first, Transform3D.IDENTITY), "First item can enter the world")
	_check(registry.register_world(second, Transform3D.IDENTITY), "Second item can enter the world")
	_check(not registry.register_world(first, Transform3D.IDENTITY), "One persistent entry per item")
	var expected := registry.location_of(first)
	var carrier := Registry.Location.new(Registry.Place.BODY, &"a")
	_check(registry.transfer(first, expected, carrier), "First pickup succeeds")
	_check(not registry.transfer(first, expected, Registry.Location.new(Registry.Place.BODY, &"b")),
		"Parallel pickup with a stale snapshot fails")
	_check(not registry.transfer(second, registry.location_of(second), carrier),
		"Bodies can only carry one item")
	var stash := Registry.Location.new(Registry.Place.CONTAINER, STASH)
	_check(registry.transfer(first, carrier, stash), "Storage moves the original item")
	_check(not registry.transfer(second, registry.location_of(second), stash), "Occupied storage rejects another item")
	_check(registry.transfer(first, stash, Registry.Location.new(Registry.Place.WORLD)), "Item can return to the world")
	_check(not registry.transfer(first, expected, carrier), "Returning to the world does not revive an old pickup")


func _run() -> void:
	_test_registry()
	var game := (load("res://scenes/game.tscn") as PackedScene).instantiate()
	var save_path := "res://.godot/loot-verification-%s.json" % Time.get_ticks_usec()
	game.campaign_path = save_path
	root.add_child(game)
	current_scene = game
	await _ticks(12)
	var session = game.get_node("SceneSlot").get_child(0)
	if session.get("loot") == null:
		push_error("Expected the exhibition session. Pass -- --heist.")
		quit(1)
		return
	await _main_route(session)
	await _ticks(3)
	_check(game.profile.owns_loot(ITEM), "The production entry point awards the delivered item")
	game._start_heist(&"night_exhibition", &"side")
	await _ticks(12)
	await _side_route(game.get_node("SceneSlot").get_child(0))
	await _ticks(3)
	game._start_heist(&"night_exhibition", &"crate")
	await _ticks(12)
	await _prepared_stash(game.get_node("SceneSlot").get_child(0))
	for path in [save_path, save_path + ".bak", save_path + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if failures == 0:
		print("PASS registry compare and transfer, delegated transport, world persistence, handoff, confiscation, main and side delivery")
	quit(0 if failures == 0 else 1)


func _main_route(session: Node) -> void:
	var loot: PawLootSystem = session.loot
	var hero: AnimalCharacter = session.bodies[&"raccoon"]
	var worker: AnimalCharacter = session.bodies[&"employee"]
	var guard: AnimalCharacter = session.bodies[&"guard"]
	var porter: AnimalCharacter = session.bodies[&"porter"]
	var orders: PawOrderSystem = session.orders
	var control: PossessionController = session.possession
	session.social.set_physics_process(false)
	orders.set_control(guard, true)
	orders.set_control(porter, true)
	_check(not loot.pickup(hero).is_empty(), "Pickup requires proximity")
	control._set_active_body(worker)
	_check(loot.preview_transport(worker, STASH), "Employee can preview both legs to the public stash")
	await _ticks(4)
	_check(_location(loot, Registry.Place.WORLD), "Draft transport waits for possession change")
	control._set_active_body(hero)
	for index in 720:
		await physics_frame
		if orders.status_for(worker) != &"moving":
			break
	_check(_location(loot, Registry.Place.CONTAINER, STASH),
		"Employee carried the exhibit to storage (%s)" % orders.reason_for(worker))
	hero.global_position = session.markers[STASH].global_position + Vector3(0, 0, 1.25)
	await _ticks(3)
	await _press(&"interact_item")
	_check(_location(loot, Registry.Place.BODY, hero.body_id), "X retrieves the item from storage")
	hero.global_position = Vector3(-5, 0.02, 0)
	worker.global_position = Vector3(-5, 0.02, 1.55)
	await _ticks(3)
	await _press(&"drop_item")
	_check(_location(loot, Registry.Place.WORLD), "C places the item on the floor")
	var world := loot.registry.location_of(ITEM)
	await _press(&"switch_character")
	_check(control.active_body == worker, "E switches to the nearby employee")
	await _press(&"switch_character")
	_check(control.active_body == hero, "E switches back to the raccoon")
	_check(loot.registry.location_of(ITEM) == world, "World placement survives both switches")
	await _press(&"interact_item")
	_check(_location(loot, Registry.Place.BODY, hero.body_id), "X can pick up the dropped item")
	await _press(&"hand_item")
	_check(_location(loot, Registry.Place.BODY, worker.body_id), "V passes the item to the adjacent employee")
	control._set_active_body(worker)
	_check(loot.preview_transport(worker, STASH), "A carrier can preview a one-leg transport")
	control._set_active_body(hero)
	await _ticks(6)
	orders.set_control(worker, true)
	await _ticks(45)
	_check(orders.status_for(worker) == &"interrupted" and _location(loot, Registry.Place.BODY, worker.body_id),
		"An interrupted delivery keeps the acquired item with its carrier")
	session.social.confiscate.emit(worker)
	session.social.confiscate.emit(worker)
	_check(_location(loot, Registry.Place.CONTAINER, EVIDENCE), "Formal confiscation stores the item once")
	orders.set_control(worker, false)
	worker.global_position = session.markers[EVIDENCE].global_position + Vector3(0, 0, -1.25)
	control._set_active_body(worker)
	await _ticks(3)
	_check(loot.pickup(worker, EVIDENCE).is_empty(), "An authorized host can recover the evidence")
	var finish_point: Vector3 = session.markers[&"cat_main"].global_position
	worker.global_position = finish_point + Vector3(-0.75, 0, 1.2)
	hero.global_position = finish_point + Vector3(0.75, 0, 1.2)
	await _ticks(3)
	_check(not loot.deliver(worker).is_empty(), "The cat refuses a helper carrying the item")
	_check(loot.give(worker, hero).is_empty(), "The helper passes the recovered item to the raccoon")
	_check(not loot.deliver(hero).is_empty(), "The cat refuses the inactive raccoon")
	var security: PawSecurityDirector = session.social.security
	security.alarm_left = 10.0
	guard.global_position = finish_point + Vector3(1.6, 0, 0)
	control._set_active_body(hero)
	_check(not loot.deliver(hero).is_empty(), "The main pickup is blocked with the guard nearby under alarm")
	guard.global_position = Vector3(4.5, 0.02, 0)
	security.target = worker
	await _ticks(3)
	var outcomes: Array[Dictionary] = []
	session.attempt_finished.connect(func(result: Dictionary) -> void: outcomes.append(result))
	_check(loot.deliver(hero).is_empty(), "The raccoon can use the main exit under alarm while the guard is away")
	_check(not loot.deliver(hero).is_empty() and outcomes.size() == 1, "Repeated delivery cannot award the item twice")
	_check(session.facts.has("recovered") and session.facts.has("delivered_main"), "The outcome preserves recovery and exit facts")


func _side_route(session: Node) -> void:
	var loot: PawLootSystem = session.loot
	var hero: AnimalCharacter = session.bodies[&"raccoon"]
	var worker: AnimalCharacter = session.bodies[&"employee"]
	var control: PossessionController = session.possession
	session.social.set_physics_process(false)
	_check(loot.cat_marker_id == &"cat_side", "Side preparation places the collector at the side marker")
	worker.global_position = session.markers[&"pedestal"].global_position + Vector3(-1.3, 0, 0)
	control._set_active_body(worker)
	await _ticks(3)
	_check(loot.pickup(worker).is_empty(), "Authorized employee can lift the exhibit")
	var point: Vector3 = session.markers[&"cat_side"].global_position
	worker.global_position = point + Vector3(-0.75, 0, -0.75)
	hero.global_position = point + Vector3(0.75, 0, -0.75)
	await _ticks(3)
	_check(loot.give(worker, hero).is_empty(), "The side approach permits a handoff")
	control._set_active_body(hero)
	session.social.security.alarm_left = 10.0
	_check(loot.deliver(hero).is_empty() and session.facts.has("delivered_side"), "The side exit works under alarm")


func _prepared_stash(session: Node) -> void:
	var loot: PawLootSystem = session.loot
	var worker: AnimalCharacter = session.bodies[&"employee"]
	session.social.set_physics_process(false)
	session.possession._set_active_body(worker)
	worker.global_position = session.markers[&"pedestal"].global_position + Vector3(-1.25, 0, 0)
	await _ticks(3)
	_check(loot.pickup(worker).is_empty(), "The exhibit is present with crate preparation")
	var destination: StringName = &"prepared_stash"
	worker.global_position = session.markers[destination].global_position + Vector3(0, 0, 1.25)
	await _ticks(3)
	_check(loot.store(worker, destination).is_empty(), "Crate preparation enables the reserved stash")
	_check(_location(loot, Registry.Place.CONTAINER, destination), "The item stays in the prepared stash")
