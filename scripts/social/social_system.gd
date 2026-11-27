class_name PawSocialSystem
extends Node3D

signal confiscate(body: AnimalCharacter)
signal request_resolved(request_id: StringName, requester: AnimalCharacter, recipient: AnimalCharacter, variant_id: StringName)

const TALK_DISTANCE := 2.25
const APPROACH_DISTANCE := 1.35
const DISPLAY_VISIBILITY_OFFSET := Vector3.UP * 0.35
const ITEM_EVENTS: Array[StringName] = [&"theft", &"stash", &"reveal", &"transfer", &"drop", &"carry"]

class Conversation:
	var sender: AnimalCharacter
	var recipient: AnimalCharacter
	var request: PawRequest
	var time_left: float
	var reserved: bool
	var resolved: bool

var security: PawSecurityDirector
var last_decision: String

var _session: Node
var _possession: PossessionController
var _orders: PawOrderSystem
var _actors: Array[AnimalCharacter] = []
var _markers: Dictionary
var _requests: Array[PawRequest] = []
var _names: Dictionary[StringName, String]
var _trust: Dictionary[Vector2i, int]
var _reservations: Dictionary[AnimalCharacter, Conversation]
var _delegated: Dictionary[AnimalCharacter, Conversation]
var _personal: Conversation
var _selected: int
var _pending_incidents: Array = []
var _actions: Array[StringName] = []
var _debug: PawSocialDebug
var _check_badge: Label3D
var _alert_badge: Label3D
var _alarm_sound: AudioStreamPlayer
var _station_badge: Label3D
var _station_badge_left: float
var _station_cord: Node3D
var _station_cord_rest: Vector3
var _station_pull: Tween
var _talk_badge: Label3D
var _interrupt_badge: Label3D
var _interrupted_sender: AnimalCharacter
var _interrupt_badge_left: float


func configure(session: Node) -> void:
	var definition: PawHeist = session.definition
	if definition.security == null:
		return
	_session = session
	_possession = session.possession
	_orders = session.orders
	_markers = session.markers
	_requests = definition.requests
	_actors.assign(session.bodies.values())
	for member in definition.cast:
		_names[member.body_id] = member.role.display_name
	for relation in definition.security.relationships:
		if relation != null:
			var start := _actors.find(session.bodies.get(relation.requester_id))
			var end := _actors.find(session.bodies.get(relation.target_id))
			if start >= 0 and end >= 0:
				_trust[Vector2i(start, end)] = relation.trust
	security = PawSecurityDirector.new()
	security.configure(session, definition.security, session.bodies.get(definition.guard_id), _actors, _markers)
	for member in definition.cast:
		if member.routine_stops.is_empty():
			continue
		var stop: Marker3D = _markers.get(member.routine_stops.front())
		var actor: AnimalCharacter = session.bodies.get(member.body_id)
		if actor != null and stop != null:
			var facing := stop.global_position - actor.global_position
			facing.y = 0.0
			if not facing.is_zero_approx():
				security.perception.headings[actor] = facing.normalized()
	security.confiscate.connect(func(body: AnimalCharacter) -> void: confiscate.emit(body))
	_possession.body_changed.connect(_on_switch)
	_orders.order_changed.connect(_on_order_changed)
	_debug = PawSocialDebug.new()
	add_child(_debug)
	_check_badge = _make_badge(Color("ffc380"))
	_alert_badge = _make_badge(Color("ff8f80"))
	_alert_badge.text = "!"
	if security.settings.alarm_sound != null and DisplayServer.get_name() != "headless":
		_alarm_sound = AudioStreamPlayer.new()
		_alarm_sound.name = &"AlarmBell"
		_alarm_sound.stream = security.settings.alarm_sound
		add_child(_alarm_sound)
	if security.settings.independent_alarm_station:
		var station: Marker3D = _markers.get(security.settings.report_marker_id)
		if station != null:
			_station_badge = _make_badge(Color("ff8f80"))
			_station_badge.text = "!"
			_station_cord = station.get_node_or_null("AlarmCord") as Node3D
			_station_badge.global_position = station.global_position + Vector3.UP * 1.85
			if _station_cord != null:
				_station_cord_rest = _station_cord.position
			security.station_signaled.connect(_on_station_signaled)
	_talk_badge = _make_badge(Color("ffdd9a"))
	_talk_badge.text = "Rozmowa"
	_interrupt_badge = _make_badge(Color("ffbe99"))
	_interrupt_badge.text = "Rozmowa przerwana"
	process_physics_priority = -3


