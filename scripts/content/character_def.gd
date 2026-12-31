class_name PawCharacter
extends Resource

@export var body_id: StringName
@export var species: PawSpecies
@export var role: PawRole
@export var spawn_id: StringName
@export var routine_stops: Array[StringName]
@export_range(0.0, 30.0, 0.05) var initial_routine_pause: float = 0.16
