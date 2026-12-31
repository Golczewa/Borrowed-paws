class_name PawSocialSystem
extends Node3D

signal confiscate(body: AnimalCharacter)
signal request_resolved(request_id: StringName, requester: AnimalCharacter, recipient: AnimalCharacter, variant_id: StringName)

const SHORT_REQUEST := "res://content/conversations/short_request.dtl"
const TALK_DISTANCE := 2.25
const APPROACH_DISTANCE := 1.35
const DISPLAY_VISIBILITY_OFFSET := Vector3.UP * 0.35
const ITEM_EVENTS: Array[StringName] = [&"theft", &"stash", &"reveal", &"transfer", &"drop", &"carry"]
const CHOICE_ACTIONS: Array[StringName] = [&"dialogue_reply_1", &"dialogue_reply_2", &"dialogue_reply_3", &"dialogue_reply_4"]

class Conversation:
	var sender: AnimalCharacter
	var recipient: AnimalCharacter
	var request: PawRequest
	var time_left: float
	var reserved: bool
	var resolved: bool
	var runner: DioramaTimeline
	var short_exchange := false
	var staged_reply: PawRequestVariant
	var line_speaker: AnimalCharacter
	var line_text: String
	var graph_error: String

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
var _pending_choice: StringName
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
	_orders.conversation_choice_selected.connect(_queue_personal_choice)
	_session.attempt_finished.connect(_on_attempt_finished)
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
	_start_graph(conversation)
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
	var validate := func(_step: int) -> String:
		_delegated[sender] = conversation
		return _validate(conversation, false)
	var title := "Rozmowa · " + request.display_name
	var progress := func(_step: int, delta: float) -> bool:
		return _update_delegated_graph(conversation, delta)
	var graph_result := func(_step: int) -> String: return conversation.graph_error
	return _orders.preview_task(sender, title, [point], graph_result, validate, 0.0, false, progress)


func _unhandled_input(event: InputEvent) -> void:
	if security == null or _session.finished:
		return
	if _is_personal_choice():
		var choices := _personal.runner.choices()
		for index in mini(CHOICE_ACTIONS.size(), choices.size()):
			if event.is_action_pressed(CHOICE_ACTIONS[index]):
				_queue_personal_choice(_personal.runner.option_key(choices[index]))
				get_viewport().set_input_as_handled()
				return
	for action: StringName in [&"talk", &"delegated_talk", &"request_cycle", &"debug_heist"]:
		if event.is_action_pressed(action):
			_actions.append(action)
			get_viewport().set_input_as_handled()
			return


func _physics_process(delta: float) -> void:
	if security == null or _session.finished:
		return
	if _is_personal_choice() and Input.is_action_just_pressed(&"action_primary") and _orders.is_pointer_on_conversation_choice():
		for actor in _actors:
			actor.suppress_primary_action_for_frame()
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
	_pending_choice = &""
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
	_pending_choice = &""


func _on_attempt_finished(_result: Dictionary) -> void:
	for conversation in _reservations.values():
		_release(conversation)
	_personal = null
	_delegated.clear()
	_pending_choice = &""
	_talk_badge.hide()
	_interrupt_badge.hide()
	_orders.set_conversation_caption("", "", "")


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
	if action == &"talk" and _personal != null and _personal.runner != null:
		_update_personal_graph(0.0, true)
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
	if conversation.resolved:
		return ""
	var reason := _availability(conversation)
	if not reason.is_empty():
		return reason
	if conversation.runner != null:
		return ""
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
	if conversation.runner != null:
		conversation.runner.queue_free()
		FigurePoses.release(conversation.sender)
		FigurePoses.release(conversation.recipient)
		conversation.line_speaker = null
		conversation.line_text = ""


func _update_personal(delta: float) -> void:
	if _personal == null:
		return
	_update_personal_graph(delta if &"talk" not in _actions else 0.0, false, _pending_choice)


func _interrupt_personal(reason: String) -> void:
	_release(_personal)
	last_decision = "%s · %s" % [_personal.request.id, reason]
	_show_interrupted(_personal.sender)
	_personal = null
	_orders.post_notice(reason)