func observe_item_event(kind: StringName, body: AnimalCharacter, position: Vector3) -> void:
	if security != null and kind in ITEM_EVENTS and body != null:
		_pending_incidents.append([kind, body, position, body.global_position])


func trigger_display_alarm(body: AnimalCharacter, position: Vector3) -> void:
	if security == null or _session.finished:
		return
	security.raise_physical_alarm()
	_play_alarm_sound()
	if body != null:
		_pending_incidents.append([&"case_break", body, position + DISPLAY_VISIBILITY_OFFSET, body.global_position])


func is_alarm_active() -> bool:
	return security != null and security.is_alarm_active()


func can_deliver_at_main(position: Vector3) -> bool:
	return security == null or security.can_deliver_at_main(position)


func ask(sender: AnimalCharacter, recipient: AnimalCharacter, request: PawRequest) -> bool:
	var conversation := _conversation(sender, recipient, request)
	if conversation == null or sender != _possession.active_body:
		return false
	var reason := _validate(conversation, true)
	if not reason.is_empty():
		_orders.post_notice(reason)
		return false
	_personal = conversation
	_reserve(conversation)
	return true


func preview_request(sender: AnimalCharacter, recipient: AnimalCharacter, request: PawRequest) -> bool:
	var conversation := _conversation(sender, recipient, request)
	if conversation == null:
		return false
	var reason := _availability(conversation)
	if not reason.is_empty():
		_orders.post_notice(reason)
		return false
	var point := func() -> Vector3: return _approach(sender, recipient)
	var effect := func(_step: int) -> String: return _finish(conversation)
	var validate := func(_step: int) -> String:
		_delegated[sender] = conversation
		return _validate(conversation, false)
	return _orders.preview_task(sender, "Rozmowa · " + request.display_name, [point], effect, validate, request.talk_time, false)


func _unhandled_input(event: InputEvent) -> void:
	if security == null or _session.finished:
		return
	for action: StringName in [&"talk", &"delegated_talk", &"request_cycle", &"debug_heist"]:
		if event.is_action_pressed(action):
			_actions.append(action)
			get_viewport().set_input_as_handled()
			return


func _physics_process(delta: float) -> void:
	if security == null or _session.finished:
		return
	security.perception.update_facing()
	for event: Array in _pending_incidents:
		if event[0] == &"swap":
			security.observe_swap(event[1], event[2], event[3], event[4])
		else:
			security.observe_item(event[0], event[1], event[2], event[3])
	_pending_incidents.clear()
	security.update(delta)
	if _session.finished:
		return
	_update_personal(delta)
	for action in _actions:
		_run_action(action)
	_actions.clear()
	_interrupt_badge_left = maxf(0.0, _interrupt_badge_left - delta)
	if _station_badge != null:
		_station_badge_left = maxf(0.0, _station_badge_left - delta)
		_station_badge.visible = _station_badge_left > 0.0
	_update_hud()


func _on_switch(previous: AnimalCharacter, current: AnimalCharacter) -> void:
	if previous != null and current != null:
		_pending_incidents.append([&"swap", previous, current, previous.global_position, current.global_position])
	if _personal != null:
		_interrupt_personal("Rozmowę przerwała zmiana ciała.")


func _on_station_signaled(witness: AnimalCharacter) -> void:
	_station_badge_left = 1.4
	_play_alarm_sound()
	_orders.post_notice("%s pociąga za sznur alarmowy." % _name_for(witness))
	if _station_cord == null:
		return
	if _station_pull != null:
		_station_pull.kill()
	_station_pull = create_tween()
	_station_pull.tween_property(_station_cord, ^"position", _station_cord_rest + Vector3.DOWN * 0.17, 0.12)
	_station_pull.tween_property(_station_cord, ^"position", _station_cord_rest, 0.3)


func _play_alarm_sound() -> void:
	if _alarm_sound != null and not _alarm_sound.playing:
		_alarm_sound.play()


func _on_order_changed(body: AnimalCharacter, status: StringName, reason: String) -> void:
	if status == &"moving" or not _delegated.has(body):
		return
	var conversation := _delegated[body]
	_delegated.erase(body)
	_release(conversation)
	if not conversation.resolved:
		last_decision = "%s · %s" % [conversation.request.id, reason]
		_show_interrupted(body)


