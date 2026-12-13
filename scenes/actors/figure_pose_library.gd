@tool
class_name FigurePoseLibrary
extends Resource

## Model for neutral and optional replacement cutouts. A rotation-only entry uses
## the figure's existing art. Angles are local degrees about the standee's feet.
@export var models: Dictionary[StringName, PackedScene] = {}
@export var rotations: Dictionary[StringName, Vector3] = {}
