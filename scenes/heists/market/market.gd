extends Node3D
## Local rules for the festival. The session owns the cast, possession and campaign result.

const OcclusionPanel := preload("res://scenes/heists/market/occlusion_panel.gd")
enum Event { FAIR, ESCORT, HAY_FIRE, GUARDS_RETURN }
const REACH := 2.05
const TALK_RANGE := 2.9
const LISTEN_RANGE := 4.3
const OVERHEARD := [&"rumour", &"den", &"tavern", &"secretary_chat"]
const ESCORT_SECONDS := 17.0
const FIRE_SECONDS := 20.0
const GUARD_CLEARANCE := 5.0
const HATS := {
	&"thief": Color("#ed83ae"), &"master": Color("#ffc64f"),
	&"secretary": Color("#dc555d"), &"mayor": Color("#5ba16c"),
	&"guard": Color("#598bce"), &"deputy": Color("#598bce"),
}
const PLACES := [&"pedestal", &"cat_main", &"portrait", &"stairs", &"office_exit", &"office_entry",
	&"house", &"workshop_exit", &"workshop_entry", &"flint", &"hay", &"cage", &"tavern", &"den", &"rumour",
	&"hall_door", &"hall_exit", &"inn_door", &"inn_exit", &"den_door", &"den_exit"]
const Dialogue := preload("res://scenes/heists/market/market_dialogue.gd")
const CLUES := {
	&"rumour": "Klucz do gabloty ma burmistrz z ratusza.",
	&"portrait": "Sekretarka w czerwonej czapce jest w karczmie.",
	&"secretary_chat": "Teczka z przemową została w sekretariacie.",
	&"den": "Ślusarz ma wytrych. Razem ze wspólnikiem planuje kradzież skarbu.",
	&"tavern": "Bóbr zostawił krzesiwo na stole w swoim domu.",
}
const ACTIONS := {
	&"pedestal": "Gablota", &"cat_main": "Porozmawiaj z kotem", &"portrait": "Obejrzyj portret i teczkę",
	&"stairs": "Przeczytaj zasady wstępu", &"house": "Otwórz drzwi",
	&"flint": "Weź krzesiwo", &"hay": "Skład siana",
	&"audience": "Wręcz przemowę", &"transfer": "Przekaż skarb szopowi",
}
var session
var state := Event.FAIR
var elapsed := 0.0
var speech := false
var audience := false
var house_open := false
var flint_holder: StringName
var carrier: StringName
var route: StringName
var guard_notice := 0.0
var ambient := Dialogue.new()
var direct := Dialogue.new()
var clues := {}
var heard_briefing := false
var names := {&"cat": "Kot", &"visitor": "Gość", &"badger_guest": "Borsuk", &"boar_guest": "Dzik", &"apprentice": "Wspólnik"}
var remark := ""
var remark_author: Node3D
var remark_name := ""
var remark_left := 0.0
var warned_return := false
var action: StringName
var invitations := {}
@onready var folder: MeshInstance3D = $Reception/Desk/Speech
@onready var flint: MeshInstance3D = $Workshop/Flint
var bell_home: Vector3
var roles := {}
var routines: Array[PawCharacter] = []
var fair_time := 0.0
var cutaway_panels: Array[OcclusionPanel] = []
@onready var office: Node3D = $Reception/Office
@onready var stair_barrier: StaticBody3D = $Reception/RestrictedStairsBody

@onready var bell: Node3D = $Bell
@onready var fire: Node3D = $HayStore/Fire
@onready var lid: Node3D = $Case/Lid
@onready var hud = $HUD/Interface


func _ready() -> void:
	# Sample the moving camera after CameraRig has updated for this render frame.
	process_priority = 1
	if get_parent() == get_tree().root:
		_start_standalone.call_deferred()


func _start_standalone() -> void:
	# F6 assigns current_scene after the board enters the tree.
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file("res://scenes/heists/market/play_market.tscn")


func required_markers() -> Array:
	return PLACES


func control_help() -> String:
	return "Podejdź do rozmówców, żeby usłyszeć ich rozmowę.\nWASD / strzałki   Ruch      Spacja   Skok\nE   Przejmij wskazane zwierzę     Z   Wróć do szopa\nX   Wykonaj akcję lub przejdź dalej w rozmowie z tobą\n1 / 2   Wybierz odpowiedź w rozmowie z kotem\nV   Przekaż skarb szopowi\nJ   Notes z celem i odkrytymi tropami"


