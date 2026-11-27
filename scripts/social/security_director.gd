class_name PawSecurityDirector
extends RefCounted

signal confiscate(body: AnimalCharacter)
signal station_signaled(witness: AnimalCharacter)

const CHECK_DISTANCE := 1.5
const ESCAPE_DISTANCE := 2.05
const NOTICE_EXIT_GRACE := 3.0

class Observation:
	var id: int
	var kind: StringName
	var body: AnimalCharacter
	var position: Vector3
	var previous: AnimalCharacter
	var old_position: Vector3
	var at: float
	var reporting: bool
	var reporter: StringName

class Memory:
	var observations: Array[Observation] = []
	var seen: Dictionary[int, Observation]
	var suspects: Dictionary[AnimalCharacter, bool]
	var pending: Array[Observation] = []

class Course:
	var motion: PawRouteMotion
	var requested: Vector3
	var retry: float
	var iteration: int


var settings: PawSecurity
var perception: PawPerception
var guard: AnimalCharacter
var target: AnimalCharacter
var last_known_position: Vector3
var check_left: float
var alarm_left: float
var last_report: String = "Brak"
var last_guard_source: String = "Brak"
var dialogue_holds: Dictionary[AnimalCharacter, bool]
var memories: Dictionary[AnimalCharacter, Memory]
var courses: Dictionary[AnimalCharacter, Course]

var _session: Node
var _orders: PawOrderSystem
var _report_point: Marker3D
var _alarm_point: Marker3D
var _release_point: Marker3D
var _detentions: Dictionary[AnimalCharacter, float]
var _intervening: Dictionary[AnimalCharacter, bool]
var _this_tick: Dictionary[AnimalCharacter, bool]
var _delivered_reports: Dictionary[int, bool]
var _carry: Dictionary[AnimalCharacter, Observation]
var _trespass: Dictionary[AnimalCharacter, bool]
var _sequence: int
var _target_event: int
var _target_seen: float
var _search_left: float
var _clearance_left: float
var _time: float
var _checking: bool
var _inspection_point: Marker3D
var _inspection_left: float
var _inspection_travel_time: float


func configure(session: Node, config: PawSecurity, responsibility: AnimalCharacter, actors: Array[AnimalCharacter], markers: Dictionary) -> void:
	_session = session
	_orders = session.orders
	settings = config
	guard = responsibility
	_report_point = markers.get(config.report_marker_id)
	_alarm_point = markers.get(config.alarm_marker_id)
	_release_point = markers.get(config.release_marker_id)
	perception = PawPerception.new(settings, actors)
	for body in actors:
		if body == guard or body.role_id in settings.witness_role_ids:
			memories[body] = Memory.new()


func observe_swap(previous: AnimalCharacter, current: AnimalCharacter, old_point: Vector3, new_point: Vector3) -> void:
	_sequence += 1
	for witness in memories:
		if witness == previous or witness == current or not _on_duty(witness):
			continue
		var saw_previous := perception.sees(witness, old_point)
		var saw_current := perception.sees(witness, new_point)
		if not saw_previous and not saw_current:
			continue
		var observation := _observation(_sequence, &"swap_glimpse", previous if saw_previous else current, old_point if saw_previous else new_point)
		if saw_previous and saw_current:
			observation.kind = &"swap"
			observation.body = current
			observation.position = new_point
			observation.previous = previous
			observation.old_position = old_point
			observation.reporting = true
			_session.record_fact(&"seen_swap")
		_remember(witness, observation)


func observe_item(kind: StringName, body: AnimalCharacter, position: Vector3, body_position: Vector3) -> void:
	var event: Observation
	if kind == &"carry":
		if body.role_id in settings.authorized_carrier_roles:
			return
		event = _carry.get(body)
		if event == null or _time - event.at > 0.45:
			_sequence += 1
			event = _observation(_sequence, kind, body, position)
			_carry[body] = event
		event.at = _time
		event.position = position
	else:
		_carry.erase(body)
		_sequence += 1
		event = _observation(_sequence, kind, body, position)
	for witness in memories:
		if witness == body or not _on_duty(witness) or memories[witness].seen.has(event.id):
			continue
		if perception.sees(witness, body_position) and perception.sees(witness, position):
			var observation := _observation(event.id, kind, body, body_position)
			observation.reporting = true
			_remember(witness, observation)


func update(delta: float) -> void:
	_time += delta
	_this_tick.clear()
	_update_detentions(delta)
	_update_trespass(_session.possession.active_body)
	_update_reports(delta)
	_update_guard(delta)
	for participant in dialogue_holds:
		if not _this_tick.has(participant) and _on_duty(participant):
			_hold(participant)
	for body in _intervening.keys():
		if not _this_tick.has(body):
			_go_off_duty(body)
	_clearance_left = maxf(0.0, _clearance_left - delta)
	if target == null or (settings.independent_alarm_station and not _on_duty(guard)):
		alarm_left = maxf(0.0, alarm_left - delta)