func _resolve_request(conversation: Conversation) -> PawRequestResolver.Decision:
	var sender := conversation.sender
	var recipient := conversation.recipient
	var can_access := func(id: StringName) -> bool:
		var marker: Marker3D = _markers.get(id)
		return marker != null and _orders.plan_route(recipient, marker.global_position).is_legal()
	return PawRequestResolver.resolve(conversation.request, sender.role_id, _trust_between(conversation), is_alarm_active(),
		security.is_suspected(recipient, sender), security.inspection_pending(), can_access)


func _trust_between(conversation: Conversation) -> int:
	var pair := Vector2i(_actors.find(conversation.sender), _actors.find(conversation.recipient))
	return _trust.get(pair, 0)


func _apply_reply(conversation: Conversation, decision: PawRequestResolver.Decision, show_notice: bool) -> void:
	if conversation.resolved:
		return
	conversation.resolved = true
	last_decision = decision.details
	var reply := decision.variant
	if reply == null:
		_orders.post_notice("Rozmówca odmawia.")
		return
	match reply.effect:
		PawRequestVariant.Effect.INSPECT:
			security.begin_inspection(_markers.get(reply.marker_id), reply.duration)
		PawRequestVariant.Effect.CLUE:
			if reply.fact_id != &"":
				_session.record_fact(reply.fact_id)
		PawRequestVariant.Effect.CHECK:
			security.request_check(conversation.sender)
	if show_notice:
		_orders.post_notice(reply.text)
	request_resolved.emit(conversation.request.id, conversation.sender, conversation.recipient, reply.id)


func _start_graph(conversation: Conversation) -> void:
	conversation.runner = DioramaTimeline.new()
	add_child(conversation.runner)
	conversation.runner.presented.connect(_present_line.bind(conversation))
	conversation.runner.signal_event.connect(_request_signal.bind(conversation))
	var timeline := conversation.request.dialogue
	if timeline == null:
		timeline = load(SHORT_REQUEST)
	conversation.short_exchange = timeline.resource_path == SHORT_REQUEST
	conversation.runner.play(timeline, _graph_context(conversation))


func _graph_context(conversation: Conversation) -> Dictionary:
	var context := {
		"request_title": conversation.request.display_name,
		"alarm": is_alarm_active(),
		"delegated": conversation != _personal,
		"requester_role": conversation.sender.role_id,
		"recipient_role": conversation.recipient.role_id,
		"requester.%s" % conversation.sender.role_id: true,
		"recipient.%s" % conversation.recipient.role_id: true,
		"requester_suspected": security.is_suspected(conversation.recipient, conversation.sender),
		"inspection_pending": security.inspection_pending(),
		"trust": _trust_between(conversation),
	}
	for fact: String in _session.facts:
		context[fact] = true
	return context


func _is_personal_choice() -> bool:
	return _personal != null and _personal.runner != null and _personal.runner.awaiting_choice


func _queue_personal_choice(choice_id: StringName) -> void:
	if _is_personal_choice():
		_pending_choice = choice_id


func _update_personal_graph(delta: float, advance: bool = false, choice: StringName = &"") -> void:
	var conversation := _personal
	var reason := _validate(conversation, true)
	if not reason.is_empty():
		_interrupt_personal(reason)
		return
	if _is_personal_choice() and choice != &"":
		conversation.runner.set_context(_graph_context(conversation))
		conversation.runner.choose(choice)


	if not _tick_graph(conversation, delta, advance) or _personal != conversation:
		return
	if not conversation.graph_error.is_empty():
		_interrupt_personal(conversation.graph_error)
		return
	_release(conversation)
	_personal = null


func _update_delegated_graph(conversation: Conversation, delta: float) -> bool:
	if conversation.runner == null:
		conversation.graph_error = _validate(conversation, true)
		if not conversation.graph_error.is_empty():
			return true
		_start_graph(conversation)
	return _tick_graph(conversation, delta)


