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
	body.global_position = Vector3(x, 0.02, z)
	body.velocity = Vector3.ZERO
	body.reset_physics_interpolation()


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


func rounds_setup(worker_x: float, worker_z: float) -> void:
	orders.set_control(porter, true)
	orders.set_reaction(guard, true)
	place(guard, 5.7, 0.2)
	place(hero, -4.0, -3.5)
	place(worker, worker_x, worker_z)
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


func quiet_route() -> void:
	await fresh()
	orders.set_reaction(guard, true)
	place(guard, 5.5, 0.25)
	place(worker, 0.0, -0.2)
	place(porter, -1.45, -0.2)
	place(hero, -7.8, -3.25)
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
		if replies.has(&"exhibition.inspect.agree") and guard.global_position.distance_to(delivery.global_position) < 0.6:
			break
	check(replies.has(&"exhibition.inspect.agree") and guard.global_position.distance_to(delivery.global_position) < 0.6,
		"The delegated reply should draw the guard to the delivery marker (%s · %s · at %s · %s)" % [replies, social.last_decision, guard.global_position, session.facts])
	place(worker, -0.05, -0.4)
	place(porter, -1.55, -0.4)
	await ticks(3)
	await switch()
	check(possession.active_body == worker, "Employee should be ready to collect while the guard inspects the delivery")
	place(worker, 7.55, -1.3)
	place(porter, 7.55, 0.1)
	await ticks(3)
	await tap(&"interact_item")
	check(holder() == worker.body_id, "Employee should take the bell during the diversion")
	await tap(&"hand_item")
	check(holder() == porter.body_id, "Employee should hand the bell to the porter")
	await switch()
	place(porter, -6.4, -3.25)
	await ticks(3)
	await tap(&"hand_item")
	await switch()
	check(holder() == hero.body_id and possession.active_body == hero, "The porter should pass the loot to the raccoon")
	await tap(&"interact_item")
	check(session.finished and "delivered_main" in session.facts and "alarm" not in session.facts,
		"The exhibition should be deliverable through the quiet diversion (%s · %s · %s)" % [session.facts, director.last_guard_source, director.last_report])


func loud_route() -> void:
	await fresh()
	orders.set_reaction(guard, true)
	place(guard, 5.35, 3.85)
	place(worker, 7.55, -1.3)
	place(porter, 7.55, 0.1)
	place(hero, -5.0, -4.0)
	director.perception.headings[guard] = Vector3.LEFT
	possession._set_active_body(worker)
	await ticks(4)
	await tap(&"interact_item")
	await tap(&"hand_item")
	await switch()
	check(possession.active_body == porter and holder() == porter.body_id, "Staff permissions should permit an employee to supply the porter")
	place(worker, -5.0, -3.0)
	place(porter, 3.35, 3.82)
	await ticks(5)
	check(director.target == porter and social.is_alarm_active(), "The porter should deliberately draw a chase by entering the guard's view")
	place(porter, 0.8, 2.45)
	place(hero, -0.75, 2.45)
	await ticks(4)
	await tap(&"interact_item")
	check(holder() == &"stash", "The chased host should be able to stash the bell beyond the divider")
	await switch()
	check(possession.active_body == hero and director.target == porter,
		"The unseen switch should leave the guard pursuing the porter")
	await tap(&"interact_item")
	check(holder() == hero.body_id, "The raccoon should recover the hidden bell")
	place(hero, -8.0, -2.4)
	await ticks(3)
	await tap(&"interact_item")
	check(session.finished and "delivered_main" in session.facts and "alarm" in session.facts,
		"The raccoon should deliver while the alarm continues away from the exit")


