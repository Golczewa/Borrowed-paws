class_name PawOrderSystem
extends Node3D

signal order_changed(body: AnimalCharacter, status: StringName, reason: String)
signal conversation_choice_selected(choice_id: StringName)

enum OrderBlock { NONE, ROUTE, PROGRESS, CONTROL, REACTION, TASK }

const ORDER_HUD := preload("res://scenes/orders/order_hud.tscn")
const OrderHud := preload("res://scenes/orders/order_hud.gd")
const ROUTINE_REST := 2.2
const CONTROL_TIME := 5.0
const NOTICE_TIME := 3.5
const PREVIEW_STEP := 0.16

class Task:
	var title: String
	var steps: Array
	var effect: Callable
	var validate: Callable
	var progress: Callable
	var delay: float
	var wait_at_end: bool

	func target(index: int) -> Vector3:
		var point: Variant = steps[index]
		return point.call() if point is Callable else point


class ActorState:
	var motion: PawRouteMotion
	var stops: Array[Vector3] = []
	var stop_index: int
	var rest: float = 0.16
	var order_status: StringName = &"idle"
	var order_target: Vector3
	var order_reason: String
	var order_route: PawRoutePlanner.Route
	var order_block: OrderBlock
	var clearance_retry: float
	var control_badge: Label3D
	var reacting: bool
	var task: Task
	var task_step: int
	var arrival_time: float


@export_flags_3d_physics var target_collision_mask: int = 1

var order_body: AnimalCharacter:
	get:
		return null if _focus.is_empty() else _focus.back()
var order_status: StringName:
	get:
		return status_for(order_body)
var order_reason: String:
	get:
		return reason_for(order_body)
var draft_route: PawRoutePlanner.Route

var _possession: PossessionController
var _planner: PawRoutePlanner
var _states: Dictionary[AnimalCharacter, ActorState]
var _names: Dictionary
var _hero_id: StringName
var _focus: Array[AnimalCharacter] = []
var _draft_body: AnimalCharacter
var _draft_task: Task
var _draft_target: Vector3
var _draft_refresh_time: float
var _timed_controls: Dictionary[AnimalCharacter, float]
var _preview: PawRoutePreview
var _hud: OrderHud
var _shown_route: PawRoutePlanner.Route
var _shown_text: PackedStringArray
var _notice: String
var _notice_time: float
var _debug_controls_enabled: bool
var _click_pending: bool
var _click_position: Vector2
var _gate_pending: bool
var _control_pending: bool
var _cancel_pending: bool
var _last_iteration: int
var _gate_iteration: int = -1
var _gate_sync_time: float
var _needs_replan: bool


func configure(
	possession: PossessionController,
	board: Node3D,
	actors: Array[AnimalCharacter],
	routine_specs: Dictionary = {},
	actor_names: Dictionary = {},
	hero_id: StringName = &"raccoon",
	allow_debug_controls: bool = true,
	initial_routine_pauses: Dictionary = {},
) -> void:
	_possession = possession
	_names = actor_names
	_hero_id = hero_id
	_debug_controls_enabled = allow_debug_controls or "--heist-debug" in OS.get_cmdline_user_args()
	_planner = PawRoutePlanner.new(board)
	process_physics_priority = -2
	for actor in actors:
		var state := ActorState.new()
		state.motion = PawRouteMotion.new(actor)
		state.rest = initial_routine_pauses.get(actor.body_id, state.rest)
		for stop: Variant in routine_specs.get(actor.body_id, []):
			if stop is Marker3D:
				state.stops.append(stop.global_position)
			elif stop is Vector3:
				state.stops.append(stop)
		_states[actor] = state
	for gate in _planner.gates:
		gate.state_changed.connect(_on_gate_changed.bind(gate))
	for region in _planner.access_regions:
		region.access_changed.connect(_on_access_changed)
	_possession.body_changed.connect(_on_body_changed)
	_possession.switch_rejected.connect(_on_switch_rejected)
	_hud = ORDER_HUD.instantiate()
	add_child(_hud)
	_hud.set_debug_controls(_debug_controls_enabled)
	_hud.conversation_choice_selected.connect(conversation_choice_selected.emit)
	_preview = PawRoutePreview.new()
	_preview.name = "RoutePreview"
	add_child(_preview)
	_preview.top_level = true
	_preview.global_transform = Transform3D.IDENTITY
	_update_display()