func _selected_request() -> PawRequest:
	return _requests[_selected] if not _requests.is_empty() else null


func _run_action(action: StringName) -> void:
	if action == &"debug_heist":
		_debug.toggle()
		return
	if _requests.is_empty():
		return
	if action == &"request_cycle":
		_selected = (_selected + 1) % _requests.size()
		return
	var sender := _possession.active_body
	if sender == null:
		return
	var request := _selected_request()
	var personal := action == &"talk"
	var recipient := _find_recipient(sender, request, personal)
	if recipient == null:
		_orders.post_notice("Podejdź do rozmówcy." if personal else "Brak rozmówcy dla wybranej prośby.")
	elif personal:
		ask(sender, recipient, request)
	else:
		preview_request(sender, recipient, request)


func _find_recipient(sender: AnimalCharacter, request: PawRequest, personal: bool) -> AnimalCharacter:
	var nearest: AnimalCharacter
	var distance := TALK_DISTANCE if personal else INF
	for actor in _actors:
		if actor == sender or actor.role_id not in request.target_role_ids:
			continue
		var candidate := sender.global_position.distance_to(actor.global_position)
		if candidate >= distance or (personal and not security.perception.clear_line(sender, actor)):
			continue
		nearest = actor
		distance = candidate
	return nearest


func _conversation(sender: AnimalCharacter, recipient: AnimalCharacter, request: PawRequest) -> Conversation:
	if sender == null or recipient == null or sender == recipient or request == null or recipient.role_id not in request.target_role_ids:
		return null
	var conversation := Conversation.new()
	conversation.sender = sender
	conversation.recipient = recipient
	conversation.request = request
	conversation.time_left = request.talk_time
	return conversation


func _availability(conversation: Conversation) -> String:
	var sender := conversation.sender
	var recipient := conversation.recipient
	if sender.detained or recipient.detained:
		return "Kontrola przerwała rozmowę."
	if recipient.is_active_player:
		return "Rozmówca został przejęty."
	if recipient == security.guard and security.is_alarm_active():
		return "Strażnik wezwany na obchód."
	if security.has_security_assignment(sender) or security.has_security_assignment(recipient):
		return "Rozmówca ma inne zadanie."
	if (_reservations.has(sender) and _reservations[sender] != conversation) \
			or (_reservations.has(recipient) and _reservations[recipient] != conversation):
		return "Rozmówca jest zajęty."
	if not conversation.reserved and _orders.status_for(recipient) in [&"moving", &"waiting"]:
		return "Rozmówca wykonuje rozkaz."
	return ""


func _close_to_recipient(conversation: Conversation) -> bool:
	return conversation.sender.global_position.distance_to(conversation.recipient.global_position) <= TALK_DISTANCE \
		and security.perception.clear_line(conversation.sender, conversation.recipient)


func _validate(conversation: Conversation, require_range: bool) -> String:
	var reason := _availability(conversation)
	if not reason.is_empty():
		return reason
	var in_range := _close_to_recipient(conversation)
	if not in_range and (require_range or conversation.reserved):
		return "Rozmówca wyszedł poza zasięg."
	if in_range and not conversation.sender.is_active_player and not conversation.reserved:
		_reserve(conversation)
	return ""


func _reserve(conversation: Conversation) -> void:
	conversation.reserved = true
	_reservations[conversation.sender] = conversation
	_reservations[conversation.recipient] = conversation
	security.dialogue_holds[conversation.recipient] = true
	_orders.post_notice("%s rozmawia z: %s." % [_name_for(conversation.sender), _name_for(conversation.recipient)])


func _release(conversation: Conversation) -> void:
	if not conversation.reserved:
		return
	conversation.reserved = false
	_reservations.erase(conversation.sender)
	_reservations.erase(conversation.recipient)
	security.dialogue_holds.erase(conversation.recipient)


func _update_personal(delta: float) -> void:
	if _personal == null:
		return
	var reason := _validate(_personal, true)
	if not reason.is_empty():
		_interrupt_personal(reason)
		return
	_personal.time_left -= delta
	if _personal.time_left <= 0.0:
		_finish(_personal)
		_personal = null


