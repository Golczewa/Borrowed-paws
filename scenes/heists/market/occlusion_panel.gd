extends Node3D
## One architectural surface and its trim fade together on the camera-to-player sightline.
## Overhead panels use their origin as floor height and also reveal the room underneath.
@export var overhead := false
@export_range(0.0, 0.4, 0.01) var minimum_opacity := 0.05
@export_range(0.01, 1.0) var fade_out_seconds := 0.14
@export_range(0.01, 1.0) var restore_seconds := 0.32

const FADING_WOOD := preload("res://scenes/heists/market/fading_wood.gdshader")
const WOOD := preload("res://scenes/hideout/workshop_wood.gdshader")
var opacity := 1.0
var bounds := AABB()
var meshes: Array[MeshInstance3D] = []
var original_overrides: Array[Material] = []
var fade_materials: Dictionary[Material, Material] = {}
var surface_materials: Array[Material] = []
var captions: Array[Label3D] = []


func _ready() -> void:
	add_to_group(&"market_cutaway")
	for part: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		var local_bounds := (global_transform.affine_inverse() * part.global_transform) * part.get_aabb()
		bounds = local_bounds if meshes.is_empty() else bounds.merge(local_bounds)
		meshes.append(part)
		original_overrides.append(part.material_override)
		var source := part.get_active_material(0)
		if not fade_materials.has(source):
			fade_materials[source] = _make_fade_material(source)
		surface_materials.append(fade_materials[source])
		if part.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			_keep_opaque_shadow(part)
	for caption: Label3D in find_children("*", "Label3D", true, false):
		captions.append(caption)


func _keep_opaque_shadow(part: MeshInstance3D) -> void:
	# Compatibility skips alpha-blended materials in the shadow pass. Share the
	# original geometry with a shadow-only child so its silhouette stays constant.
	var caster := MeshInstance3D.new()
	caster.name = "ShadowCaster"
	caster.mesh = part.mesh
	caster.layers = part.layers
	caster.material_override = part.material_override
	for surface in part.get_surface_override_material_count():
		caster.set_surface_override_material(surface, part.get_surface_override_material(surface))
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.add_child(caster, false, Node.INTERNAL_MODE_BACK)


func _make_fade_material(source: Material) -> Material:
	if source is ShaderMaterial and source.shader == WOOD:
		var wood := ShaderMaterial.new()
		wood.shader = FADING_WOOD
		for key in [&"wood_color", &"grain_direction", &"grain_strength"]:
			var value = source.get_shader_parameter(key)
			if value != null:
				wood.set_shader_parameter(key, value)
		return wood
	var paint := source.duplicate() as StandardMaterial3D if source is StandardMaterial3D else StandardMaterial3D.new()
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return paint


func update_view(camera_position: Vector3, feet: Vector3, delta: float, reveal_storey: bool) -> void:
	var eye := to_local(camera_position)
	var foot := to_local(feet)
	var head := to_local(feet + Vector3.UP * 1.9)
	var reveal := false
	if not overhead or foot.y < -0.35:
		# A margin keeps the hat, tail and nearby interaction prompts readable at corners.
		var padded := bounds.grow(0.70)
		reveal = padded.intersects_segment(eye, head) != null or padded.intersects_segment(eye, foot) != null
		if overhead and not reveal:
			reveal = foot.x >= padded.position.x and foot.x <= padded.end.x and foot.z >= padded.position.z and foot.z <= padded.end.z
	var target := minimum_opacity if reveal or reveal_storey else 1.0
	var next := move_toward(opacity, target, delta / (fade_out_seconds if reveal else restore_seconds))
	if next == opacity:
		return
	# Keep the original opaque pass and depth writes at rest. Fade copies
	# are per panel because several buildings share the same mesh materials.
	if opacity == 1.0 or next == 1.0:
		for i in meshes.size():
			meshes[i].material_override = original_overrides[i] if next == 1.0 else surface_materials[i]
	opacity = next
	for material: Material in fade_materials.values():
		if material is ShaderMaterial:
			material.set_shader_parameter(&"opacity", opacity)
		else:
			material.albedo_color.a = opacity
	for caption in captions:
		caption.modulate.a = opacity
		caption.outline_modulate.a = opacity

