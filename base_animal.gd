class_name AnimalCharacter
extends CharacterBody3D

@export var icon:=Texture2D

@export_group("Movement Stats")
@export var max_speed: float = 5.0
@export var acceleration: float = 30.0
@export var friction: float = 50.0
@export var momentum_decay: float = 6.0
@export var jump_velocity: float = 6.3

@export_group("Physics & Puzzle Stats")
@export var weight: float = 1.0
@export var push_force: float = 2.0
@export_enum("low", "medium", "high") var weight_class: String = "medium"

@export_group("Heist Identity")
@export var body_id: StringName
@export var species_id: StringName
@export var role_id: StringName
@export var can_be_possessed: bool = true

@export_group("Animal Capabilities")
@export var is_active_player: bool = false:
	set(value):
		if is_active_player and not value and heist_controlled:
			_stop_intent()
		is_active_player = value

var heist_controlled: bool = false
# A captive follows the escort even while the player still occupies this body.
var is_escorted := false
var detained: bool = false:
	set(value):
		if value and not detained:
			_stop_intent()
		detained = value

@onready var visuals: Node3D = $Visuals
@onready var sprite: AnimatedSprite3D = $Visuals/AnimatedSprite3D
@onready var swap_area: Area3D = $SwapArea
@onready var timer:Timer=$Timer

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _ai_direction: Vector3 = Vector3.ZERO
var _primary_blocked_frame := -1
var in_cooldown=false
var special_action_cooldown=0

func _physics_process(delta: float) -> void:
	var direction := Vector3.ZERO
	var jump_pressed := false
	var action_pressed := false
	if detained:
		velocity.x = 0.0
		velocity.z = 0.0
	elif is_active_player and not is_escorted:
		direction = _get_input_direction()
		jump_pressed = Input.is_action_just_pressed("jump")
		action_pressed = Engine.get_physics_frames() != _primary_blocked_frame and Input.is_action_just_pressed("action_primary")
	else:
		direction = _ai_direction if heist_controlled else Vector3.ZERO

	_apply_movement_intent(direction, jump_pressed, action_pressed, delta)
	var velocity_before_move := velocity
	move_and_slide()
	if not detained:
		_handle_collisions(velocity_before_move)

func set_ai_direction(direction: Vector3) -> void:
	_ai_direction = Vector3.ZERO if detained else Vector3(direction.x, 0.0, direction.z).limit_length(1.0)


func suppress_primary_action_for_frame() -> void:
	_primary_blocked_frame = Engine.get_physics_frames()

func _stop_intent() -> void:
	set_ai_direction(Vector3.ZERO)
	velocity.x = 0.0
	velocity.z = 0.0
	_on_intent_stopped()

func _on_intent_stopped() -> void:
	pass

func _apply_movement_intent(direction: Vector3, jump_pressed: bool, action_pressed: bool, delta: float) -> void:
	_apply_gravity(delta)
	if jump_pressed and is_on_floor():
		velocity.y = jump_velocity
	_handle_movement(direction, delta)
	if is_active_player or heist_controlled:
		_update_visuals(direction)
	if action_pressed:
		perform_special_action(direction)

func _handle_collisions(velocity_before_move: Vector3) -> void:
	for i in get_slide_collision_count():
		var collision := get_slide_collision(i)
		var collider := collision.get_collider()

		if collider is RigidBody3D:
			var normal := collision.get_normal()
			if abs(normal.y) < 0.3:
				var push_dir := Vector3(-normal.x, 0.0, -normal.z).normalized()
				collider.apply_central_impulse(push_dir * push_force * 0.15)
		if heist_controlled:
			_on_slide_collision(collision, velocity_before_move)

func _on_slide_collision(_collision: KinematicCollision3D, _velocity_before_move: Vector3) -> void:
	pass

func get_closest_swappable_animal() -> AnimalCharacter:
	var bodies := swap_area.get_overlapping_bodies()
	var closest_animal: AnimalCharacter = null
	var min_dist_sq: float = INF
	
	for body in bodies:
		if body is AnimalCharacter and body != self:
			var dist_sq := global_position.distance_squared_to(body.global_position)
			if dist_sq < min_dist_sq:
				min_dist_sq = dist_sq
				closest_animal = body
				
	return closest_animal

func _get_input_direction() -> Vector3:
	return _camera_relative_direction(Input.get_vector("move_left", "move_right", "move_up", "move_down"))

func _camera_relative_direction(raw_input: Vector2) -> Vector3:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return Vector3(raw_input.x, 0.0, raw_input.y)
	var cam_basis := camera.global_transform.basis
	var forward := -cam_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := cam_basis.x
	right.y = 0.0
	right = right.normalized()
	return (right * raw_input.x + forward * -raw_input.y).limit_length(1.0)

func _handle_movement(direction: Vector3, delta: float) -> void:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var is_over_speed := horizontal_speed > max_speed + 0.5
	var current_accel := momentum_decay if is_over_speed else acceleration
	var current_friction := momentum_decay if is_over_speed else friction

	if direction != Vector3.ZERO:
		velocity.x = move_toward(velocity.x, direction.x * max_speed, current_accel * delta)
		velocity.z = move_toward(velocity.z, direction.z * max_speed, current_accel * delta)
		if sprite.sprite_frames.has_animation(&"walk"):
			sprite.play(&"walk")
	else:
		velocity.x = move_toward(velocity.x, 0.0, current_friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, current_friction * delta)
		sprite.stop()

func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

func _update_visuals(direction: Vector3) -> void:
	if direction.x < -0.05:
		sprite.flip_h = true
	elif direction.x > 0.05:
		sprite.flip_h = false
		
func perform_special_action(_direction: Vector3) -> void:
	pass

func remove_cooldown() -> void:
	in_cooldown=false

func  start_cooldown() -> void:
	in_cooldown=true
	timer.start(special_action_cooldown)
