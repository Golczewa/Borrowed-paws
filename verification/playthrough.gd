extends SceneTree
## Exercises the live map, guard possession, loot handoff and delivery with player inputs.
## No actor is teleported and the production save is never touched.
var game
var session
var error_message := ""
var keys := [&"move_left", &"move_right", &"move_up", &"move_down"]

func _initialize() -> void:
	run.call_deferred()

func frames(count: int) -> void:
	for i in count:
		await physics_frame

func tap(action: StringName) -> void:
	Input.action_press(action)
	await frames(1)
	Input.action_release(action)
	await frames(2)

func stop_walking() -> void:
	for action in keys:
		Input.action_release(action)

func steer(direction: Vector3) -> void:
	var basis := root.get_camera_3d().global_basis
	var right := basis.x.slide(Vector3.UP).normalized()
	var front := -basis.z.slide(Vector3.UP).normalized()
	var strengths := [-direction.dot(right), direction.dot(right), direction.dot(front), -direction.dot(front)]
	for i in keys.size():
		if strengths[i] > 0.04:
			Input.action_press(keys[i], strengths[i])
		else:
			Input.action_release(keys[i])

func approach(target: Node3D, reach: float, offset := Vector3.ZERO) -> bool:
	var waypoints := PackedVector3Array()
	var planned_goal := Vector3.INF
	var waypoint := 1
	for tick in 1500:
		if not is_instance_valid(session) or session.finished:
			error_message = "Attempt ended while walking"
			return false
		var actor: AnimalCharacter = session.possession.active_body
		var start := actor.global_position
		var goal := target.global_position + offset
		var direct := goal - start
		direct.y = 0.0
		if direct.length() <= reach:
			stop_walking()
			return true
		if planned_goal == Vector3.INF or (goal.distance_to(planned_goal) > 1.4 and tick % 36 == 0):
			waypoints = NavigationServer3D.map_get_path(actor.get_world_3d().navigation_map, start, goal, true, 3)
			planned_goal = goal
			waypoint = 1
		var direction := direct.normalized()
		while waypoint < waypoints.size() - 1:
			var segment := waypoints[waypoint] - start
			segment.y = 0.0
			if segment.length() > 0.30:
				direction = segment.normalized()
				break
			waypoint += 1
		steer(direction)
		await physics_frame
	error_message = "Path blocked: %s -> %s" % [session.possession.active_body.global_position, target.global_position]
	stop_walking()
	return false

func take_over(body: AnimalCharacter) -> bool:
	if not await approach(body, 1.9):
		return false
	await frames(2)
	if session.possession._switch_target != body and not await approach(body, 1.12):
		return false
	await frames(2)
	await tap(&"switch_character")
	if session.possession.active_body != body:
		error_message = "E selected %s instead of %s" % [session.possession.active_body_id, body.body_id]
		return false
	return true

func approach_marker(id: StringName, reach: float = 0.23) -> bool:
	return await approach(session.markers[id], reach)

func ring_location():
	return session.loot.registry.location_of(session.definition.loot_id)

func order_pedal() -> bool:
	var screen := root.get_camera_3d().unproject_position(session.markers[&"pedal"].global_position)
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_RIGHT
		click.position = screen
		click.global_position = screen
		click.pressed = pressed
		root.push_input(click, true)
		await frames(2)
	var route: PawRoutePlanner.Route = session.orders.draft_route
	if route == null or not route.is_legal():
		error_message = "PPM did not prepare a route to the service pedal"
		return false
	return true

func watch_opening_round() -> bool:
	var fixture: PawDisplayCase = session.board.get_node("DisplayCase")
	var guard: AnimalCharacter = session.bodies[&"guard"]
	if not fixture.is_open:
		error_message = "Porter's first delivery should demonstrate the open exhibit"
		return false
	var stops := [&"watch", &"archive", &"watch"]
	var visited := 0
	var demo_finished := false
	for tick in 1600:
		await physics_frame
		if not fixture.is_open:
			demo_finished = true
		elif demo_finished:
			error_message = "Background routine reopened the case without an order"
			return false
		if guard.global_position.distance_to(session.markers[stops[visited]].global_position) < 0.45:
			visited += 1
			if visited == stops.size():
				if not demo_finished:
					error_message = "The case stayed open for the whole patrol"
					return false
				print("Porter left the pedal. Guard completed the public/workshop patrol.")
				return true
	error_message = "Opening round stalled at %s (guard at %s)" % [stops[visited], guard.global_position]
	return false

func try_guard_alone() -> bool:
	var guard: AnimalCharacter = session.bodies[&"guard"]
	if not await take_over(guard) or not await approach_marker(&"workshop_pickup"):
		return false
	var original = ring_location()
	await tap(&"interact_item")
	if ring_location() != original or not session.loot._notice.contains("zamknięta"):
		error_message = "Guard at the correct pickup face expected locked case, got: %s" % session.loot._notice
		return false
	print("Guard alone: E reached the guard, X reached the locked case, bell stayed inside.")
	return true