func configure_session(active_session: Node) -> void:
	session = active_session
	bell_home = bell.global_position
	session.camera_rig.camera_offset = Vector3(0, 18, -23)
	session.camera_rig.fov = 35
	for member: PawCharacter in session.definition.cast:
		roles[member.body_id] = member.role.display_name
		_body(member.body_id).get_node("RoleBadge").hide()
		if not member.routine_stops.is_empty():
			routines.append(member)
		if HATS.has(member.body_id):
			_add_cap(_body(member.body_id), HATS[member.body_id])
	for id in [&"guard", &"deputy", &"mayor"]:
		_body(id).can_be_possessed = false
	session.possession.body_changed.connect(_on_switch)
	_body(&"mayor").add_collision_exception_with(stair_barrier)
	var active: AnimalCharacter = session.possession.active_body
	session.camera_rig.global_position = active.global_position + session.camera_rig.camera_offset
	session.camera_rig.look_at(active.global_position + Vector3(0, 0, 4))
	for panel: OcclusionPanel in get_tree().get_nodes_in_group(&"market_cutaway"):
		if is_ancestor_of(panel):
			cutaway_panels.append(panel)
	session.possession.show_target_marker = false
	names.merge(roles)
	for talk: Dialogue in [ambient, direct]:
		talk.cast.merge(session.bodies)
		talk.cast.merge({&"cat": $Cat, &"visitor": $Visitor, &"apprentice": $ThievesDen/Apprentice,
			&"badger_guest": $Taproom/BadgerGuest, &"boar_guest": $Taproom/BoarGuest})
		talk.completed.connect(_conversation_done)
	hud.journal_requested.connect(toggle_journal)
	$CatLabel.hide()
	for id: StringName in OVERHEARD:
		var sign := Label3D.new()
		sign.text = "•••"
		sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sign.font_size = 42
		sign.modulate = Color("#ffdb9a")
		sign.hide()
		add_child(sign)
		invitations[id] = sign


func _add_cap(body: AnimalCharacter, tint: Color) -> void:
	var fabric := StandardMaterial3D.new()
	fabric.albedo_color = tint
	var anchor := body.visuals.get_node_or_null("Figure/Facing/CapAnchor") as Marker3D
	for index in 2:
		var mesh := CylinderMesh.new()
		mesh.bottom_radius = 0.32 if index == 0 else 0.23
		mesh.top_radius = mesh.bottom_radius if index == 0 else 0.16
		mesh.height = 0.06 if index == 0 else 0.19
		mesh.material = fabric
		var hat := MeshInstance3D.new()
		hat.mesh = mesh
		hat.position = Vector3(0, 1.50 + index * 0.12, 0)
		if anchor:
			hat.position.y = index * 0.12
			anchor.add_child(hat)
		elif body.body_id == &"secretary":
			body.visuals.add_child(hat)
		else:
			body.add_child(hat)


func _body(id: StringName) -> AnimalCharacter:
	return session.bodies[id]


func _spot(id: StringName) -> Vector3:
	return session.markers[id].global_position


func _near(first: Vector3, second: Vector3, radius := REACH) -> bool:
	return first.distance_squared_to(second) <= radius * radius


func _say(line: String, who: StringName = &"", seconds := 3.4) -> void:
	var id: StringName = session.possession.active_body_id if who == &"" else who
	var author: Node3D = ambient.cast.get(id)
	if not _audible(author):
		return
	remark = line
	remark_author = author
	remark_name = names[id]
	remark_left = seconds


func _room_at(point: Vector3) -> Node3D:
	for room: Node3D in [$Reception, $Taproom, $ThievesDen, $Workshop]:
		var local := room.to_local(point)
		if absf(local.x) <= 5.13 and absf(local.z) <= 4.12:
			if room == $Reception and local.y >= office.position.y - 0.55:
				return office
			return room
	return null


func _audible(node: Node3D) -> bool:
	if not is_instance_valid(node):
		return false
	var player: AnimalCharacter = session.possession.active_body
	return _near(player.global_position, node.global_position, 7.2) and _room_at(player.global_position) == _room_at(node.global_position)


func _near_direct() -> bool:
	if direct.topic == &"cat_main" and carrier != &"":
		return false
	return direct.topic != &"" and _audible(direct.anchor) and _near(session.possession.active_body.global_position, direct.anchor.global_position, LISTEN_RANGE)


