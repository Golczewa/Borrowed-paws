class_name PawLootSystem
extends Node3D

const Registry := preload("res://scripts/items/loot_registry.gd")
const Bell := preload("res://scenes/items/loot_bell.tscn")
const Cat := preload("res://scenes/items/collector_cat.tscn")
const Chest := preload("res://scenes/items/loot_container.tscn")
const Pedestal := preload("res://scenes/items/exhibit_pedestal.tscn")
const Hud := preload("res://scenes/items/loot_hud.tscn")
const INTERACTION_RANGE := 1.9
const HANDOFF_RANGE := 1.8
const SOLID := 1
const FLOOR := 1 << 20
const WORLD := &"world"
const EVIDENCE := &"evidence"
const STASH_NAMES := {
	&"stash": "Skrzynia",
	&"prepared_stash": "Skrzynia od kota",
	EVIDENCE: "Dowody",
}

var registry := Registry.new()
var cat_marker_id: StringName
var _session: Node3D
var _loot_id: StringName
var _loot_name: String
var _exhibit: Registry.Location
var _display_case: PawDisplayCase
var _visual: Node3D
var _cat: Node3D
var _cat_caption: Label3D
var _item_caption: Label3D
var _containers: Dictionary[StringName, Node3D]
var _reservations: Dictionary[StringName, AnimalCharacter]
var _hud: CanvasLayer
var _notice: String
var _notice_time: float
var _drop_shape := SphereShape3D.new()
var _display := PackedStringArray()


func configure(session: Node3D) -> void:
	_session = session
	_loot_id = session.definition.loot_id
	_loot_name = session.definition.loot_name
	if _loot_id == &"":
		return
	if _loot_name.is_empty():
		_loot_name = String(_loot_id)
	cat_marker_id = &"cat_side" if session.prep_id == &"side" else &"cat_main"
	for id in [&"pedestal", EVIDENCE, cat_marker_id]:
		if not session.markers.has(id):
			push_error("Łup %s wymaga markera %s." % [_loot_id, id])
			return
	var prefab: PackedScene = session.definition.loot_scene
	var instance: Node = prefab.instantiate() if prefab != null else Bell.instantiate()
	_visual = instance as Node3D
	if _visual == null:
		instance.free()
		push_error("Scena łupu %s wymaga korzenia Node3D." % _loot_id)
		return
	add_child(_visual)
	_visual.top_level = true
	var rest: Marker3D
	for display_case: PawDisplayCase in get_tree().get_nodes_in_group(&"paw_display_case"):
		if session.board.is_ancestor_of(display_case):
			_display_case = display_case
			break
	if _display_case != null:
		_display_case.configure(session.bodies)
		_display_case.latch_broken.connect(_on_latch_broken)
		rest = _display_case.item_rest
	else:
		var pedestal := _place(Pedestal, &"pedestal")
		rest = pedestal.get_node("ItemRest") as Marker3D
	registry.register_world(_loot_id, rest.global_transform)
	_exhibit = registry.location_of(_loot_id)
	_item_caption = _caption(_visual, _loot_name, 0.72)
	_sync_loot_view(null)
	registry.moved.connect(_on_moved)
	for id in STASH_NAMES:
		if session.markers.has(id) and (id != &"prepared_stash" or session.prep_id == &"crate"):
			var container := _place(Chest, id)
			_containers[id] = container
			_caption(container, STASH_NAMES[id], 1.1)
	_cat = _place(Cat, cat_marker_id)
	_cat_caption = _caption(_cat, "Kot · Odbiór", 2.35)
	_drop_shape.radius = 0.34
	_hud = Hud.instantiate()
	add_child(_hud)
	session.social.confiscate.connect(confiscate)
	session.orders.order_changed.connect(_on_order_changed)


