class_name PawCatalog
extends Resource

@export var heists: Array[PawHeist]
## Story destinations whose boards have not been built yet.
@export var upcoming_heists: Array[PawHeist]

func map_entries() -> Array[PawHeist]:
	return heists + upcoming_heists

func find_heist(id: StringName) -> PawHeist:
	for heist in map_entries():
		if heist.id == id:
			return heist
	return null
