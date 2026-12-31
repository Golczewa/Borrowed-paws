extends Node3D

@export var catalog: PawCatalog
@export var heist_id: StringName = &"night_exhibition"
@export var prep_id: StringName = &"info"
var attempt_id: String

signal attempt_finished(result: Dictionary)
signal leave_requested
signal restart_requested

@onready var possession: PossessionController = $Possession
@onready var camera_rig: CameraRig = $CameraRig
@onready var orders = $Orders

var bodies: Dictionary[StringName, AnimalCharacter] = {}
var board: Node3D
var definition: PawHeist
var markers: Dictionary[StringName, PawMarker] = {}
var facts: Array[String] = []
var finished := false
@onready var social = $Social
@onready var loot = $Loot

func _ready() -> void:
	if attempt_id.is_empty():
		attempt_id = Crypto.new().generate_random_bytes(16).hex_encode()
	definition = catalog.find_heist(heist_id)
	if definition == null or definition.board == null:
		push_error("Brak planszy napadu %s" % heist_id)
		return
	board = definition.board.instantiate()
	add_child(board)
	for node in board.find_children("*", "Marker3D", true, false):
		if node is PawMarker:
			if node.id == &"" or markers.has(node.id):
				push_error("Pusty lub powtórzony identyfikator markera: %s" % node.id)
				return
			markers[node.id] = node

	var routines := {}
	var initial_routine_pauses := {}
	var actor_names := {}
	var cast: Array[AnimalCharacter] = []
	for member in definition.cast:
		if member == null or member.species == null or member.role == null or member.species.body_scene == null:
			push_error("Niepełna definicja obsady w %s" % heist_id)
			return
		if member.body_id == &"" or bodies.has(member.body_id) or not markers.has(member.spawn_id):
			push_error("Błędna tożsamość lub spawn dla %s" % member.body_id)
			return
		var stops: Array[Marker3D] = []
		for stop in member.routine_stops:
			if not markers.has(stop):
				push_error("Brak punktu rutyny %s dla %s" % [stop, member.body_id])
				return
			stops.append(markers[stop])
		var instance := member.species.body_scene.instantiate()
		var body := instance as AnimalCharacter
		if body == null:
			if instance != null:
				instance.free()
			push_error("Scena gatunku %s wymaga korzenia AnimalCharacter" % member.species.id)
			return
		body.body_id = member.body_id
		body.species_id = member.species.id
		body.role_id = member.role.id
		body.heist_controlled = true
		body.name = member.body_id
		$Cast.add_child(body)
		body.global_position = markers[member.spawn_id].global_position
		body.reset_physics_interpolation()
		var badge := Label3D.new()
		badge.name = "RoleBadge"
		badge.text = member.role.display_name
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.position.y = 1.95
		badge.font_size = 40
		body.add_child(badge)
		bodies[member.body_id] = body
		cast.append(body)
		routines[member.body_id] = stops
		initial_routine_pauses[member.body_id] = member.initial_routine_pause
		actor_names[member.body_id] = member.role.display_name

	if not bodies.has(definition.starting_body):
		push_error("Brak startowego ciała %s" % definition.starting_body)
		return
	possession.body_changed.connect(_on_body_changed)
	possession.setup(cast, bodies[definition.starting_body])
	if board.has_method("configure_session"):
		board.configure_session(self)
		$FieldMenu.configure(self, board.control_help())
		return
	var allow_debug_controls := definition.security == null or definition.security.allow_debug_controls
	orders.configure(possession, board, cast, routines, actor_names, definition.starting_body,
		allow_debug_controls, initial_routine_pauses)
	social.configure(self)
	loot.configure(self)
	$FieldMenu.configure(self)

func record_fact(key: StringName) -> void:
	if not finished and not facts.has(String(key)):
		facts.append(String(key))

func complete_attempt() -> void:
	_finish(true)

func fail_attempt() -> void:
	_finish(false)

func _finish(success: bool) -> void:
	if finished:
		return
	finished = true
	process_mode = Node.PROCESS_MODE_DISABLED
	attempt_finished.emit({
		"attempt_id": attempt_id, "heist_id": String(heist_id), "success": success,
		"loot_id": String(definition.loot_id) if success else "", "facts": facts.duplicate(),
		"prep_id": String(prep_id)
	})

func _on_body_changed(_previous: AnimalCharacter, current: AnimalCharacter) -> void:
	camera_rig.follow(current)