func _interrupt_personal(reason: String) -> void:
	_release(_personal)
	last_decision = "%s · %s" % [_personal.request.id, reason]
	_show_interrupted(_personal.sender)
	_personal = null
	_orders.post_notice(reason)


func _finish(conversation: Conversation) -> String:
	var reason := _validate(conversation, true)
	if not reason.is_empty():
		_release(conversation)
		return reason
	if conversation.resolved:
		return ""
	conversation.resolved = true
	_release(conversation)
	var sender := conversation.sender
	var recipient := conversation.recipient
	var trust: int = _trust.get(Vector2i(_actors.find(sender), _actors.find(recipient)), 0)
	var can_access := func(id: StringName) -> bool:
		var marker: Marker3D = _markers.get(id)
		return marker != null and _orders.plan_route(recipient, marker.global_position).is_legal()
	var decision := PawRequestResolver.resolve(conversation.request, sender.role_id, trust, is_alarm_active(),
		security.is_suspected(recipient, sender), security.inspection_pending(), can_access)
	last_decision = decision.details
	var reply := decision.variant
	if reply == null:
		_orders.post_notice("Rozmówca odmawia.")
		return ""
	match reply.effect:
		PawRequestVariant.Effect.INSPECT:
			security.begin_inspection(_markers.get(reply.marker_id), reply.duration)
		PawRequestVariant.Effect.CLUE:
			if reply.fact_id != &"":
				_session.record_fact(reply.fact_id)
		PawRequestVariant.Effect.CHECK:
			security.request_check(sender)
	_orders.post_notice(reply.text)
	request_resolved.emit(conversation.request.id, sender, recipient, reply.id)
	return ""


func _approach(sender: AnimalCharacter, recipient: AnimalCharacter) -> Vector3:
	var origin := recipient.global_position
	var away := sender.global_position - origin
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = Vector3.FORWARD
	var candidate := origin + away.normalized() * APPROACH_DISTANCE
	for index in 4:
		var point := origin + away.normalized().rotated(Vector3.UP, index * PI * 0.5) * APPROACH_DISTANCE
		if _orders.plan_route(sender, point).is_legal():
			return point
	return candidate


func _make_badge(color: Color) -> Label3D:
	var badge := Label3D.new()
	badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge.font_size = 37
	badge.pixel_size = 0.006
	badge.modulate = color
	badge.outline_size = 11
	badge.hide()
	add_child(badge)
	return badge


func _name_for(actor: AnimalCharacter) -> String:
	return _names.get(actor.body_id, String(actor.body_id))


func _show_interrupted(body: AnimalCharacter) -> void:
	_interrupted_sender = body
	_interrupt_badge_left = 2.2


func _update_hud() -> void:
	var sender := _possession.active_body
	var request := _selected_request()
	var prompt := "" if request == null else "Tab %s   ·   F Zapytaj   ·   R Zleć rozmowę" % request.display_name
	var alert := "ALARM" if is_alarm_active() else ""
	var main_exit: Marker3D = _markers.get(&"cat_main")
	if is_alarm_active() and security.settings.independent_alarm_station and _session.prep_id != &"side" \
			and main_exit != null and not can_deliver_at_main(main_exit.global_position):
		alert = "ALARM · odbiór główny wstrzymany"
	_check_badge.visible = security.check_left > 0.0 and security.target != null
	if _check_badge.visible:
		_check_badge.global_position = security.target.global_position + Vector3.UP * 2.65
		_check_badge.text = "Kontrola  %.1f" % security.check_left
		if security.target == sender:
			alert = "KONTROLA · oddal się lub zmień ciało"
	_alert_badge.visible = is_alarm_active() and security.guard != null and not security.guard.is_active_player
	if _alert_badge.visible:
		_alert_badge.global_position = security.guard.global_position + Vector3.UP * 2.6
	_talk_badge.visible = not security.dialogue_holds.is_empty()
	if _talk_badge.visible:
		var speaker: AnimalCharacter = security.dialogue_holds.keys().front()
		_talk_badge.global_position = speaker.global_position + Vector3.UP * 2.65
	_interrupt_badge.visible = _interrupt_badge_left > 0.0
	if _interrupt_badge.visible:
		_interrupt_badge.global_position = _interrupted_sender.global_position + Vector3.UP * 2.65
	_orders.set_social_status(prompt, alert)
	if _debug.enabled:
		_debug.update_debug(security, _actors, sender, last_decision)