func work_pedal_and_collect() -> bool:
	var porter: AnimalCharacter = session.bodies[&"porter"]
	var guard: AnimalCharacter = session.bodies[&"guard"]
	# Leave the raccoon clear of the porter's path back to the pedal.
	if not await approach(session.markers[&"pedal"], 0.18, Vector3(1.55, 0, 0.75)):
		return false
	if not await take_over(porter) or not await order_pedal() or not await take_over(guard):
		return false
	if not await approach_marker(&"workshop_pickup"):
		return false
	if session.orders.status_for(porter) != &"waiting":
		error_message = "Porter left pedal: %s (%s)" % [session.orders.status_for(porter), session.orders.reason_for(porter)]
		return false
	await tap(&"interact_item")
	if ring_location().owner != guard.body_id or not session.facts.has("case_opened_quietly"):
		error_message = "Guard and porter failed pickup: %s" % session.loot._notice
		return false
	print("Porter held pedal on PPM after E; guard collected bell through the service face.")
	return true

func ram_and_collect() -> bool:
	var guard: AnimalCharacter = session.bodies[&"guard"]
	var fixture: PawDisplayCase = session.board.get_node("DisplayCase")
	if not await take_over(guard) or not await approach_marker(&"case_ram"):
		return false
	steer(fixture.global_basis.z.normalized())
	await frames(18)
	await tap(&"action_primary")
	stop_walking()
	if not fixture.is_broken or fixture.return_gate.is_open or not session.social.is_alarm_active():
		error_message = "Guard charge did not break the latch, drop the grille and sound the alarm"
		return false
	if not await approach_marker(&"workshop_pickup"):
		return false
	await tap(&"interact_item")
	if ring_location().owner != guard.body_id:
		error_message = "Guard could not collect after breaking the latch: %s" % session.loot._notice
		return false
	if not await approach_marker(&"shortcut_workshop") or not await approach_marker(&"threshold"):
		return false
	if not await approach_marker(&"ramp_public"):
		return false
	print("Guard broke latch on LPM, alarm rang and the return route went around the closed grille.")
	return true

func click_button(button: Button) -> void:
	button.grab_focus()
	# The map scrolls its focused entry into view on small windows.
	await frames(2)
	var point := button.get_global_rect().get_center()
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.global_position = point
		click.pressed = pressed
		root.push_input(click, true)
		await frames(2)

func walk_to_map(hub: Node) -> bool:
	var raccoon: AnimalCharacter = hub.get_node("%Diorama/Raccoon")
	var station: Marker3D = hub.get_node("%Diorama/Stations/Map")
	for tick in 240:
		var direction := (station.global_position - raccoon.global_position).slide(Vector3.UP)
		if direction.length() < 1.2:
			stop_walking()
			await tap(&"interact_item")
			if hub.get_node("%MapPanel").visible:
				return true
			break
		steer(direction.normalized())
		await physics_frame
	stop_walking()
	error_message = "Could not walk to and open the hideout map"
	return false

func play(heist: StringName, prep: StringName) -> bool:
	var slot := game.get_node("SceneSlot") as Node
	var hub = slot.get_child(0)
	if not await walk_to_map(hub):
		return false
	await click_button(hub._heist_buttons[heist])
	await click_button(hub._prep_buttons[prep])
	await click_button(hub.get_node("%Launch"))
	await frames(6)
	session = slot.get_child(0)
	if session.get("heist_id") != heist:
		error_message = "Map did not open %s" % heist
		return false
	if heist == &"night_exhibition":
		if not await watch_opening_round():
			return false
		session.restart_requested.emit()
		await frames(8)
		session = slot.get_child(0)
		if not await try_guard_alone():
			return false
		session.restart_requested.emit()
		await frames(8)
		session = slot.get_child(0)
		if "--smash" in OS.get_cmdline_user_args():
			if not await ram_and_collect():
				return false
		elif not await work_pedal_and_collect():
			return false
	else:
		var guard: AnimalCharacter = session.bodies[session.definition.guard_id]
		if not await take_over(guard) or not await approach_marker(&"pedestal", 1.55):
			return false
		await tap(&"interact_item")
		if ring_location().owner != guard.body_id:
			error_message = "X did not collect %s" % heist
			return false
	var hero: AnimalCharacter = session.bodies[session.definition.starting_body]
	if not await approach(hero, 1.45):
		return false
	await tap(&"hand_item")
	await tap(&"switch_character")
	if session.possession.active_body != hero or ring_location().owner != hero.body_id:
		error_message = "Handoff did not reach raccoon in %s: %s" % [heist, session.loot._notice]
		return false
	if not await approach_marker(session.loot.cat_marker_id, 1.45):
		return false
	await tap(&"interact_item")
	await frames(4)
	if not game.profile.completed(heist):
		error_message = "Delivery failed: %s" % (session.loot._notice if is_instance_valid(session) else "attempt ended")
		return false
	return true

func run() -> void:
	game = load("res://scenes/game.tscn").instantiate()
	game.campaign_path = "res://.godot/playthrough_%s.json" % Crypto.new().generate_random_bytes(8).hex_encode()
	root.add_child(game)
	await frames(5)
	var path := [&"night_exhibition", &"sorting_office", &"depot"]
	if "--depot-first" in OS.get_cmdline_user_args():
		path = [&"depot", &"sorting_office", &"night_exhibition"]
	if "--exhibition-only" in OS.get_cmdline_user_args():
		path = [&"night_exhibition"]
	for id in path:
		if not await play(id, &"info" if id == &"night_exhibition" else &"side"):
			push_error("FAILED %s: %s" % [id, error_message])
			quit(1)
			return
		print("Delivered via player input: ", id)
	if path.size() == 1:
		quit()
		return
	var ok: bool = game.profile.has_fact(&"story.returned_letters")
	print("Returned letters unlocked: ", ok)
	quit(0 if ok else 1)