func pickup(body: AnimalCharacter, container_id: StringName = &"") -> String:
	if not _can_handle(body):
		return "Kontrola uniemożliwia podniesienie."
	var source: Registry.Location = registry.location_of(_loot_id)
	if source == null:
		return "Brak łupu."
	var point: Vector3
	if container_id != &"":
		if not _containers.has(container_id) or source.place != Registry.Place.CONTAINER or source.owner != container_id:
			return "Skrzynia jest pusta."
		if not _container_available(container_id, body):
			return "Skrzynia jest zajęta albo poza dostępną strefą."
		point = _container_point(container_id)
	else:
		if source.place != Registry.Place.WORLD:
			return "Łup jest już u kogoś."
		if _reservations.get(WORLD, body) != body:
			return "Pomocnik jest w drodze po łup."
		point = source.world_transform.origin + Vector3.UP * 0.22
		if source == _exhibit:
			var denial := _exhibit_denial(body, point)
			if not denial.is_empty():
				return denial
	if not _can_reach(body, point, INTERACTION_RANGE, _containers.get(container_id)):
		return "Podejdź do łupu."
	if not registry.transfer(_loot_id, source, Registry.Location.new(Registry.Place.BODY, body.body_id)):
		return "Nie udało się podnieść łupu. Sprawdź, czy masz wolne ręce."
	if source == _exhibit and _display_case != null and not _display_case.is_broken:
		_session.record_fact(&"case_opened_quietly")
	if container_id == EVIDENCE:
		_session.record_fact(&"recovered")
	_observe(&"reveal" if container_id != &"" else (&"theft" if source == _exhibit else &"carry"), body, point)
	return ""


func store(body: AnimalCharacter, container_id: StringName) -> String:
	if not _can_handle(body) or not _containers.has(container_id) or container_id == EVIDENCE:
		return "Tutaj nie można schować łupu."
	var source := _carried_location(body)
	if source == null:
		return "Masz wolne ręce."
	if not _container_available(container_id, body):
		return "Skrzynia jest zajęta albo poza dostępną strefą."
	var point := _container_point(container_id)
	if not _can_reach(body, point, INTERACTION_RANGE, _containers[container_id]):
		return "Podejdź do skrzyni."
	if not registry.transfer(_loot_id, source, Registry.Location.new(Registry.Place.CONTAINER, container_id)):
		return "Skrzynia jest już zajęta."
	_session.record_fact(&"stashed")
	_observe(&"stash", body, point)
	return ""


func give(body: AnimalCharacter, receiver: AnimalCharacter) -> String:
	if not _can_handle(body) or not _can_handle(receiver) or not body.is_active_player or body == receiver:
		return "Przekazanie wymaga dwóch wolnych gospodarzy."
	var source := _carried_location(body)
	if source == null:
		return "Masz wolne ręce."
	var point := receiver.global_position + Vector3.UP * 0.75
	if not _can_reach(body, point, HANDOFF_RANGE):
		return "Podejdź do odbiorcy."
	if not registry.transfer(_loot_id, source, Registry.Location.new(Registry.Place.BODY, receiver.body_id)):
		return "Odbiorca nie ma wolnych rąk."
	_session.record_fact(&"handoff")
	_observe(&"transfer", body, point)
	return ""


func drop(body: AnimalCharacter) -> String:
	if not _can_handle(body) or not body.is_active_player:
		return "Nie możesz teraz upuścić łupu."
	var source := _carried_location(body)
	if source == null:
		return "Masz wolne ręce."
	var point := _find_drop_point(body)
	if not point.is_finite():
		return "Brakuje wolnego miejsca na podłożu."
	if not registry.transfer(_loot_id, source, Registry.Location.new(
		Registry.Place.WORLD, &"", Transform3D(Basis.IDENTITY, point)
	)):
		return "Łup zmienił właściciela."
	_observe(&"drop", body, point)
	return ""


func confiscate(body: AnimalCharacter) -> void:
	if not _containers.has(EVIDENCE) or _session.finished:
		return
	var source := _carried_location(body)
	if source != null and registry.transfer(_loot_id, source, Registry.Location.new(Registry.Place.CONTAINER, EVIDENCE)):
		_session.record_fact(&"confiscated")
		_show_notice("Skrzynia dowodów · %s" % _loot_name)