func status_for(body: AnimalCharacter) -> StringName:
	return _states[body].order_status if body != null and _states.has(body) else &"idle"


func reason_for(body: AnimalCharacter) -> String:
	return _states[body].order_reason if body != null and _states.has(body) else ""


func preview_order(body: AnimalCharacter, target: Vector3) -> bool:
	if not _can_draft(body):
		return false
	_draft_body = body
	_draft_task = null
	_draft_target = target
	_refresh_draft()
	return draft_route.is_legal()


func preview_task(
	body: AnimalCharacter,
	title: String,
	steps: Array,
	effect: Callable,
	validate: Callable = Callable(),
	completion_delay: float = 0.0,
	wait_at_end: bool = true,
	progress: Callable = Callable(),
) -> bool:
	if not _can_draft(body) or steps.is_empty() or not effect.is_valid():
		return false
	var task := Task.new()
	task.title = title
	task.steps = steps.duplicate()
	task.effect = effect
	task.validate = validate
	task.progress = progress
	task.delay = completion_delay
	task.wait_at_end = wait_at_end
	_draft_body = body
	_draft_task = task
	_refresh_draft()
	return draft_route.is_legal()


func plan_route(body: AnimalCharacter, target: Vector3) -> PawRoutePlanner.Route:
	return plan_from(body, body.global_position, target)


func plan_from(body: AnimalCharacter, origin: Vector3, target: Vector3) -> PawRoutePlanner.Route:
	return _planner.plan(origin, target, body.role_id)


func can_enter(body: AnimalCharacter, target: Vector3) -> bool:
	return NavigationServer3D.map_get_iteration_id(_planner.map) == 0 or _planner.can_enter(target, body.role_id)


func set_reaction(body: AnimalCharacter, active: bool, reason: String = "") -> void:
	var state: ActorState = _states.get(body)
	if state == null or state.reacting == active:
		return
	state.reacting = active
	if active:
		if _draft_body == body:
			_clear_draft()
		if state.order_status in [&"moving", &"waiting"]:
			_interrupt_order(body, state, OrderBlock.REACTION, reason)
		else:
			state.motion.stop()
	elif state.order_block == OrderBlock.REACTION:
		_clear_order(body, "Powrót do rutyny.")


func post_notice(text: String) -> void:
	_show_notice(text)


func set_social_status(prompt: String, alert: String) -> void:
	if _hud != null and _hud.has_method(&"set_social_status"):
		_hud.set_social_status(prompt, alert)


func set_conversation_caption(speaker: String, line: String, hint: String, choices: Dictionary = {}) -> void:
	if _hud != null:
		_hud.set_conversation_caption(speaker, line, hint, choices)


func is_pointer_on_conversation_choice() -> bool:
	return _hud != null and _hud.is_pointer_on_conversation_choice()


func _can_draft(body: AnimalCharacter) -> bool:
	if body == null or body != _possession.active_body or not _states.has(body):
		return false
	if body.detained:
		_show_notice("Kontrola uniemożliwia wydanie rozkazu.")
		return false
	if body.body_id == _hero_id:
		_show_notice("%s czeka po opuszczeniu ciała." % _body_name(body))
		return false
	return not _states[body].reacting


func _refresh_draft() -> void:
	_draft_refresh_time = PREVIEW_STEP
	var origin := _draft_body.global_position
	if _draft_task == null:
		draft_route = _planner.plan(origin, _draft_target, _draft_body.role_id)
		return
	var combined := PawRoutePlanner.Route.new()
	combined.origin = origin
	for index in _draft_task.steps.size():
		var leg := _planner.plan(origin, _draft_task.target(index), _draft_body.role_id)
		combined.path.append_array(leg.path)
		combined.requested = leg.requested
		combined.destination = leg.destination
		combined.layers = leg.layers
		combined.reason = leg.reason
		if not leg.is_legal():
			break
		origin = leg.destination
	draft_route = combined