func is_alarm_active() -> bool:
	return alarm_left > 0.0


func can_deliver_at_main(position: Vector3) -> bool:
	if not is_alarm_active():
		return true
	if settings.independent_alarm_station and not _on_duty(guard):
		return false
	if _clearance_left > 0.0:
		return true
	return guard != null and (target != null or not _on_duty(guard)) \
		and guard.global_position.distance_to(position) > settings.exit_clearance_distance


func is_suspected(observer: AnimalCharacter, body: AnimalCharacter) -> bool:
	return memories.has(observer) and memories[observer].suspects.has(body)


func has_security_assignment(actor: AnimalCharacter) -> bool:
	if actor == guard:
		return is_alarm_active() or _inspection_point != null
	return memories.has(actor) and not memories[actor].pending.is_empty()


func inspection_pending() -> bool:
	return _inspection_point != null


func begin_inspection(marker: Marker3D, time: float) -> void:
	if marker != null and not is_alarm_active():
		_inspection_point = marker
		_inspection_left = time
		_inspection_travel_time = 13.0


func request_check(body: AnimalCharacter) -> void:
	_sequence += 1
	var observation := _observation(_sequence, &"check", body, body.global_position)
	_activate_alarm(observation, "rozmowa")


func raise_physical_alarm() -> void:
	alarm_left = maxf(alarm_left, settings.alarm_time)
	_inspection_point = null
	_session.record_fact(&"alarm")


func _observation(id: int, kind: StringName, body: AnimalCharacter, position: Vector3) -> Observation:
	var observation := Observation.new()
	observation.id = id
	observation.kind = kind
	observation.body = body
	observation.position = position
	observation.at = _time
	return observation


func _remember(witness: AnimalCharacter, observation: Observation) -> void:
	var memory := memories[witness]
	memory.seen[observation.id] = observation
	memory.observations.append(observation)
	memory.suspects[observation.body] = true
	if observation.previous != null:
		memory.suspects[observation.previous] = true
	if not observation.reporting:
		return
	if witness == guard:
		var source := "własna obserwacja" if observation.reporter == &"" else "meldunek od %s" % observation.reporter
		_activate_alarm(observation, source)
	elif _report_point != null:
		memory.pending.append(observation)


func _update_reports(delta: float) -> void:
	if _report_point == null or (guard == null and not settings.independent_alarm_station):
		return
	for witness in memories:
		var pending := memories[witness].pending
		if witness == guard or pending.is_empty() or not _on_duty(witness):
			continue
		if witness.global_position.distance_to(_report_point.global_position) > 0.62:
			_drive(witness, _report_point.global_position, delta, "Świadek zgłasza incydent.")
			continue
		if not settings.independent_alarm_station and not _on_duty(guard):
			_hold(witness)
			continue
		var delivered := false
		for observation in pending:
			if _delivered_reports.has(observation.id):
				continue
			_delivered_reports[observation.id] = true
			delivered = true
			last_report = "#%d · %s → %s" % [observation.id, witness.body_id, observation.body.body_id]
			if guard == null:
				continue
			var direct := memories[guard].seen.get(observation.id) as Observation
			if direct == null or not direct.reporting:
				var received := _observation(observation.id, observation.kind, observation.body, observation.position)
				received.previous = observation.previous
				received.old_position = observation.old_position
				received.at = observation.at
				received.reporting = true
				received.reporter = witness.body_id
				_remember(guard, received)
		pending.clear()
		if delivered and settings.independent_alarm_station:
			_hold(witness)
			raise_physical_alarm()
			station_signaled.emit(witness)


func _update_trespass(body: AnimalCharacter) -> void:
	if guard == null or body == null or body == guard or body.detained:
		return
	var map := body.get_world_3d().get_navigation_map()
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return
	for intruder in _trespass.keys():
		if _orders.can_enter(intruder, intruder.global_position):
			_trespass.erase(intruder)
	if not _trespass.has(body) and _on_duty(guard) and not _orders.can_enter(body, body.global_position) \
			and perception.sees(guard, body.global_position):
		_trespass[body] = true
		_sequence += 1
		var observation := _observation(_sequence, &"trespass", body, body.global_position)
		observation.reporting = true
		_remember(guard, observation)


func _activate_alarm(observation: Observation, source: String) -> void:
	if guard == null or observation.body == guard or observation.body.detained:
		return
	if observation.id < _target_event or (target != null and observation.kind == &"carry"):
		return
	if observation.body != target:
		_checking = false
		check_left = 0.0
		_stop_course(guard)
	target = observation.body
	last_known_position = observation.position
	_target_event = observation.id
	_target_seen = observation.at
	_search_left = _search_budget()
	raise_physical_alarm()
	last_guard_source = "#%d · %s" % [observation.id, source]