func deliver(body: AnimalCharacter) -> String:
	if _cat == null:
		return "Brak punktu odbioru."
	if not _can_handle(body) or body != _session.possession.active_body or body.body_id != _session.definition.starting_body:
		return "Kot przyjmuje łup od aktywnego szopa."
	if not _can_reach(body, _cat_point()):
		return "Podejdź do kota."
	var source := _carried_location(body)
	if source == null:
		return "Kot czeka na łup. Przynieś go albo odbierz od pomocnika."
	if not _exit_open():
		return "Odbiór wstrzymany. Odciągnij strażnika lub poczekaj na koniec kontroli."
	if not registry.transfer(_loot_id, source, Registry.Location.new(Registry.Place.DELIVERED, &"collector_cat")):
		return "Kot już przyjął łup."
	_session.record_fact(&"delivered_side" if cat_marker_id == &"cat_side" else &"delivered_main")
	_session.complete_attempt()
	return ""


func preview_transport(body: AnimalCharacter, destination: StringName) -> bool:
	if not _can_handle(body) or body.body_id == _session.definition.starting_body:
		_show_notice("Przejmij pomocnika, żeby zlecić transport.")
		return false
	if not _containers.has(destination) or destination == EVIDENCE:
		_show_notice("Wskaż otwartą skrytkę.")
		return false
	var source: Registry.Location = registry.location_of(_loot_id)
	if source == null:
		return false
	var carrying := source.place == Registry.Place.BODY and source.owner == body.body_id
	if (source.place == Registry.Place.BODY and not carrying) or source.place == Registry.Place.DELIVERED:
		_show_notice("Łup jest u innego gospodarza lub trafił już do kota.")
		return false
	if source.place == Registry.Place.CONTAINER and source.owner == destination:
		_show_notice("Łup jest już w tej skrytce.")
		return false
	if source == _exhibit and _display_case != null and not _display_case.is_open:
		_show_notice("Przytrzymaj pedał, zanim zlecisz wyjęcie dzwonu.")
		return false
	var steps: Array = []
	var destination_center := _containers[destination].global_position
	var from := body.global_position
	if not carrying:
		var center := source.world_transform.origin
		if source.place == Registry.Place.CONTAINER:
			center = _containers[source.owner].global_position
		var use_display_approach := source == _exhibit and _display_case != null
		var collect_at := _display_case.pickup_approach.global_position if use_display_approach else _approach(body, from, center)
		steps.append(collect_at)
		from = collect_at
	steps.append(_approach(body, from, destination_center))
	var validate := func(index: int) -> String:
		return _validate_transport(body, source, destination, index == 0 and not carrying)
	var effect := func(index: int) -> String:
		if index == 0 and not carrying:
			return pickup(body, source.owner if source.place == Registry.Place.CONTAINER else &"")
		return store(body, destination)
	return _session.orders.preview_task(body, "Przenieś · %s" % STASH_NAMES[destination], steps, effect, validate)


func _validate_transport(
	body: AnimalCharacter,
	source: Registry.Location,
	destination: StringName,
	collecting: bool,
) -> String:
	if not _can_handle(body):
		return "Kontrola przerwała transport."
	if registry.held_by(Registry.Place.CONTAINER, destination) != &"" or not _container_available(destination, body):
		return "Miejsce odkładania jest zajęte albo niedostępne."
	if collecting:
		if registry.location_of(_loot_id) != source:
			return "Łup zmienił położenie."
		if source == _exhibit and _display_case != null and not _display_case.is_open:
			return "Pedał został zwolniony. Gablota się zamknęła."
		if source.place == Registry.Place.CONTAINER:
			if not _container_available(source.owner, body):
				return "Skrzynia z łupem jest zajęta albo niedostępna."
			_reservations[source.owner] = body
		elif _reservations.get(WORLD, body) == body:
			_reservations[WORLD] = body
		else:
			return "Inny pomocnik jest w drodze po łup."
	elif _carried_location(body) == null:
		return "Wykonawca stracił łup."
	_reservations[destination] = body
	return ""


func _on_order_changed(body: AnimalCharacter, status: StringName, _reason: String) -> void:
	if status == &"moving":
		return
	for id in _reservations.keys():
		if _reservations[id] == body:
			_reservations.erase(id)


func _on_latch_broken(body: AnimalCharacter) -> void:
	_session.record_fact(&"case_smashed")
	_session.social.trigger_display_alarm(body, _display_case.global_position)
	_show_notice("Zatrzask rozbity. Alarm zamknął krótką drogę powrotną.")


