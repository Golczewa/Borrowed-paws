extends SceneTree
## Run with --headless --fixed-fps 60 --script res://verification/heist_social.gd.

var failures := 0
var session: Node
var social: PawSocialSystem
var director: PawSecurityDirector
var orders: PawOrderSystem
var possession: PossessionController
var hero: AnimalCharacter
var worker: AnimalCharacter
var porter: AnimalCharacter
var guard: AnimalCharacter
var replies: Array[StringName] = []


func _initialize() -> void:
	run.call_deferred()


func ticks(count: int) -> void:
	for _index in count:
		await physics_frame


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func place(body: AnimalCharacter, x: float, z: float) -> void:
	place_at(body, Vector3(x, 0.02, z))


func place_at(body: AnimalCharacter, position: Vector3) -> void:
	body.global_position = position
	body.velocity = Vector3.ZERO
	body.reset_physics_interpolation()


func point(marker_id: StringName) -> Vector3:
	return session.markers[marker_id].global_position


func fresh() -> void:
	if is_instance_valid(session):
		session.queue_free()
		await process_frame
	session = (load("res://scenes/heists/heist_session.tscn") as PackedScene).instantiate()
	session.catalog = load("res://content/catalog.tres")
	root.add_child(session)
	await ticks(6)
	social = session.social
	director = social.security
	orders = session.orders
	possession = session.possession
	hero = session.bodies[&"raccoon"]
	worker = session.bodies[&"employee"]
	porter = session.bodies[&"porter"]
	guard = session.bodies[&"guard"]
	replies.clear()
	social.request_resolved.connect(func(_id: StringName, _sender: AnimalCharacter, _recipient: AnimalCharacter, rule: StringName) -> void:
		replies.append(rule))


func switch() -> void:
	Input.action_press(&"switch_character")
	await ticks(2)
	Input.action_release(&"switch_character")
	await ticks(2)


func rounds_setup(worker_x: float) -> void:
	orders.set_control(porter, true)
	orders.set_reaction(guard, true)
	place_at(guard, point(&"threshold"))
	place_at(hero, point(&"cover_left"))
	place(worker, worker_x, -3.85)
	director.perception.headings[guard] = Vector3.RIGHT
	possession._set_active_body(worker)
	await ticks(3)


func tap(action: StringName) -> void:
	Input.action_press(action)
	await ticks(2)
	Input.action_release(action)
	await ticks(2)


