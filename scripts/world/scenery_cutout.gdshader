shader_type canvas_item;
#include "res://scripts/world/surface_fields.gdshaderinc"
// Preserve the illustrated scenery atlas's alpha cleanup. Parking lots and
// service aprons painted #464f52 also receive seamless procedural asphalt
// grain in world coordinates, without spawning extra nodes or decals.
varying vec2 world_px;
varying float parked;
global uniform vec4 motor_sky;
global uniform float motor_finish;
uniform float parking_asphalt_detail : hint_range(0.0, 1.5) = 1.0;
uniform sampler2D toolkit_asphalt : repeat_enable, filter_linear;
uniform sampler2D toolkit_concrete : repeat_enable, filter_linear;
uniform float toolkit_detail_strength : hint_range(0.0, 1.0) = 0.65;

float hash21(vec2 p) {
	vec3 h = fract(vec3(p.xyx) * 0.1031);
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}
float soft_noise(vec2 p) {
	vec2 f=fract(p);
	f=f*f*(3.0-2.0*f);
	vec2 k=floor(p);
	return mix(mix(hash21(k),hash21(k+vec2(1.0,0.0)),f.x),
		mix(hash21(k+vec2(0.0,1.0)),hash21(k+vec2(1.0,1.0)),f.x),f.y);
}
void vertex() {
	parked=float(COLOR.g>.972 && COLOR.g<.98 && COLOR.r>.99 && COLOR.b>.99);
	world_px = (MODEL_MATRIX * vec4(VERTEX,0.0,1.0)).xy;
}
void fragment() {
	COLOR.a = smoothstep(0.12,0.90,COLOR.a);
	if(parked>.5){
		float band=smoothstep(.55,.99,sin(dot(world_px,vec2(.026,.011))));
		COLOR.rgb+=motor_finish*vec3(.073,.105,.13)*(band*(.68+motor_sky.w)+motor_sky.z*.38);
	}
	vec3 asphalt = vec3(70.0,79.0,82.0)/255.0; // #464f52
	vec3 roadway = vec3(88.0,101.0,108.0)/255.0; // #58656c
	float paved = max(1.0 - smoothstep(0.012,0.035,distance(COLOR.rgb,asphalt)),
		1.0 - smoothstep(0.012,0.035,distance(COLOR.rgb,roadway)));
	float concrete = 1.0-smoothstep(.006,.016,distance(COLOR.rgb,vec3(174.0,176.0,166.0)/255.0));
	if (toolkit_detail_strength>0.0 && max(paved,concrete)>.01) {
		vec2 uv=world_px/320.0;
		float fade=1.0-smoothstep(.7,2.0,length(fwidth(world_px*.8)));
		float detail=0.0;
		if (paved>.01) { detail+=(texture(toolkit_asphalt,uv).r-128.0/255.0)*paved; }
		if (concrete>.01) { detail+=(texture(toolkit_concrete,uv).r-128.0/255.0)*concrete; }
		// Preserve classification computed from the base palette above.
		COLOR.rgb += vec3(detail*fade*toolkit_detail_strength*parking_asphalt_detail);
	}
	if (max(paved,concrete)>.01) {
        vec3 fields=material_relief(world_px/20.0);
        COLOR.rgb=mix(COLOR.rgb,weathered_paving(COLOR.rgb,fields,paved,world_wetness),max(paved,concrete));
    }
    if (paved > 0.01) {
		float broad = soft_noise(world_px * 0.0033);
		float medium = soft_noise(world_px * 0.027);
		float fade = 1.0-smoothstep(0.42,1.15,length(fwidth(world_px*.36)));
		float stones = (hash21(floor(world_px*.36))-.5) * fade;
		float repaired = smoothstep(.74,.93,broad);
		float aggregate = (broad-.5)*.075+(medium-.5)*.040+stones*.039-repaired*.012;
		COLOR.rgb += vec3(aggregate*.91,aggregate,aggregate*1.07)*paved*parking_asphalt_detail;
	}
}
