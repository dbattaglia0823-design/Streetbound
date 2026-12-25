shader_type canvas_item;
render_mode unshaded;
varying vec2 world_pos;
varying vec2 local_pos;
uniform float fog_amount : hint_range(0.0, 0.5) = 0.0;
uniform vec4 fog_tint : source_color = vec4(0.64,0.72,0.80,1.0);
float hash21(vec2 p){
	vec3 h=fract(vec3(p.xyx)*0.1031);
	h+=dot(h,h.yzx+33.33);
	return fract((h.x+h.y)*h.z);
}
float soft_noise(vec2 p){
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),mix(hash21(i+vec2(0,1)),hash21(i+vec2(1,1)),f.x),f.y);
}
void vertex(){
	local_pos=VERTEX;
	world_pos=(MODEL_MATRIX*vec4(VERTEX,0.0,1.0)).xy;
}
void fragment(){
	vec2 drift=vec2(TIME*0.018,-TIME*0.009);
	// A single smooth world-aligned cloud field is softer than stacked
	// high-frequency layers and halves the noise samples per covered pixel.
	float clouds=soft_noise(world_pos*0.00115+drift);
	float edge=1.0-smoothstep(2400.0,4150.0,length(local_pos));
	float haze= fog_amount*edge*(0.40+clouds*0.60);
	COLOR=vec4(fog_tint.rgb,haze);
}