func _group_distance(id: StringName, body: AnimalCharacter) -> float:
	var nearest := INF
	for role: StringName in ambient.participants[id]:
		var npc: Node3D = ambient.cast[role]
		if npc == body or not _audible(npc):
			return INF
		nearest = minf(nearest, npc.global_position.distance_to(body.global_position))
	return nearest


func _nearby_conversation(body: AnimalCharacter) -> StringName:
	if state != Event.FAIR or carrier != &"":
		return &""
	var nearest: StringName
	var best := INF
	for id: StringName in OVERHEARD:
		if clues.has(id):
			continue
		var distance := _group_distance(id, body)
		if distance <= TALK_RANGE and distance < best:
			nearest = id
			best = distance
	return nearest


func _anchor(id: StringName) -> Node3D:
	match id:
		&"cat_main": return $Cat
		&"audience": return _body(&"mayor")
		&"secretary_chat": return _body(&"secretary")
		&"transfer":
			return _body(carrier) if session.possession.active_body_id == &"raccoon" else _body(&"raccoon")
		&"rumour": return $Visitor
		&"tavern": return _body(&"master")
		&"den":
			return $ThievesDen/Apprentice
	return session.markers.get(id)


func _start_conversation(id: StringName) -> void:
	remark_left = 0
	var origin: Node3D = session.markers.get(id, _anchor(id))
	var facts := {}
	for known in clues:
		facts[known] = true
	var talk := ambient if id in OVERHEARD else direct
	talk.start(id, origin, facts)


func _conversation_done(id: StringName, heard_last_line: bool) -> void:
	if id == &"cat_main":
		heard_briefing = true
	if CLUES.has(id) and heard_last_line:
		clues[id] = CLUES[id]
	if id == &"audience":
		audience = true
		_body(&"mayor").can_be_possessed = true
		_carry(folder, _body(&"mayor"), Vector3(0.44, 0.87, -0.23))


func _carry(prop: Node3D, owner_body: AnimalCharacter, offset: Vector3) -> void:
	prop.reparent(owner_body, false)
	prop.position = offset
	prop.rotation_degrees = Vector3(-35, 0, -12)


func toggle_journal() -> void:
	if session.finished:
		return
	var open: bool = not hud.journal.visible
	hud.show_journal(open, "Przynieś kotu skarb.", clues)
	session.process_mode = Node.PROCESS_MODE_DISABLED if open else Node.PROCESS_MODE_INHERIT


func _process(delta: float) -> void:
	if session == null:
		return
	var active: AnimalCharacter = session.possession.active_body
	var feet := active.get_global_transform_interpolated().origin
	var local: Vector3 = $Reception.to_local(feet)
	var below_office := absf(local.x) < 5.45 and local.z > -5.2 and local.z < 4.3 and local.y < office.position.y - 1.0
	for panel in cutaway_panels:
		panel.update_view(session.camera_rig.global_position, feet, delta, below_office and office.is_ancestor_of(panel))
	for body: AnimalCharacter in session.bodies.values():
		var upstairs := office.to_local(body.global_position)
		body.visible = not (below_office and absf(upstairs.x) < 5.3 and absf(upstairs.z) < 4.3 and upstairs.y > -0.9)
	$Reception/StairGate.visible = not (active.body_id == &"mayor" or (active.body_id == &"secretary" and speech))

	var in_dialogue := _near_direct()
	var talk := direct if in_dialogue else ambient
	var camera: Camera3D = session.camera_rig
	var show_talk: bool = not talk.line.is_empty() and hud.speaker_in_frame(camera, talk.speaker)
	var who: Node3D = talk.speaker
	if not show_talk and not in_dialogue and (remark_left <= 0 or not hud.speaker_in_frame(camera, remark_author)):
		talk = direct
		# A pending reply belongs at the meeting point when the raccoon walks away.
		who = direct.anchor if direct.awaiting_choice else direct.speaker
		show_talk = not talk.line.is_empty() and hud.speaker_in_frame(camera, who)
	if not show_talk:
		who = remark_author
	var line := talk.line if show_talk else (remark if remark_left > 0 else "")
	var nameplate: String = names.get(talk.speaker_id, "") if show_talk else remark_name
	var listener: Node3D
	var listener_name := ""
	if show_talk and talk.topic in [&"tavern", &"secretary_chat"]:
		listener = talk.listener
		listener_name = names.get(talk.player.listener, "")
	hud.speech(camera, who, nameplate, line, in_dialogue and not direct.awaiting_choice, active, listener, listener_name)
	var swap: AnimalCharacter = session.possession.switch_target
	var target := _anchor(action) if action != &"" else null
	var verb := _prompt(action, active.body_id) if target else ""
	if in_dialogue:
		target = null
		verb = ""
	hud.hints(session.camera_rig, target, verb, swap, roles.get(swap.body_id, "") if swap else "")
	for id: StringName in invitations:
		var sign: Label3D = invitations[id]
		var npc := _anchor(id)
		sign.visible = not show_talk and ambient.topic != id and not clues.has(id) and carrier == &"" and _group_distance(id, active) <= 5.8 and state == Event.FAIR
		if sign.visible:
			sign.global_position = npc.global_position + Vector3.UP * 2.1


