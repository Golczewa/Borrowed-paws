class_name CameraRig
extends Camera3D

@export var camera_offset := Vector3(0.064, 15.205, -27.625)
@export var camera_smooth_speed := 8.0

var _body: AnimalCharacter

func _init() -> void:
	fov = 20.0
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

func follow(body: AnimalCharacter) -> void:
	var first_target := not is_instance_valid(_body)
	_body = body
	if first_target and is_instance_valid(body):
		global_position = body.global_position + camera_offset
		if camera_offset != Vector3.ZERO and not camera_offset.cross(Vector3.UP).is_zero_approx():
			look_at(body.global_position)

func _process(delta: float) -> void:
	if is_instance_valid(_body):
		var target := _body.get_global_transform_interpolated().origin + camera_offset
		var weight := 1.0 - exp(-camera_smooth_speed * delta)
		global_position = global_position.lerp(target, weight)
