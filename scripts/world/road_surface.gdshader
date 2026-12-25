shader_type canvas_item;
#include "res://scripts/world/surface_fields.gdshaderinc"
varying vec2 world_pixel;
global uniform vec4 motor_sky;
// Shared bounded tile detail; no decals or additional canvas nodes.
uniform float surface_wetness : hint_range(0.0, 1.0) = 0.0;
uniform float rainfall : hint_range(0.0, 1.0) = 0.0;
uniform float road_detail : hint_range(0.0, 1.5) = 1.0;
uniform sampler2D toolkit_asphalt : repeat_enable, filter_linear;
uniform sampler2D toolkit_concrete : repeat_enable, filter_linear;
uniform float toolkit_detail_strength : hint_range(0.0, 1.0) = 0.65;
#include "res://scripts/world/loose_ground.gdshaderinc"
float grain(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),mix(hash21(i+vec2(0,1)),hash21(i+vec2(1,1)),f.x),f.y);
}
void vertex() {
	world_pixel=(MODEL_MATRIX*vec4(VERTEX,0.0,1.0)).xy;
}
void fragment() {
	vec3 asphalt=vec3(0.345098,0.396078,0.423529);
	float paved=1.0-smoothstep(0.008,0.026,distance(COLOR.rgb,asphalt));
	float concrete=max(1.0-smoothstep(.006,.016,distance(COLOR.rgb,vec3(215.0,212.0,201.0)/255.0)),1.0-smoothstep(.006,.016,distance(COLOR.rgb,vec3(185.0,184.0,174.0)/255.0)));
	// Texture data is centered on 128/255; preserve paint and base palette.
	float toolkit_delta=0.0;
	if (toolkit_detail_strength > 0.0 && max(paved,concrete) > .01) {
		vec2 uv=vec2(.96*world_pixel.x-.28*world_pixel.y,.28*world_pixel.x+.96*world_pixel.y)/380.0;
		float zoom_fade=1.0-smoothstep(.85,2.65,length(fwidth(world_pixel*.8)));
		float detail=0.0;
		if (paved>.01) { detail+=(texture(toolkit_asphalt,uv).r-128.0/255.0)*paved; }
		if (concrete>.01) { detail+=(texture(toolkit_concrete,uv).r-128.0/255.0)*concrete; }
		toolkit_delta=detail*zoom_fade*toolkit_detail_strength*road_detail*mix(.55,.40,paved);
	}
	float gravel=1.0-smoothstep(0.008,0.026,distance(COLOR.rgb,vec3(146.0,148.0,150.0)/255.0));
	float dirt=1.0-smoothstep(0.008,0.026,distance(COLOR.rgb,vec3(139.0,105.0,70.0)/255.0));
	float sand=1.0-smoothstep(.008,.026,distance(COLOR.rgb,vec3(209.0,183.0,126.0)/255.0));
	float gravel_edge=1.0-smoothstep(.008,.026,distance(COLOR.rgb,vec3(112.0,114.0,116.0)/255.0));
	float dirt_edge=1.0-smoothstep(.008,.026,distance(COLOR.rgb,vec3(112.0,82.0,53.0)/255.0));
	float sand_edge=1.0-smoothstep(.008,.026,distance(COLOR.rgb,vec3(181.0,154.0,101.0)/255.0));
	gravel=max(gravel,gravel_edge);
	dirt=max(dirt,dirt_edge);
	sand=max(sand,sand_edge);
	float loose_mask=max(sand,max(gravel,dirt));
	// Do not run the asphalt repair and aggregate fields on every loose pixel.
	if (paved > 0.0) {
		float fine=grain(world_pixel*.29);
		float broad=grain(world_pixel*.008);
		float anti_alias=1.0-smoothstep(.55,1.5,length(fwidth(world_pixel*.29)));
		float aggregate=(fine-.5)*.064*anti_alias+(broad-.5)*.032;
		float fleck=smoothstep(.77,.96,fine)*.022*anti_alias;
		float weathering=smoothstep(.69,.91,broad)*.028;
		// Rare soft resurfacing scars break up broad flat asphalt without hard
		// grid seams; each patch is deterministic in global world coordinates.
		vec2 patch_grid=world_pixel/360.0;
		vec2 patch_cell=floor(patch_grid);
		float patch_seed=hash21(patch_cell+vec2(61.0,23.0));
		vec2 patch_jitter=(vec2(fract(patch_seed*19.0),fract(patch_seed*37.0))-.5)*.28;
		vec2 patch_local=fract(patch_grid)-vec2(.5)+patch_jitter;
		float spot=1.0-smoothstep(.19,.36,length(patch_local*vec2(1.65,.84)));
		float sealed=step(.963,patch_seed)*spot;
		float asphalt_variation=(aggregate+fleck-weathering-sealed*.031)*paved;
		// Neutral charcoal asphalt without tinting paint or curbs.
		COLOR.rgb-=vec3(.053,.070,.078)*paved;
		COLOR.rgb+=asphalt_variation*road_detail;
	}
	if (loose_mask>.01 && road_detail>.0) {
		vec2 at=world_pixel/20.0;
		float broad=grain(at*.027);
		float medium=grain(at*.16);
		float shoulder=max(gravel_edge,max(dirt_edge,sand_edge));
		vec3 chips=material_relief(at);
		float footprint=length(fwidth(at));
		float grit=(grain(at*10.0)-.5)*(1.0-smoothstep(.4,1.2,footprint*10.0));
		float fine=(grain(at*22.0)-.5)*(1.0-smoothstep(.38,1.15,footprint*22.0));
		float detail=(grain(at*2.6+vec2(18.1,7.3))-.5)*(1.0-smoothstep(.38,1.15,footprint*2.6));
		vec3 base=mix(mix(gravel_base(broad),soil_base(broad),dirt),sand_base(broad),sand);
		base+=(grit*.095+fine*.055+detail*.064+chips.b*mix(.13,.044,sand));
		if (sand>.01) {
			float phase=at.y*1.15+at.x*.32+medium*1.7;
			base+=vec3(.028,.023,.014)*sin(phase)*(1.0-smoothstep(.65,1.6,footprint*1.2))*.62;
			base*=vec3(1.08,.95,.82);
		} else {
			// Embedded aggregate. Filter small stones before the camera zooms out.
			vec2 cell=at*3.2;
			vec2 id=floor(cell);
			vec2 center=vec2(hash21(id+vec2(7,31)),hash21(id+vec2(41,5)))*.62+.19;
			vec2 p=fract(cell)-center;
			float radius=mix(.07,.22,hash21(id+vec2(13,29)));
			float stone=1.0-smoothstep(radius*.55,radius,length(p*vec2(1.0,1.35)));
			float shade=1.0-smoothstep(radius*.5,radius*1.25,length(p-vec2(.04,.06)));
			float coverage=step(mix(.22,.68,dirt),hash21(id+vec2(19,71)));
			base+=(stone*.13-shade*.09)*coverage*(1.0-smoothstep(.45,1.25,footprint*4.0));
		}
		vec2 slope=terrain_slope(at);
		vec3 sun=normalize(vec3(-motor_sky.xy,.75));
		vec3 normal=normalize(vec3(-slope*mix(.70,.58,sand),1.0));
		float light=clamp(1.0+(dot(normal,sun)-sun.z)*.69,.59,1.25);
		base*=mix(1.0,light,mix(.88,1.0,shoulder));
		// More of the original aggregate shows at the unrolled outer edge.
		base*=mix(.965,1.0,shoulder);
		COLOR.rgb=mix(COLOR.rgb,base,clamp(loose_mask*road_detail,0.0,1.0));
		float scatter=chips.b*3.4+detail*1.05+(medium-.5)*.72;
		COLOR.a=clamp(COLOR.a+scatter*COLOR.a*(1.0-COLOR.a),0.0,1.0);
	}
	COLOR.rgb += vec3(toolkit_delta);
	if (max(paved,concrete)>.01 && world_detail>.0) {
        vec3 relief=material_relief(world_pixel/20.0);
        vec3 finish=weathered_paving(COLOR.rgb,relief,paved,0.0);
        // Cool, dense bitumen and warm, chalky concrete. Paint is a separate pass.
        finish-=vec3(.028,.034,.035)*paved;
        finish-=vec3(.038,.039,.035)*concrete;
        COLOR.rgb=mix(COLOR.rgb,finish,clamp(max(paved,concrete)*road_detail,0.0,1.0));
    }
    // Film and irregular standing water on road material only. Paint is
	// intentionally left readable. No screen copy or extra render pass.
	float wet_mask=max(max(paved,concrete),max(sand*.18,max(gravel*.25,dirt*.38)));
	if (surface_wetness>.005 && wet_mask>.005) {
		float film=surface_wetness*wet_mask;
		// Longer, low-contrast damp areas instead of clustered dark spots.
		vec2 rain_field=vec2(.91*world_pixel.x+.42*world_pixel.y,-.42*world_pixel.x+.91*world_pixel.y);
		float patch=grain(rain_field*vec2(.008,.015))*.60+grain(world_pixel*.004)*.40;
		float pool=smoothstep(.43,.83,patch)*smoothstep(.18,.79,surface_wetness)*max(paved,concrete);
		float edge=smoothstep(.43,.55,patch)*(1.0-smoothstep(.57,.73,patch))*smoothstep(.28,.85,surface_wetness)*max(paved,concrete);
		COLOR.rgb*=1.0-film*.19-pool*.065;
		COLOR.rgb+=vec3(.055,.080,.112)*film*(.34+pool*.67);
		COLOR.rgb+=vec3(.013,.018,.025)*edge;
		float sky_band=smoothstep(.45,.86,patch);
		COLOR.rgb+=mix(vec3(.035,.067,.098),vec3(.052,.068,.088),motor_sky.z)*pool*sky_band;
		vec2 cell=world_pixel/34.0;
		float footprint=length(fwidth(cell));
		// Skip subpixel or dry rings. Compute derivatives before divergence.
		if (rainfall>0.0 && pool>0.0 && footprint<.48) {
		vec2 id=floor(cell);
		vec2 center=vec2(hash21(id+3.7),hash21(id+19.2))*.60+.20;
		float cycle=fract(TIME*mix(.86,1.65,hash21(id+27.0))+hash21(id+63.0));
		float dist=length(fract(cell)-center);
		float radius=cycle*.34;
		float aa=max(.012,footprint*.5);
		float ring=1.0-smoothstep(aa,aa+.024,abs(dist-radius));
		float inner=1.0-smoothstep(aa,aa+.018,abs(dist-radius*.64));
		float fade=pow(1.0-cycle,1.5)*rainfall*pool*(1.0-smoothstep(.15,.48,footprint));
		COLOR.rgb+=vec3(.12,.16,.19)*(ring+inner*.28)*fade;
		}
	}
}
