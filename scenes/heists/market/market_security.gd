extends RefCounted
## Rules scoped to one market attempt. Suspicion belongs to a body, not its controller.

signal notice(text: String)
signal arrested(id: StringName)

const LIMIT := 3
const GUARDS := [&"guard", &"deputy", &"hall_guard", &"hall_deputy"]
const GUARD_SIGHT := 5.6
const LOCAL_SIGHT := 4.8
const HALL := &"hall"
const INN := &"inn"
const DEN := &"den"
const ZONE_NAMES := {HALL: "Schody i gabinet", INN: "Zaplecze", DEN: "Piwnica"}

enum Task { REPORT, RETURN, ESCORT, ARREST }

class Duty:
	var task: Task
	var actor: StringName
	var suspect: StringName
	var zone: StringName
	var escorts: Array[StringName] = []
	var route: Array[Vector3] = []
	var origin: Vector3
	var elapsed := 0.0
	var stalled := 0.0
	var distance := INF
	var at_case := false

var _board
var _cast: Dictionary
var _points: Dictionary[StringName, int] = {}
var _entries: Dictionary[StringName, StringName] = {}
var _locks: Dictionary[StringName, Duty] = {}
var _duties: Array[Duty] = []
var _bystanders: Array[Node3D] = []
var _exclude: Array[RID] = []


func setup(board: Node) -> void:
	_board = board
	_cast = board.session.bodies
	for animal: AnimalCharacter in _cast.values():
		_exclude.append(animal.get_rid())
	for npc in board.get_tree().get_nodes_in_group(&"market_bystander"):
		if board.is_ancestor_of(npc) and npc != board.get_node("Cat"):
			_bystanders.append(npc)
	_update_mayor()


func points(id: StringName) -> int:
	return _points.get(id, 0)


func busy(id: StringName) -> bool:
	return _locks.has(id)


func status(id: StringName) -> String:
	if busy(id):
		var duty := _locks[id]
		match duty.task:
			Task.ARREST: return "W klatce" if _body(id).detained else "Aresztowanie"
			Task.ESCORT: return "Eskorta do wyjścia"
			Task.REPORT: return "W drodze po straż"
			Task.RETURN: return "Wraca na miejsce"
	var zone := _forbidden(id)
	if zone != &"":
		return "Strefa zakazana · " + ZONE_NAMES[zone]
	return "Poszukiwany" if points(id) >= LIMIT else ""


func blocked_target() -> AnimalCharacter:
	var source: AnimalCharacter = _board.session.possession.active_body
	var nearest: AnimalCharacter
	var best := INF
	for body in source.swap_area.get_overlapping_bodies():
		if not body is AnimalCharacter or body == source or body.can_be_possessed:
			continue
		var distance := source.global_position.distance_squared_to(body.global_position)
		if distance < best and _board.session.possession._has_clear_path(source, body):
			nearest = body
			best = distance
	return nearest


func tick(delta: float) -> void:
	for duty: Duty in _duties.duplicate():
		_advance(duty, delta)
		if _board.session.finished:
			return
	_update_mayor()
	for id: StringName in _cast:
		if busy(id):
			continue
		# A wanted animal can be recognised even after the player changes bodies.
		if points(id) >= LIMIT and _try_arrest(id):
			continue
		if not _body(id).is_active_player and not _entries.has(id):
			continue
		var zone := _forbidden(id)
		if zone == &"":
			_entries.erase(id)
		else:
			_watch_zone(id, zone)


func _body(id: StringName) -> AnimalCharacter:
	return _cast[id]


func _spot(id: StringName) -> Vector3:
	return _board.session.markers[id].global_position


func _update_mayor() -> void:
	var mayor := _body(&"mayor")
	if not busy(&"mayor"):
		# Borrowing the mayor in his office must not pre-empt his alarm.
		mayor.can_be_possessed = _board.session.possession.active_body_id == &"secretary" or _zone(mayor) != HALL


func _zone(body: AnimalCharacter) -> StringName:
	var here := body.global_position
	var room: Node3D = _board._room_at(here)
	if room == _board.office:
		return HALL
	if room == _board.get_node("Reception"):
		var stair: Vector3 = _board.get_node("Reception/Staircase").to_local(here)
		if absf(stair.x) <= 1.025 and stair.z >= -3.25 and stair.z <= 2.14:
			return HALL
	if room == _board.get_node("Taproom") and room.to_local(here).z > 1.3:
		return INN
	if room == _board.get_node("ThievesDen"):
		return DEN
	return &""


