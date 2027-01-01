extends "res://scenes/heists/board_preview.gd"
## Local rules for the festival. The session owns the cast, possession and campaign result.

const OcclusionPanel := preload("res://scenes/heists/market/occlusion_panel.gd")
enum Event { FAIR, ESCORT, HAY_FIRE, GUARDS_RETURN }
const Security := preload("res://scenes/heists/market/market_security.gd")
const REACH := 2.05
const TALK_RANGE := 2.9
const LISTEN_RANGE := 4.3
const OVERHEARD := [&"rumour", &"den", &"tavern", &"secretary_chat"]
const ESCORT_SECONDS := 17.0
const FIRE_SECONDS := 20.0
const GUARD_CLEARANCE := 5.0
const OFFENCES := {&"den_door": 1, &"house": 1, &"hay": 2, &"pedestal": 3}
const ROLE_COLORS := {
	&"thief": Color("#ed83ae"), &"master": Color("#ffc64f"),
	&"secretary": Color("#dc555d"), &"mayor": Color("#5ba16c"),
	&"guard": Color("#598bce"), &"deputy": Color("#598bce"),
	&"hall_guard": Color("#598bce"), &"hall_deputy": Color("#598bce"),
}
const PLACES := [&"pedestal", &"cat_main", &"portrait", &"stairs", &"office_exit", &"office_entry",
	&"house", &"workshop_exit", &"workshop_entry", &"flint", &"hay", &"cage", &"tavern", &"den", &"rumour",
	&"hall_door", &"hall_exit", &"inn_door", &"inn_exit", &"den_door", &"den_exit", &"den_return", &"back_exit", &"back_exit_right"]
const Dialogue := preload("res://scenes/heists/market/market_dialogue.gd")
const CLUES := {
	&"rumour": "Burmistrz ma klucz do gabloty. Szukaj go w ratuszu.",
	&"portrait": "Wiewiórka z plakatu to sekretarka burmistrza. Może wejść na II piętro. Znajdę ją w karczmie.",
	&"secretary_chat": "Sekretarka może wejść do gabinetu burmistrza. Na jej biurku leży przemowa.",
	&"den": "Lis z piwnicy ma wytrych. Gdy straż odprowadzi go do klatki, inne zwierzę może zabrać diament.",
	&"tavern": "Bóbr trzyma krzesiwo w domu. Kowal ma młotek. Pożar siana odciągnąłby straż.",
	&"hatch": "Właz za szynkwasem prowadzi do piwnicy. Karczmarz ma klucz, kowal może rozbić zamek.",
}
const ACTIONS := {
	&"pedestal": "Obejrzyj gablotę", &"cat_main": "Porozmawiaj z kotem", &"portrait": "Obejrzyj plakat",
	&"stairs": "Przeczytaj zasady wstępu", &"house": "Otwórz drzwi",
	&"flint": "Weź krzesiwo", &"hay": "Obejrzyj skład siana",
	&"den_door": "Obejrzyj właz", &"den_exit": "Wróć do karczmy",
	&"audience": "Wręcz przemowę", &"transfer": "Przekaż diament szopowi",
}
var security := Security.new()
var hatch_open := false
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
var names := {&"cat": "Kot", &"visitor": "Gość", &"boar_guest": "Dzik", &"apprentice": "Wspólnik"}
var remark := ""
var remark_author: Node3D
var remark_name := ""
var remark_left := 0.0
var warned_return := false
var action: StringName
var invitations := {}
@onready var folder: MeshInstance3D = $Reception/Desk/Speech
@onready var flint: MeshInstance3D = $Workshop/Flint
@onready var flint_home := flint.transform
var diamond_home: Vector3
var roles := {}
var routines: Array[PawCharacter] = []
var fair_time := 0.0
var cutaway_panels: Array[OcclusionPanel] = []
@onready var office: Node3D = $Reception/Office

@onready var diamond: Node3D = $Bell
@onready var visitor_home: Vector3 = $Visitor.global_position
@onready var fire: Node3D = $HayStore/Fire
@onready var lid: Node3D = $Case/Lid
@onready var hud = $HUD/Interface


func _ready() -> void:
	# Sample the moving camera after CameraRig has updated for this render frame.
	process_priority = 1
	super()


func required_markers() -> Array:
	return PLACES


func control_help() -> String:
	return "WASD / strzałki   Ruch      Spacja   Skok\nE   Przejmij zwierzę     Z   Wróć do szopa\nX   Akcja lub dalszy ciąg rozmowy     1–3   Odpowiedź\nV   Przekaż diament szopowi     J   Notes\nPodejdź do rozmówców, by podsłuchać ich plan.\nKażde zwierzę ma własne podejrzenia. Przy 3/3 strażnik, który je zobaczy, aresztuje je. Schwytanie szopa kończy próbę."