func _hearing_ambient() -> bool:
	return ambient.speaker != null and _group_distance(ambient.topic, session.possession.active_body) <= LISTEN_RANGE


func _on_switch(_previous: AnimalCharacter, current: AnimalCharacter) -> void:
	direct.cancel()
	if ambient.topic != &"" and current.body_id in ambient.participants[ambient.topic]:
		ambient.cancel()
	remark_left = 0
	# Once borrowed, a helper waits where the player leaves it for the next handoff.
	for member in routines:
		if member.body_id == current.body_id:
			routines.erase(member)
			break


func _physics_process(delta: float) -> void:
	if session == null or session.finished:
		return
	var active: AnimalCharacter = session.possession.active_body
	_tick_event(delta)
	_watch_carrier(delta)
	var in_dialogue := _near_direct()
	if in_dialogue:
		direct.tick(delta)
	if ambient.topic != &"":
		if not in_dialogue and _hearing_ambient():
			ambient.heard_line = true
		ambient.tick(delta)
	if remark_left > 0:
		remark_left = maxf(0, remark_left - delta)
	action = _nearest_action(active)
	if in_dialogue and direct.awaiting_choice:
		for index in 4:
			if Input.is_action_just_pressed("dialogue_reply_%d" % (index + 1)):
				direct.choose(index)
				break
	if Input.is_action_just_pressed(&"hand_item"):
		_transfer(active)
	elif Input.is_action_just_pressed(&"interact_item"):
		if in_dialogue:
			direct.advance()
		elif action != &"":
			_interact(action, active)
	if session.finished:
		return
	if direct.topic == &"" and not heard_briefing and active.body_id == &"raccoon" and carrier == &"" and state == Event.FAIR and _near(active.global_position, $Cat.global_position, TALK_RANGE):
		_start_conversation(&"cat_main")
	elif not in_dialogue and ambient.topic == &"" and remark_left <= 0:
		var nearby := _nearby_conversation(active)
		if nearby != &"":
			_start_conversation(nearby)
	_place_bell()
	var items := PackedStringArray()
	if carrier == active.body_id:
		items.append("Skarb")
	if flint_holder == active.body_id:
		items.append("Krzesiwo")
	if speech and folder.get_parent() == active:
		items.append("Przemowa")
	hud.identity(roles[active.body_id], HATS.get(active.body_id, Color("#b29ad9")), " · ".join(items), active.body_id != &"raccoon")


func _nearest_action(body: AnimalCharacter) -> StringName:
	if body.is_escorted:
		return &""
	var here := body.global_position
	if _can_transfer(body):
		return &"transfer"
	if body.body_id == &"secretary" and speech and not audience and _near(here, _body(&"mayor").global_position) and session.possession._has_clear_path(body, _body(&"mayor")):
		return &"audience"
	if carrier == &"" and _near(here, _spot(&"pedestal"), 1.8):
		if body.body_id in [&"mayor", &"thief"] or state == Event.ESCORT or _case_unattended():
			return &"pedestal"
	var nearest: StringName
	var best := REACH * REACH
	for id: StringName in ACTIONS:
		if not session.markers.has(id) or (id == &"house" and house_open):
			continue
		if id == &"flint" and flint_holder != &"":
			continue
		if id == &"hay" and (state != Event.FAIR or carrier != &""):
			continue
		if id == &"cat_main" and carrier == &"" and not heard_briefing and body.body_id == &"raccoon":
			continue
		var distance := here.distance_squared_to(_spot(id))
		if distance < best:
			if id in [&"flint", &"portrait"]:
				var room: Node3D = session.markers[id].get_parent()
				var local := room.to_local(here)
				if absf(local.x) > 5.0 or absf(local.z) > 4.1 or local.y > 2.8:
					continue
			best = distance
			nearest = id
	return nearest