func cancel_order() -> void:
	if draft_route != null:
		_clear_draft()
		_show_notice("Szkic rozkazu odwołany.")
	elif order_body != null:
		_clear_order(order_body, "Rozkaz odwołany.")


func set_control(body: AnimalCharacter, detained: bool) -> void:
	if not _states.has(body):
		return
	body.detained = detained
	if detained:
		_on_detained(body, _states[body])
	else:
		_timed_controls.erase(body)
		_on_released(body, _states[body])


func _unhandled_input(event: InputEvent) -> void:
	if _planner == null:
		return
	if event.is_action_pressed(&"order_preview"):
		_click_pending = true
		_click_position = event.position if event is InputEventMouseButton else get_viewport().get_mouse_position()
	elif event.is_action_pressed(&"order_cancel"):
		_cancel_pending = true
	elif _debug_controls_enabled and event.is_action_pressed(&"toggle_gate"):
		_gate_pending = true
	elif _debug_controls_enabled and event.is_action_pressed(&"toggle_control"):
		_control_pending = true
	else:
		return
	get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if _planner == null:
		return
	_notice_time = maxf(0.0, _notice_time - delta)
	_draft_refresh_time -= delta
	_read_actions()
	_update_timed_controls(delta)
	var iteration := NavigationServer3D.map_get_iteration_id(_planner.map)
	if iteration == 0 or _wait_for_gate_sync(iteration, delta):
		for body in _states:
			if not _states[body].reacting:
				body.set_ai_direction(Vector3.ZERO)
		_update_display()
		return

	if iteration != _last_iteration or _needs_replan:
		_last_iteration = iteration
		_needs_replan = false
		_refresh_routes()
	if _click_pending:
		_click_pending = false
		_pick_target(_click_position)
	if draft_route != null and (_draft_body.global_position.distance_to(draft_route.origin) >= PREVIEW_STEP or (_draft_task != null and _draft_refresh_time <= 0.0)):
		_refresh_draft()

	for body in _states:
		var state := _states[body]
		if body.detained:
			_on_detained(body, state)
		elif state.control_badge != null:
			_on_released(body, state)
		if body.is_active_player or body.detained or state.reacting:
			continue
		if state.order_status == &"moving":
			_step_order(body, state, delta)
		elif state.order_status == &"interrupted":
			_check_clearance(body, state, delta)
		elif state.order_status == &"idle":
			_step_routine(body, state, delta)
	_update_display()


func _read_actions() -> void:
	if _cancel_pending:
		_cancel_pending = false
		cancel_order()
	if _gate_pending:
		_gate_pending = false
		_toggle_nearest_gate()
	if _control_pending:
		_control_pending = false
		_toggle_control()


func _pick_target(screen_point: Vector2) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var origin := camera.project_ray_origin(screen_point)
	var end := origin + camera.project_ray_normal(screen_point) * camera.far
	var query := PhysicsRayQueryParameters3D.create(origin, end, target_collision_mask)
	var excluded: Array[RID] = []
	for body in _states:
		excluded.append(body.get_rid())
	query.exclude = excluded
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.normal.y < 0.6:
		_clear_draft()
		_show_notice("Wskaż punkt na podłożu planszy.")
		return
	preview_order(_possession.active_body, hit.position)