func configure_session(active_session: Node) -> void:
	session = active_session
	diamond_home = diamond.global_position
	session.camera_rig.camera_offset = Vector3(0, 18, -23)
	session.camera_rig.fov = 35
	for member: PawCharacter in session.definition.cast:
		roles[member.body_id] = member.role.display_name
		_body(member.body_id).get_node("RoleBadge").hide()
		if not member.routine_stops.is_empty():
			routines.append(member)
	session.possession.body_changed.connect(_on_switch)
	$Taproom/Hammer.reparent(_body(&"smith"), false)
	security.notice.connect(hud.notice)
	security.arrested.connect(_on_arrest)
	security.setup(self)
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
			&"boar_guest": $Taproom/BoarGuest})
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
		if npc == body or not _audible(npc) or (npc is AnimalCharacter and security.busy(role)):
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
		_carry(folder, _body(&"mayor"), Vector3(0.44, 0.87, -0.23))


func _carry(prop: Node3D, owner_body: AnimalCharacter, offset: Vector3) -> void:
	prop.reparent(owner_body, false)
	prop.position = offset
	prop.rotation_degrees = Vector3(-35, 0, -12)


func toggle_journal() -> void:
	if session.finished:
		return
	var open: bool = not hud.journal.visible
	var objective := "Dostarcz diament kotu przy wózku jako szop."
	if carrier == &"raccoon":
		objective = "Podejdź do kota przy wózku na południu rynku i oddaj diament (X)."
	elif carrier != &"":
		objective = "Diament ma %s. Zbliż się do szopa i przekaż mu kamień (V)." % roles[carrier]
	var entries := clues.duplicate()
	for id in session.bodies:
		if security.points(id) > 0:
			entries[id] = "%s  ·  Podejrzenie %d/3" % [roles[id], security.points(id)]
	hud.show_journal(open, objective, entries)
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
	var swap_text := ""
	if swap:
		swap_text = "E  Przejmij · %s" % roles[swap.body_id]
		if security.points(swap.body_id) > 0:
			swap_text += " · %d/3" % security.points(swap.body_id)
	else:
		swap = security.blocked_target()
		if swap:
			swap_text = "%s · przejęcie zablokowane" % roles[swap.body_id]
	hud.hints(session.camera_rig, target, verb, swap, swap_text)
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
		if member.body_id == current.body_id and current.body_id not in [&"guard", &"deputy"]:
			routines.erase(member)
			break


func _physics_process(delta: float) -> void:
	if session == null or session.finished:
		return
	_tick_event(delta)
	security.tick(delta)
	if session.finished:
		return
	var active: AnimalCharacter = session.possession.active_body
	if ambient.topic != &"":
		for id: StringName in ambient.participants[ambient.topic]:
			if session.bodies.has(id) and security.busy(id):
				ambient.cancel()
				break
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
	if active.is_escorted or active.detained:
		direct.cancel()
	elif Input.is_action_just_pressed(&"hand_item"):
		_transfer(active)
	elif Input.is_action_just_pressed(&"interact_item"):
		if in_dialogue:
			direct.advance()
		elif action != &"":
			_interact(action, active)
	if session.finished:
		return
	if not active.is_escorted and direct.topic == &"" and not heard_briefing and active.body_id == &"raccoon" and carrier == &"" and state == Event.FAIR and _near(active.global_position, $Cat.global_position, TALK_RANGE):
		_start_conversation(&"cat_main")
	elif not in_dialogue and ambient.topic == &"" and remark_left <= 0:
		var nearby := _nearby_conversation(active)
		if nearby != &"":
			_start_conversation(nearby)
	_place_diamond()
	var items := PackedStringArray()
	if carrier == active.body_id:
		items.append("Diament")
	if flint_holder == active.body_id:
		items.append("Krzesiwo")
	if active.body_id == &"smith":
		items.append("Młotek")
	elif active.body_id == &"thief":
		items.append("Wytrych")
	if speech and folder.get_parent() == active:
		items.append("Przemowa")
	hud.identity(roles[active.body_id], ROLE_COLORS.get(active.body_id, Color("#b29ad9")), " · ".join(items), active.body_id != &"raccoon")
	var countdown := ""
	if state == Event.ESCORT:
		countdown = "Gablota otwarta · %d s" % ceili(ESCORT_SECONDS - elapsed)
	elif state == Event.HAY_FIRE:
		countdown = "Pożar · %d s" % ceili(FIRE_SECONDS - elapsed)
	elif state == Event.GUARDS_RETURN:
		countdown = "Straż wraca"
	hud.watch(security.points(active.body_id), security.status(active.body_id), countdown, delta)


