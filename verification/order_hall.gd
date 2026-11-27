extends Node3D
## A single doorway makes detours impossible in the obstruction and recovery regressions.
const HALL := preload("res://scenes/heists/felt_hall.tscn")
const CAST := preload("res://content/heists/night_exhibition.tres")
var board := HALL.instantiate()
var bodies: Dictionary[StringName, AnimalCharacter] = {}
var orders := PawOrderSystem.new()
var possession := PossessionController.new()

func _ready() -> void:
	add_child(board)
	add_child(possession)
	add_child(orders)
	var camera := CameraRig.new()
	add_child(camera)
	var spawns := {&"employee": Vector3(-4, 0, 2), &"porter": Vector3(-2, 0, 0),
			&"raccoon": Vector3(-4, 0, 0), &"guard": Vector3(4, 0, 0)}
	var routes := {&"employee": [Vector3(-5, 0, 2), Vector3(-6, 0, -3)],
			&"porter": [Vector3(0, 0, 2), Vector3(-5, 0, 2)],
			&"guard": [Vector3(6, 0, 2), Vector3(4, 0, -3)]}
	var actors: Array[AnimalCharacter] = []
	for member in CAST.cast:
		var body: AnimalCharacter = member.species.body_scene.instantiate()
		body.position = spawns[member.body_id]
		body.body_id = member.body_id
		body.role_id = member.role.id
		body.species_id = member.species.id
		body.heist_controlled = true
		add_child(body)
		bodies[member.body_id] = body
		actors.append(body)
	possession.body_changed.connect(func(_old_body, body): camera.follow(body))
	possession.setup(actors, bodies[&"raccoon"])
	orders.configure(possession, board, actors, routes)