func _forbidden(id: StringName) -> StringName:
	var zone := _zone(_body(id))
	if zone == HALL and id in [&"mayor", &"secretary"]:
		return &""
	if zone in [INN, DEN] and id in [&"innkeeper", &"thief"]:
		return &""
	return zone


func _sees(witness: Node3D, suspect: AnimalCharacter, radius: float, escort: Duty = null) -> bool:
	if witness == suspect:
		return false
	if witness is AnimalCharacter:
		if witness.is_active_player or witness.detained:
			return false
		if busy(witness.body_id) and _locks[witness.body_id] != escort:
			return false
	var offset := suspect.global_position - witness.global_position
	if offset.length_squared() > radius * radius:
		return false
	if witness is AnimalCharacter and _board.state == _board.Event.HAY_FIRE and witness.body_id in [&"guard", &"deputy"]:
		var post: Node3D = _board.get_node("HayStore/GuardSpot" if witness.body_id == &"guard" else "HayStore/DeputySpot")
		if post.global_position.distance_to(witness.global_position) <= 2.0 and offset.length() > 1.25:
			# Once fighting the fire, watch the flames, not the nearby tavern entrance.
			var facing: Vector3 = _board.fire.global_position - witness.global_position
			if facing.normalized().dot(offset.normalized()) < 0.87:
				return false
	# The guests face the public room; the innkeeper watches the hatch
	# and the thief studies the plan. Approaching from behind is safe.
	if witness is AnimalCharacter and offset.length_squared() > 1.35 * 1.35:
		var room: Node3D = _board._room_at(witness.global_position)
		var local_facing := Vector3.ZERO
		if room == _board.get_node("Taproom"):
			if witness.body_id == &"innkeeper":
				local_facing = Vector3.LEFT
			elif witness.body_id in [&"master", &"smith", &"secretary"]:
				local_facing = Vector3.FORWARD
		elif room == _board.get_node("ThievesDen") and witness.body_id == &"thief":
			local_facing = Vector3.BACK
		if local_facing != Vector3.ZERO and (room.global_basis * local_facing).dot(offset.normalized()) <= 0.15:
			return false
	var eye := Vector3.UP * 1.35
	var ray := PhysicsRayQueryParameters3D.create(witness.global_position + eye,
		suspect.global_position + eye, _board.session.possession.obstruction_mask, _exclude)
	ray.hit_from_inside = true
	return witness.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _guard_who_sees(id: StringName, escort: Duty = null) -> StringName:
	var nearest: StringName
	var best := INF
	for guard_id: StringName in GUARDS:
		var guard := _body(guard_id)
		var distance := guard.global_position.distance_squared_to(_body(id).global_position)
		if distance < best and _sees(guard, _body(id), GUARD_SIGHT, escort):
			best = distance
			nearest = guard_id
	return nearest


func _add_points(id: StringName, amount: int) -> void:
	var total := mini(LIMIT, points(id) + amount)
	if total > points(id):
		_points[id] = total
		notice.emit("%s · Podejrzenie %d/%d" % [_board.roles[id], total, LIMIT])


## Call once at the instant of an illegal action, never once per witness.
func offence(id: StringName, amount: int) -> bool:
	var suspect := _body(id)
	for witness: AnimalCharacter in _cast.values():
		var radius := GUARD_SIGHT if witness.body_id in GUARDS else LOCAL_SIGHT
		if witness.body_id != &"raccoon" and _sees(witness, suspect, radius):
			_add_points(id, amount)
			_try_arrest(id)
			return true
	for witness in _bystanders:
		if _sees(witness, suspect, LOCAL_SIGHT):
			_add_points(id, amount)
			return true
	return false


func _watch_zone(id: StringName, zone: StringName) -> void:
	var suspect := _body(id)
	var escort: StringName
	var reporter: StringName
	if zone == HALL:
		escort = _guard_who_sees(id)
		if escort == &"" and _entries.get(id) != zone:
			for civilian: AnimalCharacter in _cast.values():
				if civilian.body_id not in GUARDS and civilian.body_id != &"raccoon" and _sees(civilian, suspect, 5.8):
					reporter = civilian.body_id
					break
	else:
		var local_id: StringName = &"innkeeper" if zone == INN else &"thief"
		if _sees(_body(local_id), suspect, LOCAL_SIGHT):
			escort = local_id
	if escort == &"" and reporter == &"":
		return
	if _entries.get(id) != zone:
		_entries[id] = zone
		_add_points(id, 1)
	if _try_arrest(id):
		return
	if escort != &"":
		_start_escort(id, zone, escort)
	elif reporter != &"":
		_start_report(id, zone, reporter)