func _tick_graph(conversation: Conversation, delta: float, advance: bool = false) -> bool:
	var runner := conversation.runner
	if runner.showing and not runner.awaiting_choice:
		conversation.time_left -= delta
		if advance or conversation.time_left <= 0.0:
			runner.set_context(_graph_context(conversation))
			runner.advance_line()
	if runner.ended and not conversation.resolved and conversation.graph_error.is_empty():
		conversation.graph_error = "Rozmowa dobiegła końca przed odpowiedzią."
	return runner.ended or not conversation.graph_error.is_empty()


func _request_signal(argument: Variant, conversation: Conversation) -> void:
	var player := conversation.runner
	if player.is_queued_for_deletion():
		return
	if argument == "resolve_request":
		var reply := _resolve_request(conversation).variant
		if reply == null:
			conversation.graph_error = "Brak odpowiedzi."
			return
		conversation.staged_reply = reply
		player.set_context({String(reply.id): reply.text, "request_reply": reply.text, "outcome": String(reply.id)})
	elif argument == "commit_request":
		var reason := _validate(conversation, true)
		var decision := _resolve_request(conversation)
		if reason.is_empty() and decision.variant != null and decision.variant == conversation.staged_reply:
			player.set_context({"outcome": "committed"})
			_apply_reply(conversation, decision, conversation.short_exchange)
		else:
			player.set_context({"outcome": "interrupted"})
			conversation.graph_error = reason if not reason.is_empty() else "Okoliczności rozmowy się zmieniły."


func _present_line(conversation: Conversation) -> void:
	var player := conversation.runner
	var speaker := _dialogue_actor(conversation, player.speaker)
	var listener := _dialogue_actor(conversation, player.listener)
	conversation.line_speaker = speaker if speaker else conversation.sender
	conversation.line_text = player.words
	conversation.time_left = clampf(1.0 + player.words.length() / 24.0, 1.5, 5.0)
	if conversation.short_exchange:
		# Quick requests show the answer as a notice while the guard starts moving.
		conversation.time_left = conversation.request.talk_time if speaker == conversation.sender else 0.0
	if speaker:
		FigurePoses.apply(speaker, player.pose, listener, player.motion)
	if listener and not player.listener_pose.is_empty():
		FigurePoses.apply(listener, player.listener_pose, speaker)
	if not player.awaiting_choice or conversation == _personal:
		return
	var choices := player.choices()
	for option: Dictionary in choices:
		if player.option_key(option) == conversation.request.delegated_choice or choices.size() == 1:
			player.choose(player.option_key(option))
			return
	conversation.graph_error = "Zlecona rozmowa wymaga wyboru odpowiedzi."


func _dialogue_actor(conversation: Conversation, role: StringName) -> AnimalCharacter:
	if role == &"requester":
		return conversation.sender
	if role == &"recipient" or role == conversation.recipient.role_id:
		return conversation.recipient
	return null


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
	if _personal != null and _personal.runner != null:
		prompt = ""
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
	_update_conversation_caption()
	_interrupt_badge.visible = _interrupt_badge_left > 0.0
	if _interrupt_badge.visible:
		_interrupt_badge.global_position = _interrupted_sender.global_position + Vector3.UP * 2.65
	_orders.set_social_status(prompt, alert)
	if _debug.enabled:
		_debug.update_debug(security, _actors, sender, last_decision)


func _update_conversation_caption() -> void:
	var shown: Conversation = _personal if _personal != null and _personal.line_speaker != null else null
	for recipient in security.dialogue_holds:
		var conversation := _reservations[recipient]
		if shown == null and conversation.line_speaker != null:
			shown = conversation
	if shown != null:
		var speaker := shown.line_speaker
		var choices := {}
		var hint := ""
		if shown == _personal:
			if _is_personal_choice():
				shown.runner.set_context(_graph_context(shown))
				for branch: Dictionary in shown.runner.choices():
					choices[shown.runner.option_key(branch)] = branch.text
			else:
				hint = "F  Dalej"
		_orders.set_conversation_caption(_name_for(speaker), shown.line_text, hint, choices)
		_talk_badge.text = "…"
		_talk_badge.global_position = speaker.global_position + Vector3.UP * 2.65
		_talk_badge.show()
		return
	_orders.set_conversation_caption("", "", "")
	_talk_badge.hide()
