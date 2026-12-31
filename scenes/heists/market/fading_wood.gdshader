shader_type spatial;
render_mode diffuse_burley, specular_disabled;

#include "res://scenes/hideout/workshop_grain.gdshaderinc"

uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	ALBEDO = wood_albedo();
	ROUGHNESS = 0.96;
	ALPHA = opacity;
}