func _physics_process(delta: float) -> void:
	if _hud == null or _session.finished:
		return
	_notice_time = maxf(0.0, _notice_time - delta)
	var active: AnimalCharacter = _session.possession.active_body
	if active == null:
		return
	if not active.detained:
		_read_input(active)
	if _session.finished:
		return
	var state := registry.location_of(_loot_id)
	if state.place == Registry.Place.BODY:
		var carrier: AnimalCharacter = _session.bodies[state.owner]
		_observe(&"carry", carrier, _visual.global_position + Vector3.UP * 0.22)
	_update_hud(active, state)


func _read_input(active: AnimalCharacter) -> void:
	if Input.is_action_just_pressed(&"interact_item"):
		_show_notice(_interact(active))
	elif Input.is_action_just_pressed(&"drop_item"):
		_show_notice(drop(active))
	elif Input.is_action_just_pressed(&"hand_item"):
		var receiver := _nearest_receiver(active)
		_show_notice(give(active, receiver) if receiver != null else "Brak odbiorcy w zasięgu.")
	elif Input.is_action_just_pressed(&"carry_order"):
		var destination := _transport_destination(active)
		if destination != &"":
			preview_transport(active, destination)
		else:
			_show_notice("Brak skrytki na trasie.")


func _interact(body: AnimalCharacter) -> String:
	var target := _interaction_target(body)
	if target == cat_marker_id:
		return deliver(body)
	if target == WORLD:
		return pickup(body)
	if _containers.has(target):
		return store(body, target) if _carried_location(body) != null else pickup(body, target)
	return "Podejdź do łupu, skrzyni albo kota."


func _interaction_target(body: AnimalCharacter) -> StringName:
	var targets: Dictionary[StringName, Vector3] = {}
	targets[cat_marker_id] = _cat_point()
	var state := registry.location_of(_loot_id)
	if state.place == Registry.Place.WORLD:
		targets[WORLD] = state.world_transform.origin + Vector3.UP * 0.22
	for id in _containers:
		if state.place == Registry.Place.CONTAINER and state.owner == id:
			targets[id] = _container_point(id)
		elif state.place == Registry.Place.BODY and state.owner == body.body_id and id != EVIDENCE:
			targets[id] = _container_point(id)
	var best := INF
	var choice := &""
	for id in targets:
		var point := targets[id]
		var distance := body.global_position.distance_squared_to(point)
		var fixture: CollisionObject3D = _display_case if id == WORLD and state == _exhibit else _containers.get(id)
		if distance < best and _can_reach(body, point, INTERACTION_RANGE, fixture):
			best = distance
			choice = id
	return choice


func _transport_destination(body: AnimalCharacter) -> StringName:
	var camera := get_viewport().get_camera_3d()
	var cursor := get_viewport().get_mouse_position()
	var state := registry.location_of(_loot_id)
	var best_screen := 90.0
	var best_world := INF
	var pointed := &""
	var nearest := &""
	for id in _containers:
		if id == EVIDENCE or (state.place == Registry.Place.CONTAINER and state.owner == id):
			continue
		var point := _container_point(id)
		var world_distance := body.global_position.distance_squared_to(point)
		if world_distance < best_world:
			nearest = id
			best_world = world_distance
		if camera != null and not camera.is_position_behind(point):
			var screen_distance := camera.unproject_position(point).distance_to(cursor)
			if screen_distance < best_screen:
				pointed = id
				best_screen = screen_distance
	return pointed if pointed != &"" else nearest


func _nearest_receiver(body: AnimalCharacter) -> AnimalCharacter:
	var selected: AnimalCharacter
	var best := INF
	var ids: Array = _session.bodies.keys()
	ids.sort()
	for id in ids:
		var candidate: AnimalCharacter = _session.bodies[id]
		if candidate == body or candidate.detained or registry.held_by(Registry.Place.BODY, id) != &"":
			continue
		var point := candidate.global_position + Vector3.UP * 0.75
		var distance := body.global_position.distance_squared_to(point)
		if distance < best and _can_reach(body, point, HANDOFF_RANGE):
			best = distance
			selected = candidate
	return selected


