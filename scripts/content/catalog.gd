class_name PawCatalog
extends Resource

@export var heists: Array[PawHeist]

func find_heist(id: StringName) -> PawHeist:
	for heist in heists:
		if heist.id == id:
			return heist
	return null
