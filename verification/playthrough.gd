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

func approach(target: Node3D, reach: float) -> bool:
	var waypoints := PackedVector3Array()
	var planned_goal := Vector3.INF
	var waypoint := 1
	for tick in 600:
		if not is_instance_valid(session) or session.finished:
			error_message = "Attempt ended while walking"
			return false
		var actor: AnimalCharacter = session.possession.active_body
		var start := actor.global_position
		var goal := target.global_position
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
		var basis := root.get_camera_3d().global_basis
		var right := Vector3(basis.x.x,0,basis.x.z).normalized()
		var up := Vector3(-basis.z.x,0,-basis.z.z).normalized()
		var strengths := [-direction.dot(right), direction.dot(right), direction.dot(up), -direction.dot(up)]
		for i in keys.size():
			if strengths[i] > 0.04:
				Input.action_press(keys[i], strengths[i])
			else:
				Input.action_release(keys[i])
		await physics_frame
	error_message = "Path blocked: %s -> %s" % [session.possession.active_body.global_position, target.global_position]
	stop_walking()
	return false

func play(heist: StringName, prep: StringName) -> bool:
	var hub = game.get_node("SceneSlot").get_child(0)
	hub.launch_requested.emit(heist, prep)
	await frames(6)
	session = game.get_node("SceneSlot").get_child(0)
	if session.get("heist_id") != heist:
		error_message = "Map did not open %s" % heist
		return false
	var guard: AnimalCharacter = session.bodies[session.definition.guard_id]
	var hero: AnimalCharacter = session.bodies[session.definition.starting_body]
	if not await approach(guard, 1.8):
		return false
	await tap(&"switch_character")
	if session.possession.active_body != guard:
		error_message = "E did not select guard in %s" % heist
		return false
	if not await approach(session.markers[&"pedestal"], 1.55):
		return false
	await tap(&"interact_item")
	if session.loot.registry.location_of(session.definition.loot_id).owner != guard.body_id:
		error_message = "X did not collect %s" % heist
		return false
	if not await approach(hero, 1.55):
		return false
	await tap(&"hand_item")
	await tap(&"switch_character")
	if session.possession.active_body != hero or session.loot.registry.location_of(session.definition.loot_id).owner != hero.body_id:
		error_message = "Handoff did not reach raccoon in %s" % heist
		return false
	if not await approach(session.markers[session.loot.cat_marker_id], 1.45):
		return false
	await tap(&"interact_item")
	await frames(4)
	return game.profile.completed(heist)

func run() -> void:
	game = load("res://scenes/game.tscn").instantiate()
	game.campaign_path = "res://.godot/playthrough_%s.json" % Crypto.new().generate_random_bytes(8).hex_encode()
	root.add_child(game)
	await frames(5)
	var path := [&"night_exhibition", &"sorting_office", &"depot"]
	if "--depot-first" in OS.get_cmdline_user_args():
		path = [&"depot", &"sorting_office", &"night_exhibition"]
	for id in path:
		if not await play(id, &"info" if id == &"night_exhibition" else &"side"):
			push_error("FAILED %s: %s" % [id, error_message])
			quit(1)
			return
		print("Delivered via player input: ", id)
	var ok: bool = game.profile.has_fact(&"story.returned_letters")
	print("Returned letters unlocked: ", ok)
	quit(0 if ok else 1)
