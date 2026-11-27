shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform vec4 wood_color : source_color = vec4(0.43, 0.24, 0.15, 1.0);
uniform vec3 grain_direction = vec3(1.0, 0.0, 0.0);
uniform float grain_strength : hint_range(0.0, 0.3) = 0.1;
varying vec3 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	vec3 across = local_position - dot(local_position, grain_direction) * grain_direction;
	float along = dot(local_position, grain_direction);
	float warp = sin(along * 2.1 + across.y * 6.0) * 0.85
		+ cos(along * 0.9 - across.z * 3.9) * 1.6;
	float stripe = sin((across.y + across.z) * 58.0 + warp);
	float grain = stripe * 0.34 + cos((across.y - across.z) * 116.0 - warp) * 0.15;
	float earlywood = sin((across.y + across.z) * 13.0 + warp * 0.35);
	ALBEDO = wood_color.rgb * (1.0 + grain_strength * (grain + earlywood * 0.45));
	ROUGHNESS = 0.96;
}