func run() -> void:
	await fresh()
	await rounds_setup(4.25, 0.1)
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
	place(guard, 5.7, 0.2)
	place(porter, 4.24, 0.2)
	director.perception.headings[guard] = Vector3.RIGHT
	possession._set_active_body(porter)
	await ticks(3)
	request = session.definition.requests[1]
	check(social.ask(porter, guard, request), "Porter should be able to ask the same question")
	await ticks(90)
	check(replies == [&"exhibition.rounds.refuse"] and "story.postal_tip" not in session.facts,
		"The less trusted porter should receive the data-defined refusal")

	await fresh()
	await rounds_setup(0.1, 0.25)
	request = session.definition.requests[1]
	check(social.preview_request(worker, guard, request), "Employee should preview the shared route to a conversation")
	possession._set_active_body(hero)
	for _index in 430:
		await physics_frame
		if not replies.is_empty() or orders.status_for(worker) == &"interrupted":
			break
	check(replies == [&"exhibition.rounds.clue"], "Delegated request should produce the same reply (%s)" % orders.reason_for(worker))

	await fresh()
	await rounds_setup(4.25, 0.1)
	request = session.definition.requests[1]
	director.request_check(hero)
	check(not social.ask(worker, guard, request), "Guard should refuse to start talking during a prior alarm")
	check(replies.is_empty(), "Prior alarm must prevent effects")

	await fresh()
	await rounds_setup(4.25, 0.1)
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
	place(guard, 4.9, -2.8)
	place(porter, 3.0, -2.8)
	place(hero, 0.75, -2.8)
	director.perception.headings[guard] = Vector3.LEFT
	await ticks(3)
	director.observe_swap(porter, hero, porter.global_position, hero.global_position)
	check(director.is_suspected(guard, porter) and not director.is_suspected(guard, hero), "Guard should remember only the visible end of an obscured swap")
	check(not director.is_alarm_active() and "seen_swap" not in session.facts, "A glimpse must not create a linked pursuit")

	await fresh()
	orders.set_control(worker, true)
	orders.set_reaction(guard, true)
	place(guard, 5.65, -0.1)
	place(porter, 0.4, 0.15)
	place(hero, -1.1, 0.12)
	director.perception.headings[guard] = Vector3.LEFT
	await ticks(3)
	await switch()
	check(possession.active_body == porter and director.target == porter, "Visible possession should shift the guard's pursuit to the new body")
	check("seen_swap" in session.facts and "alarm" in session.facts, "Visible possession should record and announce the alarm")
	place(guard, 4.9, -2.8)
	place(porter, 0.75, -2.8)
	place(hero, -0.95, -2.85)
	director.perception.headings[guard] = Vector3.LEFT
	var last_seen := director.last_known_position
	await ticks(3)
	await switch()
	check(possession.active_body == hero and director.target == porter, "A swap behind cover must leave the guard pursuing the previous host")
	check(director.last_known_position.distance_to(last_seen) < 0.1, "Guard must retain the last visible position behind cover")

	await fresh()
	orders.set_reaction(guard, true)
	place(guard, 7.0, -3.0)
	place(hero, -3.0, 3.25)
	place(porter, -7.5, 1.25)
	place(worker, -4.0, 3.25)
	director.perception.headings[worker] = Vector3.RIGHT
	director.perception.headings[guard] = Vector3.RIGHT
	await ticks(3)
	social.observe_item_event(&"theft", hero, hero.global_position)
	await ticks(5)
	check(not social.is_alarm_active(), "A witness does not share an incident remotely")
	for _index in 350:
		await physics_frame
		if social.is_alarm_active():
			break
	check(social.is_alarm_active() and "employee" in director.last_report, "Witness should walk to the reporting point and notify security")
	check(director.target == hero and "meldunek" in director.last_guard_source, "Guard should pursue the body named in the delivered report")

	await fresh()
	orders.set_control(worker, true)
	place(guard, 5.75, -1.0)
	place(porter, 7.05, -1.0)
	place(hero, -4.8, -4.3)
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
	place(guard, 5.6, -1.25)
	place(hero, 4.36, -1.05)
	director.perception.headings[guard] = Vector3.LEFT
	await ticks(3)
	check(social.is_alarm_active() and director.target == hero, "Visible unauthorized entry should trigger a security check")
	check(director.check_left > 0.0 and not session.finished, "Active host should get a warning window")
	place(hero, 0.6, -3.0)
	await ticks(120)
	check(not hero.detained and not session.finished, "Moving out of sight during the warning window must avoid capture")
	place(guard, 5.35, 2.0)
	place(hero, 6.72, 2.0)
	director.request_check(hero)
	await ticks(120)
	check(hero.detained and session.finished, "Staying through control must end the attempt (detained %s · ended %s · check %.2f · distance %.2f)" % [
		hero.detained, session.finished, director.check_left, hero.global_position.distance_to(guard.global_position),
	])
	await quiet_route()
	await loud_route()

	if failures == 0:
		print("PASS dialogue parity and interruptions, visibility, reports, capture and escape, quiet and loud exhibition deliveries")
	quit(0 if failures == 0 else 1)