func send_action(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	root.push_input(event)
	await ticks(2)


func holder() -> StringName:
	return session.loot.registry.location_of(session.definition.loot_id).owner


func ram_case() -> void:
	var move := &"move_right" if session.camera_rig.global_basis.x.x > 0.0 else &"move_left"
	Input.action_press(move)
	await ticks(2)
	await tap(&"action_primary")
	for _index in 24:
		if "case_smashed" in session.facts:
			break
		await physics_frame
	Input.action_release(move)


func quiet_route() -> void:
	await fresh()
	orders.set_reaction(guard, true)
	orders.set_reaction(porter, true)
	place_at(guard, point(&"threshold"))
	place_at(worker, point(&"delivery") + Vector3.FORWARD * 1.0)
	place_at(porter, worker.global_position + Vector3.LEFT * 1.34)
	place_at(hero, point(&"cat_main") + Vector3.RIGHT * 0.85)
	director.perception.headings[guard] = Vector3.RIGHT
	possession._set_active_body(worker)
	await ticks(4)
	await send_action(&"delegated_talk")
	check(orders.draft_route != null and orders.draft_route.is_legal(), "R should prepare a legal diversion route")
	await switch()
	check(possession.active_body == porter, "E should release the employee toward the guard")
	var delivery: PawMarker = session.markers[&"delivery"]
	for _index in 480:
		await physics_frame
		if replies.has(&"exhibition.inspect.agree"):
			break
	# The upcoming meeting by the pedal also frees the narrow ramp for the guard.
	place_at(worker, point(&"pedal") + Vector3.RIGHT * 1.6)
	for _index in 180:
		await physics_frame
		if guard.global_position.distance_to(delivery.global_position) < 0.6:
			break
	check(replies.has(&"exhibition.inspect.agree") and guard.global_position.distance_to(delivery.global_position) < 0.6,
		"The delegated reply should draw the guard to the delivery marker (%s · %s · at %s · %s)" % [replies, social.last_decision, guard.global_position, session.facts])
	place_at(porter, point(&"pedal"))
	orders.set_reaction(porter, false)
	await ticks(3)
	check(orders.preview_order(porter, point(&"pedal")), "The porter should have a legal order to hold the pedal")
	await switch()
	check(possession.active_body == worker, "Employee should be ready to collect while the guard inspects the delivery")
	place_at(worker, point(&"workshop_pickup"))
	director.perception.headings[guard] = Vector3.LEFT
	await ticks(8)
	check(orders.status_for(porter) == &"waiting", "Released porter should hold the service pedal")
	await tap(&"interact_item")
	check(holder() == worker.body_id and "case_opened_quietly" in session.facts,
		"Employee should take the bell from the pedal-opened case during the diversion")
	place_at(worker, point(&"cover_right") + Vector3.LEFT * 0.25)
	place_at(porter, point(&"cover_left"))
	director.perception.headings[porter] = Vector3.LEFT
	await ticks(3)
	await tap(&"hand_item")
	check(holder() == porter.body_id, "Employee should hand the bell to the porter")
	await switch()
	place_at(porter, hero.global_position + Vector3.RIGHT * 1.52)
	await ticks(3)
	await tap(&"hand_item")
	await switch()
	check(holder() == hero.body_id and possession.active_body == hero, "The porter should pass the loot to the raccoon")
	await tap(&"interact_item")
	check(session.finished and "delivered_main" in session.facts and "alarm" not in session.facts,
		"The exhibition should be deliverable through the quiet diversion (%s · %s · %s)" % [session.facts, director.last_guard_source, director.last_report])


func loud_route() -> void:
	await fresh()
	orders.set_control(worker, true)
	orders.set_reaction(guard, true)
	place_at(guard, point(&"case_ram") + Vector3(-0.7, 0, -1.65))
	place_at(porter, point(&"case_ram"))
	place_at(hero, point(&"cover_left"))
	director.perception.headings[guard] = Vector3(2.45, 0, 1.65).normalized()
	possession._set_active_body(porter)
	await ticks(4)
	await ram_case()
	await ticks(2)
	check("case_smashed" in session.facts and social.is_alarm_active(), "The Workbench charge should break the latch and sound the alarm")
	check(not (session.board.get_node("RamShortcut") as PawNavigationGate).is_open, "The smash should close the shortcut")
	check(director.target == porter and director.is_suspected(guard, porter), "The guard who saw the porter should pursue that body")
	var saw_smash := func(observation: PawSecurityDirector.Observation) -> bool:
		return observation.kind == &"case_break" and observation.body == porter
	check(director.memories[guard].observations.any(saw_smash), "A guard with clear sight of the impact should remember who broke the case")
	place_at(porter, point(&"workshop_pickup"))
	await ticks(3)
	await tap(&"interact_item")
	check(holder() == porter.body_id, "The loud route should allow the porter to take the bell from the broken case")
	var stash_approach := point(&"stash") + Vector3(-0.55, 0, -1.0)
	place_at(porter, stash_approach)
	await ticks(4)
	await tap(&"interact_item")
	check(holder() == &"stash", "The chased host should be able to stash the bell on the public side")
	place_at(porter, point(&"cover_right") + Vector3.LEFT * 0.25)
	await ticks(3)
	check(not director.perception.clear_line(guard, porter) and not director.perception.clear_line(guard, hero),
		"Physical cover should block sight of both bodies")
	var last_seen := director.last_known_position
	await switch()
	check(possession.active_body == hero and director.target == porter,
		"The unseen switch should leave the guard pursuing the porter")
	check(director.last_known_position.distance_to(last_seen) < 0.1 and not director.is_suspected(guard, hero),
		"The guard must retain the porter's last visible position and no knowledge of the new host")
	place_at(hero, stash_approach)
	await ticks(3)
	await tap(&"interact_item")
	check(holder() == hero.body_id, "The raccoon should recover the hidden bell")
	place_at(hero, point(&"cat_main") + Vector3.RIGHT * 0.85)
	await ticks(3)
	await tap(&"interact_item")
	check(session.finished and "delivered_main" in session.facts and "alarm" in session.facts,
		"The raccoon should deliver while the alarm continues away from the exit")


func report_with_possessed_guard() -> void:
	await fresh()
	orders.set_control(porter, true)
	orders.set_reaction(worker, true)
	place_at(guard, point(&"workshop_entry"))
	place_at(worker, point(&"delivery") + Vector3.FORWARD * 0.8)
	place_at(hero, point(&"delivery") + Vector3.LEFT * 1.1 + Vector3.FORWARD * 0.8)
	director.perception.headings[worker] = Vector3.LEFT
	possession._set_active_body(guard)
	await ticks(3)
	social.observe_item_event(&"theft", hero, hero.global_position)
	await ticks(5)
	var memory: PawSecurityDirector.Memory = director.memories[worker]
	check(not social.is_alarm_active() and memory.pending.size() == 1, "A distant witness should keep the sighting in their own memory")
	check(not director.is_suspected(guard, hero), "The guard should not learn of the theft before the report arrives")
	var signals: Array[AnimalCharacter] = []
	director.station_signaled.connect(func(witness: AnimalCharacter) -> void: signals.append(witness))
	for _index in 350:
		await physics_frame
		if not signals.is_empty():
			break
	check(signals == [worker] and worker.global_position.distance_to(point(&"report")) <= 0.7,
		"The employee should walk to the cord and signal once with the guard still possessed (%s · %s)" % [worker.global_position, signals])
	if DisplayServer.get_name() != "headless":
		check(social._alarm_sound != null and social._alarm_sound.playing, "Pulling the cord should play the alarm bell")
	check(social.is_alarm_active() and not social.can_deliver_at_main(point(&"cat_main")),
		"Pulling the cord must stop main collection even while the player keeps the guard possessed away from the exit")
	check(memory.pending.is_empty() and director.is_suspected(worker, hero) and director.is_suspected(guard, hero) \
		and director.target == hero and "employee → raccoon" in director.last_report and "meldunek" in director.last_guard_source,
		"The delivered report must preserve the original witness and identified body")
	await ticks(ceili(director.settings.alarm_time * 60) + 12)
	check(possession.active_body == guard and not social.is_alarm_active(), "An unattended alarm should expire even with the guard still possessed")
	check(social.can_deliver_at_main(point(&"cat_main")) and director.is_suspected(guard, hero) and signals.size() == 1,
		"Expiry should reopen pickup, retain body-specific memory and avoid replaying the report")


func anonymous_display_alarm() -> void:
	await fresh()
	orders.set_control(worker, true)
	orders.set_control(porter, true)
	place_at(guard, point(&"case_ram"))
	possession._set_active_body(guard)
	await ticks(5)
	await ram_case()
	await ticks(2)
	check("case_smashed" in session.facts and social.is_alarm_active(), "A ram by the possessed guard should still sound the case alarm")
	if DisplayServer.get_name() != "headless":
		check(social._alarm_sound != null and social._alarm_sound.playing, "A broken case should play the alarm bell")
	check(director.target == null and director.last_report == "Brak" and director.memories[guard].observations.is_empty(),
		"An unwitnessed smash must not invent a suspect or report")
	check(not social.can_deliver_at_main(point(&"cat_main")), "The anonymous case alarm must still stop the main collection")
	await ticks(ceili(director.settings.alarm_time * 60) + 12)
	check(social.can_deliver_at_main(point(&"cat_main")) and "alarm" in session.facts,
		"Anonymous lockdown should reopen collection after its timer with the attempt's alarm fact intact")


func debug_controls() -> void:
	await fresh()
	var gate := session.board.get_node("RamShortcut") as PawNavigationGate
	var debug_enabled := "--heist-debug" in OS.get_cmdline_user_args()
	check(orders._debug_controls_enabled == debug_enabled, "The exhibition should require explicit debug controls")
	await send_action(&"toggle_gate")
	check(gate.is_open, "Debug bindings must never toggle the exhibition's mechanical shortcut")
	await send_action(&"toggle_control")
	check((guard.detained or worker.detained or porter.detained) == debug_enabled,
		"Only an explicit debug run should allow the control key to detain an actor")


func run() -> void:
	await fresh()
	await rounds_setup(-1.35)
	var request: PawRequest = session.definition.requests[1]
	await send_action(&"request_cycle")
	await send_action(&"talk")
	check(social._personal != null and social._personal.request == request, "Tab and F should start the selected personal request")
	await ticks(90)
	check(replies == [&"exhibition.rounds.clue"] and "story.postal_tip" in session.facts, "Personal request should award the configured clue")
	director.request_check(hero)
	check("story.postal_tip" in session.facts, "Alarm after the response must preserve the clue")

	await fresh()
	orders.set_control(worker, true)
	orders.set_reaction(guard, true)
	place_at(guard, point(&"threshold"))
	place_at(porter, point(&"threshold") + Vector3.LEFT * 1.45)
	director.perception.headings[guard] = Vector3.RIGHT
	possession._set_active_body(porter)
	await ticks(3)
	request = session.definition.requests[1]
	check(social.ask(porter, guard, request), "Porter should be able to ask the same question")
	await ticks(90)
	check(replies == [&"exhibition.rounds.refuse"] and "story.postal_tip" not in session.facts,
		"The less trusted porter should receive the data-defined refusal")

	await fresh()
	await rounds_setup(-4.7)
	request = session.definition.requests[1]
	check(social.preview_request(worker, guard, request), "Employee should preview the shared route to a conversation")
	possession._set_active_body(hero)
	for _index in 430:
		await physics_frame
		if not replies.is_empty() or orders.status_for(worker) == &"interrupted":
			break
	check(replies == [&"exhibition.rounds.clue"], "Delegated request should produce the same reply (%s)" % orders.reason_for(worker))

	await fresh()
	await rounds_setup(-1.35)
	request = session.definition.requests[1]
	director.request_check(hero)
	check(not social.ask(worker, guard, request), "Guard should refuse to start talking during a prior alarm")
	check(replies.is_empty(), "Prior alarm must prevent effects")

	await fresh()
	await rounds_setup(-1.35)
	request = session.definition.requests[1]
	check(social.preview_request(worker, guard, request), "Nearby employee should be able to draft a conversation")
	possession._set_active_body(hero)
	await ticks(15)
	director.request_check(hero)
	await ticks(110)
	check(replies.is_empty() and "story.postal_tip" not in session.facts, "Alarm during conversation must prevent effects")
	check("wezwany na obchód" in social.last_decision, "Interruption must report the guard's new assignment")
	check(social._reservations.is_empty(), "Interrupted dialogue must release both participants")

	await fresh()
	orders.set_control(worker, true)
	orders.set_reaction(guard, true)
	orders.set_reaction(porter, true)
	var cover := (session.board.get_node("Joinery/Cover") as Node3D).global_position
	place(guard, cover.x - 1.4, cover.z - 1.8)
	place(porter, cover.x - 3.4, cover.z + 0.85)
	place_at(hero, point(&"cover_left"))
	director.perception.headings[guard] = Vector3(-0.33, 0, 1).normalized()
	await ticks(3)
	director.observe_swap(porter, hero, porter.global_position, hero.global_position)
	check(director.is_suspected(guard, porter) and not director.is_suspected(guard, hero), "Guard should remember only the visible end of an obscured swap")
	check(not director.is_alarm_active() and "seen_swap" not in session.facts, "A glimpse must not create a linked pursuit")

	await fresh()
	orders.set_control(worker, true)
	orders.set_reaction(guard, true)
	orders.set_reaction(porter, true)
	var public_lane := point(&"delivery") + Vector3.BACK * 1.75
	place_at(guard, public_lane + Vector3.RIGHT * 0.65)
	place_at(porter, public_lane + Vector3.LEFT * 1.85)
	place_at(hero, public_lane + Vector3.LEFT * 3.4)
	director.perception.headings[guard] = Vector3.LEFT
	await ticks(3)
	await switch()
	check(possession.active_body == porter and director.target == porter, "Visible possession should shift the guard's pursuit to the new body")
	check("seen_swap" in session.facts and "alarm" in session.facts, "Visible possession should record and announce the alarm")
	place(guard, cover.x + 0.25, cover.z - 1.95)
	place_at(porter, point(&"cover_right") + Vector3.LEFT * 0.25)
	place_at(hero, point(&"cover_left"))
	director.perception.headings[guard] = Vector3.BACK
	var last_seen := director.last_known_position
	await ticks(3)
	await switch()
	check(possession.active_body == hero and director.target == porter, "A swap behind cover must leave the guard pursuing the previous host")
	check(director.last_known_position.distance_to(last_seen) < 0.1, "Guard must retain the last visible position behind cover")

	await fresh()
	orders.set_control(worker, true)
	place_at(guard, point(&"delivery"))
	place_at(porter, point(&"delivery") + Vector3.RIGHT * 1.3)
	place_at(hero, point(&"cover_left"))
	director.perception.headings[guard] = Vector3.RIGHT
	var seized: Array[AnimalCharacter] = []
	social.confiscate.connect(func(body: AnimalCharacter) -> void: seized.append(body))
	director.request_check(porter)
	await ticks(110)
	check(porter.detained and not session.finished and seized == [porter], "Formal control of an inactive host must confiscate once and keep the attempt running")
	await ticks(410)
	check(not porter.detained and seized.size() == 1, "An inactive host must return after a timed detention")

	await fresh()
	orders.set_control(worker, true)
	orders.set_control(porter, true)
	place_at(guard, point(&"workshop_entry"))
	place_at(hero, point(&"workshop_entry") + Vector3.RIGHT * 1.28)
	director.perception.headings[guard] = Vector3.RIGHT
	await ticks(3)
	check(social.is_alarm_active() and director.target == hero, "Visible unauthorized entry should trigger a security check")
	check(director.check_left > 0.0 and not session.finished, "Active host should get a warning window")
	place_at(hero, point(&"cover_left"))
	await ticks(120)
	check(not hero.detained and not session.finished, "Moving out of sight during the warning window must avoid capture")
	place_at(guard, point(&"workshop_entry") + Vector3.RIGHT * 0.8)
	place_at(hero, guard.global_position + Vector3.RIGHT * 1.25)
	director.request_check(hero)
	await ticks(ceili(director.settings.check_time * 60) + 55)
	check(hero.detained and session.finished, "Staying through control must end the attempt (detained %s · ended %s · check %.2f · distance %.2f)" % [
		hero.detained, session.finished, director.check_left, hero.global_position.distance_to(guard.global_position),
	])
	await debug_controls()
	await report_with_possessed_guard()
	await anonymous_display_alarm()
	await quiet_route()
	await loud_route()
	session.queue_free()
	await process_frame

	if failures == 0:
		print("PASS dialogue parity and interruptions, visibility, reports, capture and escape, quiet and loud exhibition deliveries")
	quit(0 if failures == 0 else 1)
