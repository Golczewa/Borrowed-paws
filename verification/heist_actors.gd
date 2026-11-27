extends SceneTree

const RACOON := preload("res://scenes/player/racoon/racoon_adjusted.tscn")
const BOAR := preload("res://scenes/player/boar/boar.tscn")
const SQUIRREL := preload("res://scenes/player/squirrel/squirrel.tscn")

var _world := Node3D.new()
var _possession := PossessionController.new()
var _camera := CameraRig.new()
var _rejection: StringName
var _failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.add_child(_world)
	_box(Vector3(0.0, -0.25, 0.0), Vector3(24.0, 0.5, 24.0))
	var racoon := _spawn(RACOON, &"hero", Vector3.ZERO)
	var porter := _spawn(BOAR, &"porter", Vector3.RIGHT * 2.4)
	var guard := _spawn(BOAR, &"watchman", Vector3.LEFT * 2.4)
	var squirrel := _spawn(SQUIRREL, &"squirrel", Vector3.RIGHT * 6.0)
	_world.add_child(_camera)
	_camera.make_current()
	_world.add_child(_possession)
	_possession.body_changed.connect(func(_previous: AnimalCharacter, body: AnimalCharacter): _camera.follow(body))
	_possession.switch_rejected.connect(func(reason: StringName): _rejection = reason)
	_possession.setup([squirrel, guard, porter, racoon], racoon)
	await _frames(5)
	_check(_possession.active_body == racoon, "setup activates the named starting body")
	_check(_camera.global_position.is_equal_approx(racoon.global_position + _camera.camera_offset), "camera starts on the assigned body")

	await _tap(&"switch_character")
	_check(_possession.active_body == porter, "equal-distance bodies use stable IDs")
	_check(not racoon.is_active_player and porter.is_active_player and not guard.is_active_player, "the new body is the sole input owner")
	await _tap(&"switch_character")
	_check(_possession.active_body == racoon, "the same raccoon remains available")

	guard.detained = true
	var wall := _box(Vector3(1.2, 1.0, 0.0), Vector3(0.25, 2.0, 1.8))
	await _frames(3)
	await _tap(&"switch_character")
	_check(_possession.active_body == racoon and _rejection == &"obstructed", "solid wall blocks possession")
	wall.queue_free()
	porter.detained = true
	await _frames(3)
	await _tap(&"switch_character")
	_check(_possession.active_body == racoon and _rejection == &"target_detained", "detained target cannot be possessed")
	racoon.detained = true
	await _tap(&"switch_character")
	_check(_possession.active_body == racoon and _rejection == &"source_detained", "detained actor cannot leave its body")
	racoon.detained = false
	porter.detained = false

	Input.action_press(&"move_up")
	await _frames(9)
	await _tap(&"jump")
	_check(racoon.velocity.y > 0.0 and _horizontal_speed(racoon) > 1.0, "raccoon jumps while running")
	Input.action_release(&"move_up")
	await _tap(&"switch_character")
	_check(_possession.active_body == porter, "possession works while the source is airborne")
	_check(racoon.velocity.y > 0.0 and is_zero_approx(_horizontal_speed(racoon)), "airborne source keeps vertical motion and stops horizontal motion")
	_check(is_zero_approx(_horizontal_speed(porter)), "target receives no horizontal momentum")

	await _tap(&"action_primary")
	var porter_dash := _horizontal_speed(porter)
	_check(porter_dash > porter.max_speed, "porter uses the boar charge")
	await _frames(45)
	_check(_camera.global_position.distance_to(porter.global_position + _camera.camera_offset) < 0.4, "camera follows the new host")
	_place(racoon, Vector3.ZERO)
	_place(porter, Vector3.RIGHT * 2.4)
	_place(guard, Vector3.LEFT * 2.4)
	await _frames(4)
	await _tap(&"switch_character")
	porter.detained = true
	guard.detained = false
	await _tap(&"switch_character")
	_check(_possession.active_body == guard, "the second boar is a distinct host")
	await _tap(&"action_primary")
	_check(is_equal_approx(_horizontal_speed(guard), porter_dash), "both roles have the same species ability")
	var guard_position := guard.global_position
	guard.detained = true
	Input.action_press(&"move_up")
	await _frames(5)
	Input.action_release(&"move_up")
	_check(guard.global_position.distance_to(guard_position) < 0.03, "detention cancels charge and blocks active input")

	guard.detained = false
	_place(guard, Vector3.LEFT * 2.4)
	var breakable := _box(Vector3(-1.55, 0.5, 0.0), Vector3(0.1, 1.0, 1.5))
	breakable.add_to_group(&"breakable")
	await _frames(4)
	await _tap(&"action_primary")
	_check(is_instance_valid(breakable), "charge at the default impulse does not reach the break threshold")
	guard.set("dash_impulse", 8.0)
	await _tap(&"action_primary")
	await _frames(3)
	_check(not is_instance_valid(breakable), "a charge above the break threshold destroys the struck prop")

	_place(guard, Vector3.LEFT * 2.4)
	await _frames(4)
	await _tap(&"switch_character")
	await _tap(&"action_primary")
	var projectile := _world.find_child("Projectile", false, false)
	_check(projectile != null, "raccoon projectile belongs to the actor's world")
	if projectile != null:
		projectile.queue_free()
	guard.set_ai_direction(Vector3.BACK)
	await _frames(10)
	_check(guard.global_position.z > 0.15 and not guard.is_active_player, "inactive boar follows its own intent")
	guard.detained = true
	var stopped_guard := guard.global_position
	await _frames(4)
	_check(guard.global_position.distance_to(stopped_guard) < 0.03, "detention also blocks passive AI movement")

	_place(racoon, Vector3.RIGHT * 3.6)
	var tree := _box(Vector3(6.65, 1.5, 0.0), Vector3(0.3, 3.0, 3.0))
	tree.add_to_group(&"climbable")
	await _frames(4)
	await _tap(&"switch_character")
	_check(_possession.active_body == squirrel, "squirrel can be possessed")
	Input.action_press(&"move_left")
	await _frames(14)
	Input.action_release(&"move_left")
	await _tap(&"action_primary")
	_check(squirrel.get("is_climbing"), "squirrel begins climbing after a wall collision")
	Input.action_press(&"move_up")
	await _frames(6)
	Input.action_release(&"move_up")
	_check(squirrel.velocity.y > 0.0, "up input climbs the wall")
	await _tap(&"switch_character")
	_check(_possession.active_body == racoon and not squirrel.get("is_climbing"), "leaving the squirrel ends its climb")

	print("Heist actors failures: ", _failures)
	quit(1 if _failures > 0 else 0)

func _spawn(scene: PackedScene, id: StringName, position: Vector3) -> AnimalCharacter:
	var body := scene.instantiate() as AnimalCharacter
	body.body_id = id
	body.position = position
	_world.add_child(body)
	return body

func _place(body: AnimalCharacter, position: Vector3) -> void:
	body.global_position = position
	body.velocity = Vector3.ZERO
	body.reset_physics_interpolation()

func _box(position: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	body.position = position
	_world.add_child(body)
	return body

func _tap(action: StringName) -> void:
	Input.action_press(action)
	await _frames(1)
	Input.action_release(action)

func _frames(count: int) -> void:
	for index in count:
		await physics_frame
	await process_frame

func _horizontal_speed(body: AnimalCharacter) -> float:
	return Vector2(body.velocity.x, body.velocity.z).length()

func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures += 1
		push_error(description)
