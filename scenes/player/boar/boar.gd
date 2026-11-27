extends AnimalCharacter

@export var break_speed_threshold: float = 6.0
@export var dash_impulse: float = 5.5 

const CHARGE_TIME := 0.42

var running_from_bunny:=false
var bunny:VampBunny
var _charge_left := 0.0

func _ready() -> void:
	max_speed = 3.0
	weight = 3.0
	push_force = 8.0

func perform_special_action(direction: Vector3) -> void:
	var dir := direction
	if dir == Vector3.ZERO:
		dir = Vector3(-1.0 if sprite.flip_h else 1.0, 0.0, 0.0)
	velocity.x = dir.x * dash_impulse
	velocity.z = dir.z * dash_impulse
	if heist_controlled and is_active_player and not detained:
		_charge_left = CHARGE_TIME

func _apply_movement_intent(direction: Vector3, jump_pressed: bool, action_pressed: bool, delta: float) -> void:
	_charge_left = maxf(0.0, _charge_left - delta)
	super._apply_movement_intent(direction, jump_pressed, action_pressed, delta)

func _on_intent_stopped() -> void:
	_charge_left = 0.0

func _on_slide_collision(collision: KinematicCollision3D, velocity_before_move: Vector3) -> void:
	var collider := collision.get_collider()
	var horizontal_speed := Vector2(velocity_before_move.x, velocity_before_move.z).length()
	if _charge_left > 0.0 and horizontal_speed > max_speed and collider is PawDisplayCase:
		if collider.receive_boar_charge(self, collision.get_normal()):
			_charge_left = 0.0
		return
	
	if collider is Node and not collider.is_queued_for_deletion() and collider.is_in_group("breakable") and horizontal_speed >= break_speed_threshold:
		if collider.has_method("destroy"):
			collider.destroy()
		else:
			collider.queue_free()
		velocity.x = velocity_before_move.x * 0.7
		velocity.z = velocity_before_move.z * 0.7

func _is_motion_suspended() -> bool:
	return not heist_controlled and not is_active_player and running_from_bunny and is_instance_valid(bunny) and bunny.is_ring_active

func _get_passive_direction() -> Vector3:
	if heist_controlled or not running_from_bunny:
		return super._get_passive_direction()
	if not is_instance_valid(bunny):
		running_from_bunny = false
		return Vector3.ZERO

	var direction := global_position - bunny.global_position
	direction.z = maxf(direction.z, 0.0)
	return direction.normalized()

func run_from_bunny(b:VampBunny):
	running_from_bunny=true
	bunny=b