func _update_guard(delta: float) -> void:
	if guard == null:
		return
	if not _on_duty(guard):
		_search_left -= delta
		if _search_left <= 0.0:
			_drop_target()
		return
	if target != null and not target.detained:
		_pursue(delta)
	elif is_alarm_active() and _alarm_point != null:
		_drop_target()
		_drive(guard, _alarm_point.global_position, delta, "Strażnik reaguje na alarm.")
	elif _inspection_point != null:
		_inspect(delta)
	else:
		_drop_target()


func _pursue(delta: float) -> void:
	var distance := guard.global_position.distance_to(target.global_position)
	var close := distance <= (ESCAPE_DISTANCE if _checking else CHECK_DISTANCE)
	if close and perception.clear_line(guard, target):
		if not _checking:
			_checking = true
			check_left = settings.check_time
			if not target.is_active_player:
				_orders.post_notice("Strażnik rozpoczyna kontrolę.")
		_hold(guard, "Strażnik prowadzi kontrolę.")
		if not target.is_active_player:
			_hold(target, "Strażnik prowadzi kontrolę.")
		check_left -= delta
		if check_left <= 0.0:
			_capture(target)
		return
	_checking = false
	check_left = 0.0
	if perception.sees(guard, target.global_position):
		last_known_position = target.global_position
		_target_seen = _time
		_search_left = _search_budget()
	elif _time > _target_seen + 0.2:
		_search_left -= delta
		if _search_left <= 0.0:
			_drop_target()
			return
	_drive(guard, last_known_position, delta, "Strażnik rusza w pościg.")


func _search_budget() -> float:
	var travel := guard.global_position.distance_to(last_known_position) / maxf(guard.max_speed, 1.0)
	return settings.search_time + travel * 1.35


func _drop_target() -> void:
	if target != null:
		_stop_course(guard)
	target = null
	_checking = false
	check_left = 0.0


func _capture(body: AnimalCharacter) -> void:
	_orders.set_control(body, true)
	confiscate.emit(body)
	_detentions[body] = settings.detention_time
	_drop_target()
	if body.is_active_player:
		_session.fail_attempt()


func _update_detentions(delta: float) -> void:
	for body in _detentions.keys():
		_detentions[body] -= delta
		if _detentions[body] > 0.0:
			continue
		_detentions.erase(body)
		if _release_point != null:
			body.global_position = _release_point.global_position
			body.reset_physics_interpolation()
		_orders.set_control(body, false)
		_clearance_left = NOTICE_EXIT_GRACE


func _inspect(delta: float) -> void:
	if guard.global_position.distance_to(_inspection_point.global_position) <= 0.55:
		_inspection_left -= delta
		_hold(guard, "Strażnik sprawdza dostawę.")
	else:
		_inspection_travel_time -= delta
		_drive(guard, _inspection_point.global_position, delta, "Strażnik sprawdza dostawę.")
	if _inspection_left <= 0.0 or _inspection_travel_time <= 0.0:
		_inspection_point = null


func _drive(body: AnimalCharacter, position: Vector3, delta: float, reason: String) -> void:
	_hold(body, reason)
	var course: Course = courses.get(body)
	if course == null:
		course = Course.new()
		course.motion = PawRouteMotion.new(body, "SecurityNavigationAgent")
		courses[body] = course
	var iteration := NavigationServer3D.map_get_iteration_id(body.get_world_3d().get_navigation_map())
	if course.iteration != iteration:
		_stop_course(body)
		course.iteration = iteration
	course.retry -= delta
	if course.retry <= 0.0 and (course.motion.route == null or position.distance_to(course.requested) > 0.38):
		course.retry = 0.32
		course.requested = position
		var route := _orders.plan_route(body, position)
		if route != null and route.is_legal():
			course.motion.begin(route)
		else:
			course.motion.stop()
	if course.motion.route != null:
		course.motion.step(delta)


func _hold(body: AnimalCharacter, reason: String = "") -> void:
	_this_tick[body] = true
	if not _intervening.has(body):
		_intervening[body] = true
		_orders.set_reaction(body, true, reason)
	body.set_ai_direction(Vector3.ZERO)


func _go_off_duty(body: AnimalCharacter) -> void:
	_intervening.erase(body)
	_stop_course(body)
	_orders.set_reaction(body, false)


func _stop_course(body: AnimalCharacter) -> void:
	var course: Course = courses.get(body)
	if course != null:
		course.motion.stop()
		course.retry = 0.0


func _on_duty(body: AnimalCharacter) -> bool:
	return body != null and not body.is_active_player and not body.detained