func _prompt(action: StringName, actor: StringName) -> String:
	if action == &"":
		return ""
	var verb: String = ACTIONS[action]
	match action:
		&"portrait":
			if actor == &"secretary" and not speech:
				verb = "Zabierz teczkę z przemową"
		&"cat_main":
			if actor == &"raccoon" and carrier == actor:
				verb = "Oddaj kotu skarb"
	return ("V  " if action == &"transfer" else "X  ") + verb


func _interact(action: StringName, body: AnimalCharacter) -> void:
	var actor := body.body_id
	if action == &"audience":
		_start_conversation(action)
		return
	match action:
		&"transfer":
			_transfer(body)
		&"pedestal":
			_at_case(actor)
		&"portrait":
			if actor == &"secretary" and not speech:
				body.add_collision_exception_with(stair_barrier)
				speech = true
				_carry(folder, body, Vector3(0.37, 0.65, -0.22))
			else:
				clues[&"portrait"] = CLUES[&"portrait"]
				_say("To sekretarka w czerwonej czapce. Zostawiła kartkę: „Jestem w karczmie”.")
		&"stairs":
			if actor == &"mayor" or (actor == &"secretary" and speech):
				_say("Gabinet burmistrza.")
			else:
				_say("Wstęp dla sekretarki z teczką.")
		&"house":
			if house_open or actor in [&"master", &"thief"]:
				house_open = true
				$Workshop/LockedDoor.hide()
				$Workshop/LockedDoorBody/Shape.set_deferred("disabled", true)
				_say("Drzwi otwarte.")
			else:
				_say("Zamknięte.")
		&"flint":
			if flint_holder == &"":
				flint_holder = actor
				_carry(flint, body, Vector3(-0.4, 0.86, -0.25))
		&"hay":
			if state != Event.FAIR or carrier != &"" or flint_holder != actor:
				return
			state = Event.HAY_FIRE
			elapsed = 0
			fire.show()
			_say("Pożar przy karczmie!")
		&"cat_main":
			if actor == &"raccoon" and carrier == actor:
				session.record_fact(StringName("market." + String(route)))
				session.record_fact(&"exit.main")
				session.complete_attempt()
			elif carrier == &"":
				if actor == &"raccoon":
					_start_conversation(&"cat_main")
				else:
					_say("Czekam na szopa.", &"cat")
			else:
				_say("Szop ma mi przynieść skarb.", &"cat")


func _at_case(actor: StringName) -> void:
	if carrier != &"":
		_say("Postument jest pusty.")
	elif _case_unattended():
		_take(actor, &"hay_fire")
	elif state == Event.ESCORT:
		_take(actor, &"lockpick")
	elif actor == &"mayor" and state == Event.FAIR:
		_take(actor, &"mayor")
	elif actor == &"thief" and state == Event.FAIR:
		var thief := _body(&"thief")
		thief.is_escorted = true
		thief.can_be_possessed = false
		thief.set_ai_direction(Vector3.ZERO)
		state = Event.ESCORT
		elapsed = 0
		warned_return = false
		$Chime.play()
		_say("Odłóż wytrych. Idziesz z nami.", &"guard")
	else:
		_say("Zamknięte.")


func _take(actor: StringName, method: StringName) -> void:
	$Chime.play()
	carrier = actor
	route = method


func _can_transfer(body: AnimalCharacter) -> bool:
	if carrier == &"" or carrier == &"raccoon" or body.body_id not in [carrier, &"raccoon"]:
		return false
	var holder := _body(carrier)
	var raccoon := _body(&"raccoon")
	return _near(holder.global_position, raccoon.global_position) and session.possession._has_clear_path(holder, raccoon)


func _transfer(body: AnimalCharacter) -> bool:
	if not _can_transfer(body):
		return false
	carrier = &"raccoon"
	return true


func _place_bell() -> void:
	bell.visible = carrier == &"" or _body(carrier).visible
	if carrier != &"":
		bell.global_position = _body(carrier).global_position + Vector3(-0.45,0.84,-0.22)
	else:
		bell.global_position = bell_home


func _walk(id: StringName, target: Vector3, speed := 0.75) -> void:
	var body := _body(id)
	var direction := target - body.global_position
	direction.y = 0
	body.set_ai_direction(direction.normalized() * speed if direction.length() > 0.22 else Vector3.ZERO)