func _on_body_changed(previous: AnimalCharacter, current: AnimalCharacter) -> void:
	if current != null and status_for(current) != &"idle":
		_clear_order(current, "Rozkaz anulowany po przejęciu ciała.")
	if _states.has(previous):
		_states[previous].motion.stop()
		_states[previous].rest = 0.4
	if _draft_body != previous or draft_route == null:
		return

	var state := _states[previous]
	var reason := ""
	if _draft_task != null and _gate_iteration < 0:
		_refresh_draft()
		reason = draft_route.reason
	state.task = _draft_task
	state.task_step = 0
	state.arrival_time = 0.0
	state.order_target = _draft_target if state.task == null else state.task.target(0)
	_clear_draft()
	_focus.erase(previous)
	_focus.append(previous)
	if not reason.is_empty():
		_interrupt_order(previous, state, OrderBlock.TASK, reason)
		return
	_set_order_state(previous, state, &"moving", "")
	if _gate_iteration < 0:
		_replan_order(previous, state)


func _on_switch_rejected(reason: StringName) -> void:
	var descriptions := {
		&"no_active_body": "Brak ciała do przejęcia.",
		&"source_detained": "Kontrola blokuje zmianę ciała.",
		&"no_target": "Brak gospodarza w zasięgu.",
		&"target_ineligible": "Tego ciała nie można przejąć.",
		&"target_detained": "Gospodarz jest pod kontrolą.",
		&"obstructed": "Przeszkoda oddziela gospodarzy.",
	}
	_show_notice(descriptions.get(reason, "Nie udało się przejąć ciała."))


func _on_gate_changed(gate: PawNavigationGate) -> void:
	_needs_replan = true
	if not gate.links.is_empty():
		_gate_iteration = NavigationServer3D.map_get_iteration_id(_planner.map)
		_gate_sync_time = 0.0


func _on_access_changed() -> void:
	_needs_replan = true


func _wait_for_gate_sync(iteration: int, delta: float) -> bool:
	if _gate_iteration < 0:
		return false
	_gate_sync_time += delta
	if iteration == _gate_iteration and _gate_sync_time < 0.25:
		return true
	_gate_iteration = -1
	return false


func _refresh_routes() -> void:
	if draft_route != null:
		_refresh_draft()
	for body in _states:
		var state := _states[body]
		if state.reacting:
			continue
		if state.order_status in [&"moving", &"waiting"]:
			_replan_order(body, state)
		elif state.order_status == &"idle" and state.motion.route != null:
			state.motion.stop()


func _replan_order(body: AnimalCharacter, state: ActorState) -> void:
	state.order_route = _planner.plan(body.global_position, state.order_target, body.role_id)
	if not state.order_route.is_legal():
		_interrupt_order(body, state, OrderBlock.ROUTE, state.order_route.reason)
	elif state.order_status == &"moving":
		state.motion.begin(state.order_route)


func _step_order(body: AnimalCharacter, state: ActorState, delta: float) -> void:
	if state.task != null:
		if not _validate_task(body, state):
			return
		var target := state.task.target(state.task_step)
		if target.distance_to(state.order_target) >= PREVIEW_STEP * 2.0:
			state.order_target = target
			state.arrival_time = 0.0
			_replan_order(body, state)
			if state.order_status != &"moving":
				return
	if state.motion.route == null or state.motion.route.layers != _planner.layers_for(body.role_id) or not _planner.can_enter(body.global_position, body.role_id):
		_replan_order(body, state)
		if state.motion.route == null:
			return
	match state.motion.step(delta):
		PawRouteMotion.Step.ARRIVED:
			var arrival := _planner.plan(body.global_position, state.order_target, body.role_id)
			if arrival.is_legal():
				_finish_leg(body, state, delta)
			else:
				state.order_route = arrival
				_interrupt_order(body, state, OrderBlock.ROUTE, arrival.reason)
		PawRouteMotion.Step.BLOCKED:
			_interrupt_order(body, state, OrderBlock.PROGRESS, "Brak postępu na trasie.")


func _validate_task(body: AnimalCharacter, state: ActorState) -> bool:
	if not state.task.validate.is_valid():
		return true
	var reason: String = state.task.validate.call(state.task_step)
	if reason.is_empty():
		return true
	_interrupt_order(body, state, OrderBlock.TASK, reason)
	return false


