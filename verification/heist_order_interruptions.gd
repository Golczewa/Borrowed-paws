extends SceneTree
## Run with --headless --fixed-fps 60 --script res://verification/heist_order_interruptions.gd -- --heist.
## heist_orders.gd covers input to possession; this test selects bodies directly to isolate physical order interruptions.

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func ticks(count: int) -> void:
	for index in count:
		await physics_frame

func run() -> void:
	if change_scene_to_file("res://scenes/game.tscn") != OK:
		quit(1)
		return
	await scene_changed
	await ticks(10)
	var session = current_scene.get_node("SceneSlot").get_child(0)
	if session.get("bodies") == null or session.bodies.size() != 4:
		push_error("Expected four exhibition actors. Pass -- --heist.")
		quit(1)
		return
	var orders: PawOrderSystem = session.orders
	session.social.set_physics_process(false)
	var possession: PossessionController = session.possession
	var worker: AnimalCharacter = session.bodies[&"employee"]
	var guard: AnimalCharacter = session.bodies[&"guard"]
	var porter: AnimalCharacter = session.bodies[&"porter"]
	var hero: AnimalCharacter = session.bodies[&"raccoon"]
	var gate := session.board.get_node("Gate") as PawNavigationGate
	var staff_target := Vector3(6, 0, 0)
	orders.set_control(guard, true)
	possession._set_active_body(worker)
	check(orders.preview_order(worker, staff_target), "Worker should have access through the open gate")
	possession._set_active_body(hero)
	gate.set_open(false)
	await ticks(12)
	check(orders.status_for(worker) == &"interrupted", "A gate closure should interrupt the old order")
	gate.set_open(true)
	await ticks(65)
	check(orders.status_for(worker) == &"idle", "Gate reopening should return the worker to their routine")
	check(worker.global_position.x < 2.7, "Gate reopening should not send the worker to the discarded destination")

	orders.set_control(porter, true)
	porter.global_position = Vector3(2, 0, 0)
	await ticks(5)
	possession._set_active_body(worker)
	check(orders.preview_order(worker, staff_target), "Preview should route before encountering body obstruction")
	possession._set_active_body(hero)
	await ticks(230)
	check(orders.status_for(worker) == &"interrupted", "Worker should stop for a blocked passage")
	check(orders.reason_for(worker) == "Brak postępu na trasie.", "Passage should report no progress")
	var paused_at := worker.global_position
	await ticks(15)
	check(worker.global_position.distance_to(paused_at) < 0.12, "Worker should hold at the obstruction")
	porter.global_position = Vector3(-8, 0, -2)
	await ticks(65)
	check(orders.status_for(worker) == &"idle", "Worker should return to routine when the obstruction leaves")
	check(worker.global_position.x < 2.7, "Worker should never resume the discarded destination")

	orders.set_control(porter, false)
	possession._set_active_body(worker)
	check(orders.preview_order(worker, Vector3(-1, 0, 3.6)), "Worker should be able to prepare a new order")
	possession._set_active_body(porter)
	check(orders.preview_order(porter, Vector3(-8, 0, -4.2)), "Porter should be able to prepare a new order")
	possession._set_active_body(hero)
	await ticks(100)
	check(orders.status_for(worker) == &"waiting" and orders.status_for(porter) == &"waiting", "Two NPCs should finish independent orders")
	var cancel := InputEventAction.new()
	cancel.action = &"order_cancel"
	cancel.pressed = true
	root.push_input(cancel)
	await ticks(3)
	check(orders.status_for(worker) == &"waiting" and orders.status_for(porter) == &"idle", "Q should cancel only the latest order")
	possession._set_active_body(worker)
	check(orders.status_for(worker) == &"idle", "Taking over the waiting worker should cancel their order")
	possession._set_active_body(hero)
	await ticks(75)
	check(orders.status_for(worker) == &"idle", "Leaving a repossessed body cannot resume its old order")
	if failures == 0:
		print("PASS gate reopening, blocked passage, routine recovery, independent orders, Q and repossession")
	quit(0 if failures == 0 else 1)
