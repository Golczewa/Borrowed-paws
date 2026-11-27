extends Node3D

@export var catalog: PawCatalog
@export var heist_id: StringName = &"night_exhibition"

@onready var possession: PossessionController = $Possession
@onready var camera_rig: CameraRig = $CameraRig
@onready var orders = $Orders

var bodies: Dictionary[StringName, AnimalCharacter] = {}
var board: Node3D

func _ready() -> void:
	var definition := catalog.find_heist(heist_id)
	if definition == null or definition.board == null:
		push_error("Brak planszy napadu %s" % heist_id)
		return
	board = definition.board.instantiate()
	add_child(board)
	var markers: Dictionary[StringName, PawMarker] = {}
	for node in board.find_children("*", "Marker3D", true, false):
		if node is PawMarker:
			if node.id == &"" or markers.has(node.id):
				push_error("Pusty lub powtórzony identyfikator markera: %s" % node.id)
				return
			markers[node.id] = node

	var routines := {}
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
		body.global_transform = markers[member.spawn_id].global_transform
		body.reset_physics_interpolation()
		var badge := Label3D.new()
		badge.text = member.role.display_name
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.position.y = 1.95
		badge.font_size = 40
		body.add_child(badge)
		bodies[member.body_id] = body
		cast.append(body)
		routines[member.body_id] = stops
		actor_names[member.body_id] = member.role.display_name

	if not bodies.has(definition.starting_body):
		push_error("Brak startowego ciała %s" % definition.starting_body)
		return
	possession.body_changed.connect(_on_body_changed)
	possession.setup(cast, bodies[definition.starting_body])
	orders.configure(possession, board, cast, routines, actor_names, definition.starting_body)

func _on_body_changed(_previous: AnimalCharacter, current: AnimalCharacter) -> void:
	camera_rig.follow(current)