func _finish_leg(body: AnimalCharacter, state: ActorState, delta: float) -> void:
	var task := state.task
	if task == null:
		_set_order_state(body, state, &"waiting", "")
		return
	if not _validate_task(body, state):
		return
	var final_leg := state.task_step == task.steps.size() - 1
	state.arrival_time += delta
	if final_leg and state.arrival_time < task.delay:
		return
	if task.progress.is_valid() and not task.progress.call(state.task_step, delta):
		return
	if state.task != task or state.order_status != &"moving":
		return
	var reason: String = task.effect.call(state.task_step)
	if state.task != task or state.order_status != &"moving":
		return
	if not reason.is_empty():
		_interrupt_order(body, state, OrderBlock.TASK, reason)
		return
	if final_leg:
		state.task = null
		if task.wait_at_end:
			_set_order_state(body, state, &"waiting", "")
		else:
			_clear_order(body, "")
	else:
		state.task_step += 1
		state.arrival_time = 0.0
		state.order_target = task.target(state.task_step)
		_replan_order(body, state)


func _check_clearance(body: AnimalCharacter, state: ActorState, delta: float) -> void:
	if state.order_block in [OrderBlock.CONTROL, OrderBlock.REACTION]:
		return
	state.clearance_retry -= delta
	if state.clearance_retry > 0.0:
		return
	if state.order_block == OrderBlock.TASK:
		_clear_order(body, "Powrót do rutyny.")
		return
	state.clearance_retry = 0.45
	var route := _planner.plan(body.global_position, state.order_target, body.role_id)
	if not route.is_legal():
		return
	if state.order_block == OrderBlock.PROGRESS:
		var probe := state.motion.last_direction * 0.45
		if not probe.is_zero_approx() and body.test_move(body.global_transform, probe):
			return
	_clear_order(body, "Przejście dostępne. Powrót do rutyny.")


func _step_routine(body: AnimalCharacter, state: ActorState, delta: float) -> void:
	if state.stops.is_empty() or body.body_id == _hero_id:
		return
	state.rest = maxf(0.0, state.rest - delta)
	if state.rest > 0.0:
		return
	if state.motion.route == null:
		var route := _planner.plan(body.global_position, state.stops[state.stop_index], body.role_id)
		if not route.is_legal():
			_advance_routine(state, 0.8)
			return
		state.motion.begin(route)
	var result := state.motion.step(delta)
	if result != PawRouteMotion.Step.MOVING:
		_advance_routine(state, ROUTINE_REST)


func _advance_routine(state: ActorState, rest: float) -> void:
	state.stop_index = (state.stop_index + 1) % state.stops.size()
	state.rest = rest


func _set_order_state(body: AnimalCharacter, state: ActorState, status: StringName, reason: String) -> void:
	state.order_status = status
	state.order_reason = reason
	order_changed.emit(body, status, reason)


func _interrupt_order(body: AnimalCharacter, state: ActorState, block: OrderBlock, reason: String) -> void:
	state.motion.stop()
	state.task = null
	state.order_block = block
	state.clearance_retry = 1.5 if block == OrderBlock.TASK else 0.45
	_set_order_state(body, state, &"interrupted", reason)
	_show_notice("%s · %s" % [_body_name(body), reason])


func _clear_order(body: AnimalCharacter, reason: String) -> void:
	var state := _states[body]
	state.motion.stop()
	state.task = null
	state.order_route = null
	state.order_block = OrderBlock.NONE
	state.rest = 0.4
	_focus.erase(body)
	_set_order_state(body, state, &"idle", reason)
	if not reason.is_empty():
		_show_notice("%s · %s" % [_body_name(body), reason])


func _clear_draft() -> void:
	draft_route = null
	_draft_body = null
	_draft_task = null


