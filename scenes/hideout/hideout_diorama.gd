extends Node3D

const WOOD := preload("res://scenes/hideout/exhibit_wood.tres")
const BRASS := Color("#be8a54")
const FELT := Color("#34524a")

var exhibited: Dictionary[StringName, Node3D] = {}

@onready var _camera: Camera3D = $Camera


func _ready() -> void:
	_camera.look_at(Vector3(0.0, 0.55, 0.15))
	_stitch_stage()


func display_collection(catalog: PawCatalog, profile: CampaignState) -> void:
	var heists: Dictionary[StringName, PawHeist] = {}
	for heist in catalog.heists:
		if heist.loot_id != &"" and not heists.has(heist.loot_id):
			heists[heist.loot_id] = heist
	if heists.is_empty():
		return
	var spacing := minf(1.28, 4.0 / heists.size())
	var index := 0
	for heist in heists.values():
		var x := (index - (heists.size() - 1) / 2.0) * spacing
		index += 1
		var slot := _display_slot(Vector3(x, 0, 0), spacing / 1.28)
		if heist.loot_scene == null or not profile.owns_loot(heist.loot_id):
			continue
		var exhibit := heist.loot_scene.instantiate() as Node3D
		exhibit.position.y = 0.13
		exhibit.scale *= Vector3.ONE * minf(spacing / 1.28, 0.92)
		slot.add_child(exhibit)
		exhibited[heist.loot_id] = exhibit
		slot.name = String(heist.loot_id).replace(".", "_")


func _display_slot(center: Vector3, width: float) -> Node3D:
	var slot := Node3D.new()
	slot.position = center
	$Exhibits.add_child(slot)
	var rim := _disc(0.49 * width, 0.12, WOOD)
	rim.position.y = 0.06
	slot.add_child(rim)
	var felt := _disc(0.45 * width, 0.022, _material(FELT))
	felt.position.y = 0.125
	slot.add_child(felt)
	return slot


func _disc(radius: float, thickness: float, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = thickness
	mesh.radial_segments = 28
	mesh.material = material
	var disc := MeshInstance3D.new()
	disc.mesh = mesh
	return disc


func _stitch_stage() -> void:
	var thread := BoxMesh.new()
	thread.size = Vector3(0.15, 0.014, 0.024)
	thread.material = _material(BRASS)
	var stitches := MultiMesh.new()
	stitches.transform_format = MultiMesh.TRANSFORM_3D
	stitches.mesh = thread
	stitches.instance_count = 100
	var index := 0
	for side in [-1.0, 1.0]:
		for step in 30:
			var x := (step - 14.5) * 0.330
			stitches.set_instance_transform(index, Transform3D(Basis.IDENTITY, Vector3(x, 0.038, side * 3.5)))
			index += 1
		for step in 20:
			var z := (step - 9.5) * 0.333
			var turn := Basis(Vector3.UP, PI / 2.0)
			stitches.set_instance_transform(index, Transform3D(turn, Vector3(side * 4.96, 0.038, z)))
			index += 1
	$Stitches.multimesh = stitches


func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.91
	return mat


func pick(local_position: Vector2) -> StringName:
	var cat_center: Vector3 = $Cat.global_position + Vector3.UP * 1.1
	var head := _camera.unproject_position(cat_center + Vector3.UP)
	var center := _camera.unproject_position(cat_center)
	if local_position.distance_to(center) < center.distance_to(head) * 1.15:
		return &"cat"
	var shelf_center: Vector3 = $Exhibits.global_position
	var near := _camera.unproject_position(shelf_center + Vector3(2.2, 1.2, 0))
	var far := _camera.unproject_position(shelf_center + Vector3(-2.2, -0.5, 0))
	if Rect2(near, far - near).abs().has_point(local_position):
		return &"collection"
	return &""