func _nearest_action(body: AnimalCharacter) -> StringName:
	if body.is_escorted or body.detained:
		return &""
	var here := body.global_position
	if _can_transfer(body):
		return &"transfer"
	if body.body_id == &"secretary" and speech and not audience and _near(here, _body(&"mayor").global_position) and session.possession._has_clear_path(body, _body(&"mayor")):
		return &"audience"
	if carrier == &"" and _near(here, _spot(&"pedestal"), 1.8):
		return &"pedestal"
	var nearest: StringName
	var best := REACH * REACH
	for id: StringName in ACTIONS:
		if not session.markers.has(id) or (id == &"house" and house_open):
			continue
		if id == &"den_door" and (_room_at(here) != $Taproom or $Taproom.to_local(here).z <= 1.3):
			continue
		if id == &"den_exit" and _room_at(here) != $ThievesDen:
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
	var risk := false
	match action:
		&"portrait":
			if actor == &"secretary" and not speech:
				verb = "Zabierz teczkę (opcjonalnie)"
		&"cat_main":
			if actor == &"raccoon" and carrier == actor:
				verb = "Oddaj kotu diament"
		&"den_door":
			if hatch_open:
				verb = "Zejdź do piwnicy"
			elif actor == &"innkeeper":
				verb = "Otwórz właz i zejdź"
			elif actor == &"smith":
				verb = "Rozbij właz młotkiem"
				risk = true
		&"house":
			if actor == &"thief":
				verb = "Otwórz dom wytrychem"
				risk = true
		&"hay":
			if actor == flint_holder:
				verb = "Podpal siano"
				risk = true
		&"pedestal":
			if actor == &"mayor" or state == Event.ESCORT:
				verb = "Zabierz diament"
			elif actor in [&"thief", &"smith"] and _case_unattended():
				verb = "Użyj wytrycha" if actor == &"thief" else "Rozbij szkło"
				risk = true
			elif actor == &"thief" and state == Event.FAIR:
				verb = "Użyj wytrycha"
				risk = true
	if risk:
		verb += "  ·  świadek +%d" % OFFENCES[action]
	return ("V  " if action == &"transfer" else "X  ") + verb


func _travel(body: AnimalCharacter, destination: StringName) -> void:
	body.global_position = _spot(destination)
	body.velocity = Vector3.ZERO
	body.reset_physics_interpolation()
	if body == session.possession.active_body:
		session.camera_rig.global_position = body.global_position + session.camera_rig.camera_offset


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
				speech = true
				_carry(folder, body, Vector3(0.37, 0.65, -0.22))
			else:
				clues[&"portrait"] = CLUES[&"portrait"]
				_say("Tylko wiewiórka z plakatu może wejść do gabinetu. A na odwrocie… „Jestem w karczmie”.")
		&"stairs":
			_say("II piętro tylko dla burmistrza i sekretarki. Straż pilnuje też schodów.")
		&"den_door":
			clues[&"hatch"] = CLUES[&"hatch"]
			if not hatch_open:
				if actor not in [&"innkeeper", &"smith"]:
					_say("Zamknięte. Klucz ma karczmarz. Młotek też by się przydał.")
					return
				hatch_open = true
				$Taproom/Hatch/Lid.hide()
				if actor == &"smith":
					security.offence(actor, OFFENCES[action])
					if body.is_escorted or body.detained:
						return
			_travel(body, &"den_exit")
		&"den_exit":
			_travel(body, &"den_return" if actor in [&"thief", &"innkeeper"] else &"back_exit")
		&"house":
			if house_open or actor in [&"master", &"thief"]:
				house_open = true
				$Workshop/LockedDoor.hide()
				$Workshop/LockedDoorBody/Shape.set_deferred("disabled", true)
				_say("Drzwi otwarte.")
				if actor == &"thief":
					security.offence(actor, OFFENCES[action])
			else:
				_say("Zamknięte.")
		&"flint":
			if flint_holder == &"":
				flint_holder = actor
				_carry(flint, body, Vector3(-0.4, 0.86, -0.25))
		&"hay":
			if state != Event.FAIR or carrier != &"" or flint_holder != actor:
				return
			security.offence(actor, OFFENCES[action])
			if ambient.topic == &"rumour":
				ambient.cancel()
			state = Event.HAY_FIRE
			elapsed = 0
			fire.show()
			_say("Pożar! Straż biegnie do składu siana!")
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
				_say("Szop ma mi przynieść diament.", &"cat")