func _walk_routines(delta: float) -> void:
	fair_time += delta
	for member in routines:
		var id := member.body_id
		if id in [&"guard", &"deputy"] and state != Event.FAIR:
			continue
		if _body(id) in [ambient.speaker, ambient.listener, direct.speaker, direct.listener]:
			continue
		var step := floori(fair_time / 4.0) % member.routine_stops.size()
		var target := _spot(member.routine_stops[step])
		if id == &"guard" and _body(id).position.x < 1.9 and _body(id).position.z < 1.5:
			target = _spot(&"west_watch")
		_walk(id, target, 0.43)


func _tick_event(delta: float) -> void:
	elapsed += delta
	_walk_routines(delta)
	match state:
		Event.ESCORT:
			var cage := _spot(&"cage")
			var thief := _body(&"thief")
			var offset := thief.global_position - _spot(&"pedestal")
			var target := cage
			if offset.x > -1.25 and absf(offset.z) < 1.9:
				target = thief.global_position + Vector3(0, 0, 2.1 if offset.z > 0 else -2.1)
			_walk(&"thief", target)
			if elapsed < 2.2:
				_walk(&"guard", Vector3(1.5,0,-2.6))
			else:
				_walk(&"guard", cage + Vector3(1.15,0,-1.3))
			_walk(&"deputy", cage + Vector3(-1.45,0,-0.6))
			if elapsed >= ESCORT_SECONDS - 3:
				if not warned_return:
					warned_return = true
					_say("Wracam do gabloty!", &"deputy")
				_walk(&"deputy", _spot(&"deputy"))
			if elapsed >= ESCORT_SECONDS:
				thief.set_ai_direction(Vector3.ZERO)
				thief.is_escorted = false
				thief.can_be_possessed = true
				state = Event.FAIR
				if carrier == &"":
					_say("Zamek sprawdzony!", &"deputy")
		Event.HAY_FIRE:
			_walk_fire_guards(false)
			fire.scale.y = 1.0 + 0.055 * sin(elapsed * 7.0)
			if elapsed >= FIRE_SECONDS:
				fire.hide()
				state = Event.GUARDS_RETURN
				elapsed = 0
				_say("Ugaszone! Wracamy do gabloty.", &"deputy")
		Event.GUARDS_RETURN:
			_walk_fire_guards(true)
			if _near(_body(&"guard").global_position, _spot(&"guard"), 1.0) and _near(_body(&"deputy").global_position, _spot(&"deputy"), 1.0):
				state = Event.FAIR
	var opened := state == Event.ESCORT or _case_unattended() or carrier != &""
	lid.position.y = move_toward(lid.position.y, 2.22 if opened else 1.17, delta * 3)


func _case_unattended() -> bool:
	if state not in [Event.HAY_FIRE, Event.GUARDS_RETURN]:
		return false
	var case_position := _spot(&"pedestal")
	return not _near(_body(&"guard").global_position, case_position, GUARD_CLEARANCE) and not _near(_body(&"deputy").global_position, case_position, GUARD_CLEARANCE)


func _walk_fire_guards(returning: bool) -> void:
	var guard := _body(&"guard")
	var target: Vector3 = _spot(&"guard") if returning else $HayStore/GuardSpot.global_position
	# Route the far guard around the north side of the solid display.
	var corner := _spot(&"guard") + Vector3(0, 0, 3.1)
	if (not returning and guard.global_position.x > 1.0 and guard.global_position.z < corner.z - 0.25) or (returning and guard.global_position.x < corner.x - 0.25):
		target = corner
	_walk(&"guard", target, 1.0)
	_walk(&"deputy", _spot(&"deputy") if returning else $HayStore/DeputySpot.global_position, 1.0)


func _watch_carrier(delta: float) -> void:
	if carrier == &"" or carrier == &"mayor" or state not in [Event.FAIR, Event.GUARDS_RETURN]:
		guard_notice = 0
		return
	var here := _body(carrier).global_position
	if not (_near(here, _body(&"guard").global_position, 2.15) or _near(here, _body(&"deputy").global_position, 2.15)):
		guard_notice = 0
		return
	var nearby_guard := &"guard" if _near(here, _body(&"guard").global_position, 2.15) else &"deputy"
	if guard_notice == 0:
		_say("Stój! Skąd masz ten skarb?", nearby_guard, 2.0)
	guard_notice += delta
	if guard_notice >= 1.7:
		carrier = &""
		route = &""
		guard_notice = 0
		_say("Skarb wraca pod szkło.", nearby_guard)
