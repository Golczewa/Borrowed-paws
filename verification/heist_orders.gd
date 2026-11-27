extends SceneTree
## Run with --headless --fixed-fps 60 --script res://verification/heist_orders.gd -- --heist.
## Exercises the production entry point, live navigation map and character physics.

var failed := false

func _initialize() -> void:
	run.call_deferred()

func ticks(count: int) -> void:
	for index in count:
		await physics_frame

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)

func press_switch() -> void:
	Input.action_press("switch_character")
	await ticks(2)
	Input.action_release("switch_character")
	await ticks(2)

func run() -> void:
	var error := change_scene_to_file("res://scenes/game.tscn")
	if error != OK:
		quit(1)
		return
	await scene_changed
	await ticks(8)
	var session = current_scene.get_node("SceneSlot").get_child(0)
	if session.get("bodies") == null or session.bodies.size() != 4:
		push_error("Expected four exhibition actors. Pass -- --heist.")
		quit(1)
		return
	var control = session.possession
	var orders = session.orders
	var worker: AnimalCharacter = session.bodies[&"employee"]
	var porter: AnimalCharacter = session.bodies[&"porter"]
	var guard: AnimalCharacter = session.bodies[&"guard"]
	var hero: AnimalCharacter = session.bodies[&"raccoon"]
	check(control.active_body == hero, "Expected raccoon on entry")
	check(porter.species_id == guard.species_id and porter.role_id != guard.role_id, "Distinct boar roles")
	var start := worker.global_position
	await ticks(155)
	check(worker.global_position.distance_to(start) > 0.1, "Employee routine should move")
	orders.set_control(porter, true)
	hero.global_position = worker.global_position + Vector3(0, 0, -1.6)
	await ticks(3)
	await press_switch()
	check(control.active_body == worker, "E should possess the nearby employee")
	var gate = session.board.get_node("Gate")
	var target := Vector3(6, 0, 0)
	check(orders.preview_order(worker, target), "Staff should have a legal path through the gate")
	await press_switch()
	check(control.active_body == hero and orders.order_status == &"moving", "Departing worker should start the order")
	gate.set_open(false)
	await ticks(15)
	check(orders.order_status == &"interrupted", "Door closure should interrupt the order")
	gate.set_open(true)
	await ticks(10)
	hero.global_position = worker.global_position + Vector3(0, 0, -1.6)
	await ticks(3)
	await press_switch()
	check(control.active_body == worker and orders.preview_order(worker, target), "Employee can prepare a fresh order")
	await press_switch()
	for index in 480:
		await physics_frame
		if orders.order_status != &"moving":
			break
	check(orders.order_status == &"waiting" and worker.global_position.distance_to(target) < 1.0, "Worker should cross the gate and wait at the target")
	var arrived := worker.global_position
	await ticks(25)
	check(worker.global_position.distance_to(arrived) < 0.15, "Worker should hold position")
	orders.set_control(worker, true)
	await ticks(4)
	check(worker.detained and orders.order_status == &"interrupted", "Guard control should interrupt waiting")
	orders.set_control(worker, false)
	orders.set_control(porter, false)
	hero.global_position = porter.global_position + Vector3(0, 0, -1.6)
	await ticks(3)
	await press_switch()
	check(control.active_body == porter, "Possess the porter")
	check(not orders.preview_order(porter, target), "Porter cannot route through restricted staff zone")
	if not failed:
		print("PASS exhibition entry, cast, routine, possession, access, gate, wait and control")
	quit(1 if failed else 0)
