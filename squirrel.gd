extends AnimalCharacter

@export var climb_speed: float = 4.5
var is_climbing: bool = false
var climb_normal: Vector3 = Vector3.ZERO

func _ready() -> void:
	weight = 0.3 
	push_force = 0.5
	timer.timeout.connect(remove_cooldown)

func _apply_movement_intent(direction: Vector3, jump_pressed: bool, action_pressed: bool, delta: float) -> void:
	var touching_climbable := _is_near_climbable_wall()
	var was_climbing := is_climbing

	if not touching_climbable:
		is_climbing = false
	elif action_pressed:
		is_climbing = not is_climbing

	if was_climbing and not is_climbing and velocity.y > 0.0:
		velocity.y = 0.0

	if is_climbing and is_active_player:
		if jump_pressed:
			is_climbing = false
			velocity.y = jump_velocity
			return
		var right := _camera_relative_direction(Vector2.RIGHT)
		var forward := _camera_relative_direction(Vector2.UP)
		var side_input := direction.dot(right)
		var climb_input := direction.dot(forward)

		var horiz_vel := right * (side_input * climb_speed) - climb_normal * 1.5
		velocity.x = horiz_vel.x
		velocity.z = horiz_vel.z
		velocity.y = move_toward(velocity.y, climb_input * climb_speed, acceleration * delta)
		_update_visuals(Vector3(side_input, 0.0, 0.0))
	else:
		super._apply_movement_intent(direction, jump_pressed, false, delta)

func _on_intent_stopped() -> void:
	if is_climbing:
		is_climbing = false
		velocity.y = minf(velocity.y, 0.0)

func _is_near_climbable_wall() -> bool:
	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		if col.get_collider() and col.get_collider().is_in_group("climbable"):
			var normal := col.get_normal()
			normal.y = 0.0
			if normal.length_squared() > 0.001:
				climb_normal = normal.normalized()
			return true
	return false