func _assign(id: StringName, task: Task) -> Duty:
	var duty := Duty.new()
	duty.actor = id
	duty.task = task
	duty.origin = _body(id).global_position
	_duties.append(duty)
	_lock(duty, id)
	return duty


func _lock(duty: Duty, id: StringName) -> void:
	_locks[id] = duty
	_body(id).can_be_possessed = false
	_body(id).set_ai_direction(Vector3.ZERO)


func _release(id: StringName) -> void:
	_locks.erase(id)
	_body(id).set_ai_direction(Vector3.ZERO)
	_body(id).can_be_possessed = true


func _finish(duty: Duty) -> void:
	_duties.erase(duty)
	_release(duty.actor)
	_body(duty.actor).is_escorted = false
	_return_escorts(duty)


func _return_escorts(duty: Duty) -> void:
	for id in duty.escorts:
		_release(id)
		# The market patrol's return belongs to the event timer.
		if id in [&"guard", &"deputy"]:
			continue
		var back := _assign(id, Task.RETURN)
		if id in [&"hall_guard", &"hall_deputy"] and _board._room_at(back.origin) == null:
			back.route.append(_spot(&"hall_door"))
			back.route.append(_spot(&"hall_exit"))
		if id == &"innkeeper":
			back.route.append(Vector3(back.origin.x, 0.04, _spot(id).z))
		back.route.append(_spot(id))
	duty.escorts.clear()


func _downstairs(duty: Duty) -> void:
	var position := _body(duty.actor).global_position
	if _board._room_at(position) == _board.office:
		duty.route.append(_spot(&"office_entry") + Vector3(0, 0, -2.6))
		duty.route.append(_spot(&"office_entry"))
		duty.route.append(_spot(&"office_exit"))
	duty.route.append(_spot(&"stairs"))


func _start_report(id: StringName, zone: StringName, witness: StringName) -> void:
	var nearest := _nearest_responder(_body(witness), id)
	if nearest == &"":
		return
	var duty := _assign(witness, Task.REPORT)
	duty.zone = zone
	duty.suspect = id
	if _zone(_body(witness)) == HALL:
		_downstairs(duty)
	duty.route.append(_body(nearest).global_position)
	notice.emit("%s biegnie po straż!" % _board.roles[witness])


func _start_escort(id: StringName, zone: StringName, escort: StringName) -> void:
	var duty := _assign(id, Task.ESCORT)
	duty.zone = zone
	duty.escorts.append(escort)
	_lock(duty, escort)
	_body(id).is_escorted = true
	match zone:
		HALL:
			_downstairs(duty)
			duty.route.append(_spot(&"hall_exit"))
		DEN:
			duty.route.append(_spot(&"den_exit"))
		INN:
			var here := duty.origin
			var left := _spot(&"back_exit")
			var right := _spot(&"back_exit_right")
			var destination := left if here.distance_to(left) <= here.distance_to(right) else right
			duty.route.append(Vector3(destination.x, destination.y, here.z))
			duty.route.append(destination)
	notice.emit("%s wyprowadza cię ze strefy. Podejrzenie %d/%d." % [_board.roles[escort], points(id), LIMIT])


func _try_arrest(id: StringName) -> bool:
	if points(id) < LIMIT:
		return false
	var current: Duty = _locks.get(id)
	if current and (current.task != Task.ESCORT or current.actor != id):
		return false
	var guard := _guard_who_sees(id, current)
	if guard == &"":
		return false
	# A civilian's report may reach a guard on a different floor. Upgrade
	# the ongoing escort as soon as the guard can actually see the suspect.
	if current:
		current.escorts.erase(guard)
		_finish(current)
	var duty := _assign(id, Task.ARREST)
	duty.at_case = id == &"thief" and _board.state == _board.Event.ESCORT
	duty.escorts.append(guard)
	if duty.at_case:
		for partner: StringName in [&"guard", &"deputy"]:
			if partner != guard and not busy(partner) and not _body(partner).is_active_player:
				duty.escorts.append(partner)
	for escort in duty.escorts:
		_lock(duty, escort)
	_body(id).is_escorted = true
	_entries.erase(id)
	if _zone(_body(id)) == HALL:
		_downstairs(duty)
	var room: Node3D = _board._room_at(duty.origin)
	if room == _board.office or room == _board.get_node("Reception"):
		duty.route.append(_spot(&"hall_exit"))
		duty.route.append(_spot(&"hall_door"))
	elif room == _board.get_node("Taproom"):
		duty.route.append(_spot(&"inn_exit"))
		duty.route.append(_spot(&"inn_door"))
	var offset := duty.origin - _spot(&"pedestal")
	if offset.x > -1.35 and absf(offset.z) < 2.0:
		var side := 2.2 if offset.z > 0 else -2.2
		duty.route.append(_spot(&"pedestal") + Vector3(offset.x, 0, side))
		duty.route.append(_spot(&"pedestal") + Vector3(-2, 0, side))
	duty.route.append(_spot(&"cage"))
	notice.emit("Areszt! %s · %d/%d" % [_board.roles[id], LIMIT, LIMIT])
	arrested.emit(id)
	return true