func _approach(body: AnimalCharacter, from: Vector3, center: Vector3) -> Vector3:
	var toward := from - center
	toward.y = 0.0
	if toward.length_squared() < 0.01:
		toward = Vector3.FORWARD
	toward = toward.normalized() * 1.25
	var best := INF
	var selected := center + toward
	for direction in [0.0, PI / 2.0, -PI / 2.0, PI]:
		var candidate := center + toward.rotated(Vector3.UP, direction)
		var route: PawRoutePlanner.Route = _session.orders.plan_from(body, from, candidate)
		if not route.is_legal():
			continue
		var length := 0.0
		for index in range(1, route.path.size()):
			length += route.path[index - 1].distance_to(route.path[index])
		if length < best:
			best = length
			selected = route.destination
	return selected


func _find_drop_point(body: AnimalCharacter) -> Vector3:
	var origin := body.global_position
	var excluded := _body_rids()
	var world := get_world_3d().direct_space_state
	for offset in [Vector3.FORWARD, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK]:
		var candidate: Vector3 = origin + offset * 0.95
		var ground := PhysicsRayQueryParameters3D.create(candidate + Vector3.UP * 0.9, candidate + Vector3.DOWN * 1.25, FLOOR, excluded)
		var hit := world.intersect_ray(ground)
		if hit.is_empty() or hit.normal.y < 0.65:
			continue
		var point: Vector3 = hit.position + Vector3.UP * 0.02
		var clearance := PhysicsShapeQueryParameters3D.new()
		clearance.shape = _drop_shape
		clearance.transform = Transform3D(Basis.IDENTITY, point + Vector3.UP * 0.35)
		clearance.collision_mask = SOLID
		if _can_reach(body, point + Vector3.UP * 0.35) and world.intersect_shape(clearance, 1).is_empty():
			return point
	return Vector3.INF


func _container_available(id: StringName, body: AnimalCharacter) -> bool:
	return _reservations.get(id, body) == body and _session.orders.can_enter(body, _containers[id].global_position)


func _exhibit_denial(body: AnimalCharacter, point: Vector3) -> String:
	if _display_case != null:
		var denial := _display_case.pickup_denial(body)
		if not denial.is_empty():
			return denial
		if _display_case.is_broken and body.is_active_player:
			return ""
	return "" if _session.orders.can_enter(body, point) else "Ta rola nie ma dostępu do postumentu."


func _can_handle(body: AnimalCharacter) -> bool:
	return is_instance_valid(body) and not _session.finished and not body.detained and _session.bodies.get(body.body_id) == body


func _carried_location(body: AnimalCharacter) -> Registry.Location:
	var state := registry.location_of(_loot_id)
	if state != null and state.place == Registry.Place.BODY and state.owner == body.body_id:
		return state
	return null


func _can_reach(
	body: AnimalCharacter,
	point: Vector3,
	reach: float = INTERACTION_RANGE,
	fixture: CollisionObject3D = null,
) -> bool:
	var from := body.global_position + Vector3.UP * 0.76
	if from.distance_squared_to(point) > reach * reach:
		return false
	var excluded := _body_rids()
	if fixture != null:
		excluded.append(fixture.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(from, point, SOLID, excluded)
	ray.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _body_rids() -> Array[RID]:
	var excluded: Array[RID] = []
	for body: AnimalCharacter in _session.bodies.values():
		excluded.append(body.get_rid())
	return excluded


func _observe(kind: StringName, body: AnimalCharacter, point: Vector3) -> void:
	_session.social.observe_item_event(kind, body, point)


func _container_point(id: StringName) -> Vector3:
	return _containers[id].get_node("Handle").global_position


func _cat_point() -> Vector3:
	return _cat.get_node("Receive").global_position


func _exit_open() -> bool:
	return cat_marker_id == &"cat_side" or _session.social.can_deliver_at_main(_cat.global_position)


func _place(scene: PackedScene, id: StringName) -> Node3D:
	var node := scene.instantiate() as Node3D
	add_child(node)
	node.global_transform = _session.markers[id].global_transform
	node.reset_physics_interpolation()
	return node


func _caption(parent: Node3D, label: String, height: float) -> Label3D:
	var caption := Label3D.new()
	caption.text = label
	caption.position.y = height
	caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	caption.font_size = 35
	caption.outline_size = 8
	caption.pixel_size = 0.005
	caption.modulate = Color("#ffe2a2")
	caption.outline_modulate = Color("#29222e")
	parent.add_child(caption)
	return caption


func _on_moved(_id: StringName, previous: Registry.Location, current: Registry.Location) -> void:
	if previous == _exhibit and _display_case != null:
		_display_case.remove_exhibit()
	_sync_loot_view(current)
	if previous.place == Registry.Place.CONTAINER:
		_reservations.erase(previous.owner)
	elif previous.place == Registry.Place.WORLD:
		_reservations.erase(WORLD)


func _sync_loot_view(current: Registry.Location) -> void:
	if current == null:
		current = registry.location_of(_loot_id)
	match current.place:
		Registry.Place.WORLD:
			if _visual.get_parent() != self:
				_visual.reparent(self, false)
			_visual.top_level = true
			_visual.global_transform = current.world_transform
			_visual.scale = Vector3.ONE
			_visual.show()
			_item_caption.position.y = 1.23 if current == _exhibit and _display_case != null else 0.72
			_item_caption.show()
		Registry.Place.BODY:
			var holder: AnimalCharacter = _session.bodies[current.owner]
			_visual.top_level = false
			_visual.reparent(holder, false)
			_visual.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.72), Vector3(0.69, 0.62, -0.28))
			_visual.show()
			_item_caption.hide()
		_:
			_visual.hide()
			if _visual.get_parent() != self:
				_visual.reparent(self, false)
	_visual.reset_physics_interpolation()