func _at_case(actor: StringName) -> void:
	if carrier != &"":
		return
	if actor == &"mayor":
		_take(actor, &"mayor")
	elif state == Event.ESCORT:
		_take(actor, &"lockpick")
	elif actor in [&"thief", &"smith"]:
		if _case_unattended():
			_take(actor, &"hay_fire")
			security.offence(actor, OFFENCES[&"pedestal"])
		elif state != Event.FAIR:
			_say("Straż jest za blisko. Muszę zaczekać, aż odejdzie.")
		elif actor == &"smith":
			_say("Zobaczą każdy ruch młotka. Trzeba odciągnąć straż od gabloty.")
		else:
			# Opening and taking are separate actions while the guards are on duty.
			state = Event.ESCORT
			elapsed = 0
			warned_return = false
			if not security.offence(actor, OFFENCES[&"pedestal"]):
				_say("Otwarte! Teraz diament.")
	else:
		_say("Pod szkłem. Potrzebuję klucza, wytrycha albo młotka.")


func _on_arrest(id: StringName) -> void:
	if carrier == id:
		carrier = &""
		route = &""
		guard_notice = 0
		hud.notice("Straż odzyskała diament. Znów jest w gablocie.")
	if flint_holder == id:
		flint_holder = &""
		flint.reparent($Workshop, false)
		flint.transform = flint_home


func _take(actor: StringName, method: StringName) -> void:
	carrier = actor
	route = method


func _can_transfer(body: AnimalCharacter) -> bool:
	if carrier == &"" or carrier == &"raccoon" or body.body_id not in [carrier, &"raccoon"]:
		return false
	var holder := _body(carrier)
	var raccoon := _body(&"raccoon")
	if holder.is_escorted or holder.detained or raccoon.is_escorted or raccoon.detained:
		return false
	return _near(holder.global_position, raccoon.global_position) and session.possession._has_clear_path(holder, raccoon)


func _transfer(body: AnimalCharacter) -> bool:
	if not _can_transfer(body):
		return false
	carrier = &"raccoon"
	return true


func _place_diamond() -> void:
	diamond.visible = carrier == &"" or _body(carrier).visible
	if carrier != &"":
		diamond.global_position = _body(carrier).global_position + Vector3(-0.45,0.84,-0.22)
	else:
		diamond.global_position = diamond_home


func _walk(id: StringName, target: Vector3, speed := 0.75) -> void:
	var body := _body(id)
	if body.is_active_player or security.busy(id) or body.detained:
		return
	var direction := target - body.global_position
	direction.y = 0
	body.set_ai_direction(direction.normalized() * speed if direction.length() > 0.22 else Vector3.ZERO)


func _walk_routines(delta: float) -> void:
	fair_time += delta
	for member in routines:
		var id := member.body_id
		if security.busy(id) or _body(id).is_active_player:
			continue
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
	# The tourist leaves the display to watch the fire, just like the patrol.
	var crowd: Vector3 = $HayStore/GuardSpot.global_position + Vector3(1.5, 0, -2.0)
	var destination := crowd if state == Event.HAY_FIRE else visitor_home
	$Visitor.global_position = $Visitor.global_position.move_toward(destination, delta * 3.2)
	match state:
		Event.ESCORT:
			if elapsed >= ESCORT_SECONDS - 3.0:
				if not warned_return:
					warned_return = true
					hud.notice("Straż wraca do gabloty!")
				var guard := _body(&"guard")
				_walk(&"guard", Vector3(1.5, 0, -2.6) if guard.global_position.x < 1.3 else _spot(&"guard"), 1.0)
				_walk(&"deputy", _spot(&"deputy"), 1.0)
			if elapsed >= ESCORT_SECONDS:
				state = Event.FAIR
				if carrier == &"":
					hud.notice("Straż zamknęła gablotę.")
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
			if elapsed >= 10.0 or (_near(_body(&"guard").global_position, _spot(&"guard"), 1.0) and _near(_body(&"deputy").global_position, _spot(&"deputy"), 1.0)):
				state = Event.FAIR
	var opened := state == Event.ESCORT or carrier != &""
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
	var nearby_guard: StringName
	for id in [&"guard", &"deputy"]:
		var guard := _body(id)
		if not guard.is_active_player and not security.busy(id) and id != carrier \
				and _near(_body(carrier).global_position, guard.global_position, 2.15) \
				and session.possession._has_clear_path(_body(carrier), guard):
			nearby_guard = id
			break
	if nearby_guard == &"":
		guard_notice = 0
		return
	if guard_notice == 0:
		_say("Stój! Skąd masz ten skarb?", nearby_guard, 2.0)
	guard_notice += delta
	if guard_notice >= 1.7:
		carrier = &""
		route = &""
		guard_notice = 0
		_say("Skarb wraca pod szkło.", nearby_guard)