func _walk(id: StringName, goal: Vector3, radius := 0.3) -> void:
	var offset := goal - _body(id).global_position
	offset.y = 0
	_body(id).set_ai_direction(offset.normalized() if offset.length() > radius else Vector3.ZERO)


func _advance(duty: Duty, delta: float) -> void:
	if duty.task == Task.ESCORT and _try_arrest(duty.actor):
		return
	duty.elapsed += delta
	var body := _body(duty.actor)
	for id in duty.escorts:
		if duty.task == Task.ARREST and duty.route.size() <= 1:
			var cage := _spot(&"cage")
			var right := id == &"guard"
			var goal := cage + (Vector3(1.35, 0, -1.3) if right else Vector3(-1.45, 0, -0.6))
			var guard_pos := _body(id).global_position
			if guard_pos.x > 1.3 and guard_pos.z > -1.35 and guard_pos.z < 4.0:
				goal = Vector3(2.1, 0, -2.6)
			_walk(id, goal)
		else:
			_walk(id, body.global_position, 1.55)
	if not duty.route.is_empty():
		var goal := duty.route.front() as Vector3
		var distance := body.global_position.distance_to(goal)
		if distance < duty.distance - 0.04:
			duty.distance = distance
			duty.stalled = 0
		else:
			duty.stalled += delta
		var radius := 1.65 if duty.task == Task.REPORT and duty.route.size() == 1 else 0.45
		if distance > radius and duty.stalled < 1.4:
			_walk(duty.actor, goal)
			return
		# A stationary animal can fill a whole doorway. Never strand a player
		# with disabled input if the escort cannot clear the narrow passage.
		if duty.stalled >= 1.4 and distance > radius:
			body.global_position = goal
			body.reset_physics_interpolation()
		duty.route.pop_front()
		duty.distance = INF
		duty.stalled = 0
		body.set_ai_direction(Vector3.ZERO)
		if not duty.route.is_empty():
			return
	match duty.task:
		Task.REPORT:
			if not busy(duty.suspect) and _forbidden(duty.suspect) == duty.zone:
				var guard_id := _nearest_responder(body, duty.suspect)
				if guard_id != &"" and not _try_arrest(duty.suspect):
					_start_escort(duty.suspect, duty.zone, guard_id)
			duty.task = Task.RETURN
			if _board._room_at(duty.origin) == _board.office:
				duty.route.append(_spot(&"stairs"))
				duty.route.append(_spot(&"office_exit"))
				duty.route.append(_spot(&"office_entry"))
				duty.route.append(_spot(&"office_entry") + Vector3(0, 0, -2.6))
			duty.route.append(duty.origin)
		Task.RETURN:
			_finish(duty)
		Task.ESCORT:
			if duty.zone == DEN:
				_board._travel(body, &"back_exit")
			_entries.erase(duty.actor)
			_finish(duty)
		Task.ARREST:
			_jail(duty)


func _nearest_responder(witness: AnimalCharacter, suspect: StringName) -> StringName:
	var nearest: StringName
	var best := INF
	for id: StringName in GUARDS:
		if id == suspect or busy(id) or _body(id).is_active_player:
			continue
		var distance := _body(id).global_position.distance_squared_to(witness.global_position)
		if distance < best:
			best = distance
			nearest = id
	return nearest


func _jail(duty: Duty) -> void:
	var body := _body(duty.actor)
	if not body.detained:
		body.detained = true
		duty.elapsed = 0.0
		if duty.actor == &"raccoon":
			_board.session.fail_attempt()
			return
	if body.is_active_player:
		_board.session.possession.return_home()
	var remaining: float = _board.ESCORT_SECONDS - _board.elapsed if duty.at_case else 10.0 - duty.elapsed
	if remaining <= 3.0:
		_return_escorts(duty)
	if remaining <= 0.0:
		body.detained = false
		_points.erase(duty.actor)
		_finish(duty)