func _show_notice(message: String) -> void:
	_notice = message
	_notice_time = 3.5


func _update_hud(body: AnimalCharacter, state: Registry.Location) -> void:
	var target := _interaction_target(body) if not body.detained else &""
	var exit_open := _exit_open()
	var exit := "bocznym" if cat_marker_id == &"cat_side" else "głównym"
	var goal := "Oddaj łup jako szop. Kot czeka przy %s wyjściu." % exit
	if not exit_open:
		goal = "Odbiór wstrzymany. Odciągnij strażnika lub przeczekaj kontrolę."
	elif state == _exhibit and _display_case != null:
		if _display_case.is_open:
			goal = "Osłona otwarta. Wyjmij dzwon od zaplecza."
		else:
			goal = "Zostaw dzika na pedale (PPM, potem E) lub rozbij zatrzask szarżą (LPM)."
	_cat_caption.text = "Kot · Odbiór" if exit_open else "Kot · Odbiór wstrzymany"
	_cat_caption.modulate = Color("#ffe2a2") if exit_open else Color("#ff9256")
	var status := "Zdobądź łup."
	match state.place:
		Registry.Place.WORLD:
			status = "Na postumencie" if state == _exhibit else "Na planszy"
			if state == _exhibit and _display_case != null and not _display_case.is_open:
				status = "W zamkniętej gablocie"
		Registry.Place.BODY:
			status = "W twoich rękach" if state.owner == body.body_id else "Niesie %s" % _body_name(state.owner)
		Registry.Place.CONTAINER:
			status = "Schowany · %s" % STASH_NAMES[state.owner]
	var prompt := ""
	if target == WORLD:
		prompt = "X  Podnieś"
		if state == _exhibit and _display_case != null:
			var point := state.world_transform.origin + Vector3.UP * 0.22
			if not _exhibit_denial(body, point).is_empty():
				prompt = "X  Sprawdź gablotę"
	elif target == cat_marker_id:
		prompt = "X  Odbiór"
	elif _containers.has(target):
		prompt = "X  Schowaj" if state.place == Registry.Place.BODY else "X  Wyjmij"
	if state.place == Registry.Place.BODY and state.owner == body.body_id:
		var receiver := _nearest_receiver(body)
		var carry_prompt := "C  Upuść" if receiver == null else "V  Przekaż · %s   C  Upuść" % _body_name(receiver.body_id)
		prompt += "   " + carry_prompt if not prompt.is_empty() else carry_prompt
	if body.body_id != _session.definition.starting_body and not body.detained:
		prompt += "   B  Zleć transport" if not prompt.is_empty() else "B  Zleć transport"
	var shown := PackedStringArray([_loot_name, status, goal, prompt, _notice if _notice_time > 0.0 else ""])
	if _display != shown:
		_display = shown
		_hud.update_display(shown)


func _body_name(id: StringName) -> String:
	for definition: PawCharacter in _session.definition.cast:
		if definition.body_id == id:
			return definition.role.display_name
	return String(id)