func _toggle_nearest_gate() -> void:
	var body: AnimalCharacter = _possession.active_body
	if body == null:
		return
	var selected: PawNavigationGate
	var distance := INF
	for gate in _planner.gates:
		if gate.is_in_group(&"mechanism_gate"):
			continue
		var candidate := body.global_position.distance_squared_to(gate.global_position)
		if candidate < distance:
			selected = gate
			distance = candidate
	if selected != null:
		selected.set_open(not selected.is_open)
		_show_notice("Przejście otwarte (%s)." % selected.display_name if selected.is_open else "Przejście zamknięte (%s)." % selected.display_name)


func _toggle_control() -> void:
	if not _timed_controls.is_empty():
		set_control(_timed_controls.keys()[0], false)
		return
	var target := order_body
	if target == null:
		var active: AnimalCharacter = _possession.active_body
		if active == null:
			return
		var nearest := INF
		for body in _states:
			if body == active:
				continue
			var distance := body.global_position.distance_squared_to(active.global_position)
			if distance < nearest:
				nearest = distance
				target = body
	if target != null:
		set_control(target, true)
		_timed_controls[target] = CONTROL_TIME


func _update_timed_controls(delta: float) -> void:
	for body in _timed_controls.keys():
		_timed_controls[body] -= delta
		if _timed_controls[body] <= 0.0:
			set_control(body, false)


func _on_detained(body: AnimalCharacter, state: ActorState) -> void:
	if state.control_badge != null:
		return
	state.motion.stop()
	var reason := "Kontrola strażnika."
	if state.order_status != &"idle":
		_interrupt_order(body, state, OrderBlock.CONTROL, reason)
	else:
		_show_notice("%s · %s" % [_body_name(body), reason])
	if _draft_body == body:
		_clear_draft()
	var badge := Label3D.new()
	badge.text = "!  Kontrola"
	badge.position = Vector3(0.0, 2.3, 0.0)
	badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge.font_size = 32
	badge.pixel_size = 0.006
	badge.modulate = Color(1.0, 0.64, 0.38)
	badge.outline_size = 10
	body.add_child(badge)
	state.control_badge = badge


func _on_released(body: AnimalCharacter, state: ActorState) -> void:
	if state.control_badge == null:
		return
	state.control_badge.queue_free()
	state.control_badge = null
	if state.order_status == &"interrupted":
		_clear_order(body, "Kontrola zakończona.")
	else:
		_show_notice("%s · Kontrola zakończona." % _body_name(body))


func _body_name(body: AnimalCharacter) -> String:
	return _names.get(body.body_id, String(body.body_id).capitalize())


func _show_notice(text: String) -> void:
	_notice = text
	_notice_time = NOTICE_TIME


func _update_display() -> void:
	var controlled: AnimalCharacter = _possession.active_body
	var focused := order_body
	var selected_route := draft_route
	var title := _body_name(controlled) if controlled != null else "Brak gospodarza"
	var status := "Przejmij mieszkańca, żeby wydać rozkaz." if controlled == null or controlled.body_id == _hero_id else "Wskaż cel rozkazu „Idź i czekaj”."
	if draft_route != null:
		var action := "Idź i czekaj" if _draft_task == null else _draft_task.title
		status = "%s · ruszy po zmianie ciała" % action if draft_route.is_legal() else draft_route.reason
	elif focused != null:
		var state := _states[focused]
		selected_route = state.order_route if state.order_status != &"interrupted" or (state.order_route != null and not state.order_route.is_legal()) else null
		var labels := {&"moving": "idzie do celu", &"waiting": "czeka u celu", &"interrupted": state.order_reason}
		if state.task != null and state.order_status == &"moving":
			labels[&"moving"] = "%s (%d/%d)" % [state.task.title, state.task_step + 1, state.task.steps.size()]
		status = "%s · %s" % [_body_name(focused), labels[state.order_status]]
	if _gate_iteration >= 0:
		status = "Aktualizacja przejść…"
	var notice := _notice if _notice_time > 0.0 else ""
	var display := PackedStringArray([title, status, notice])
	if display != _shown_text:
		_shown_text = display
		_hud.update_display(title, status, notice)
	if selected_route != _shown_route:
		_shown_route = selected_route
		_preview.display(selected_route)
