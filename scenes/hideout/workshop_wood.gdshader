shader_type spatial;
render_mode diffuse_burley, specular_disabled;

#include "res://scenes/hideout/workshop_grain.gdshaderinc"

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	ALBEDO = wood_albedo();
	ROUGHNESS = 0.96;
}
