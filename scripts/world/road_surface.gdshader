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
float hash21(vec2 p) {
	vec3 h=fract(vec3(p.xyx)*0.1031);
	h+=dot(h,h.yzx+33.33);
	return fract((h.x+h.y)*h.z);
}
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
		vec2 uv=world_pixel/320.0;
		float zoom_fade=1.0-smoothstep(.7,2.0,length(fwidth(world_pixel*.8)));
		float detail=0.0;
		if (paved>.01) { detail+=(texture(toolkit_asphalt,uv).r-128.0/255.0)*paved; }
		if (concrete>.01) { detail+=(texture(toolkit_concrete,uv).r-128.0/255.0)*concrete; }
		toolkit_delta=detail*zoom_fade*toolkit_detail_strength*road_detail;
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
	// Sidewalks, paint, concrete, walls and props need no asphalt noise.
	// Branch before all grain/hash work; preserve original asphalt output.
	if (max(paved,loose_mask) > 0.0) {
	// Reuse the original three noise samples; no extra texture reads or
	// surface nodes are required. Mip-scale fade avoids shimmer on zoom-out.
	float fine=grain(world_pixel*.29);
	float broad=grain(world_pixel*.008);
	float loose=grain(world_pixel*.14);
	float anti_alias=1.0-smoothstep(.55,1.5,length(fwidth(world_pixel*.29)));
	float aggregate=(fine-.5)*.075*anti_alias+(broad-.5)*.042;
	float fleck=smoothstep(.77,.96,fine)*.025*anti_alias;
	float weathering=smoothstep(.69,.91,broad)*.028;
	// Rare soft resurfacing scars break up broad flat asphalt without hard
	// grid seams; each patch is deterministic in global world coordinates.
	vec2 patch_grid=world_pixel/360.0;
	vec2 patch_cell=floor(patch_grid);
	vec2 patch_local=fract(patch_grid)-vec2(.5);
	float spot=1.0-smoothstep(.24,.42,length(patch_local*vec2(1.0,1.25)));
	float sealed=step(.963,hash21(patch_cell+vec2(61.0,23.0)))*spot;
	float asphalt_variation=(aggregate+fleck-weathering-sealed*.043)*paved;
	// Neutral charcoal asphalt without tinting paint or curbs.
	COLOR.rgb-=vec3(.075,.090,.095)*paved;
	float gravel_variation=(loose-.5)*.048+(broad-.5)*.018;
	COLOR.rgb+=(asphalt_variation+gravel_variation*gravel)*road_detail;
	if(loose_mask>.01){
		vec2 grid=world_pixel*.23;
		vec2 index=floor(grid);
		vec2 center=vec2(hash21(index+vec2(7,31)),hash21(index+vec2(41,5)))*.62+.19;
		vec2 p=fract(grid)-center;
		float radius=mix(.13,.34,hash21(index+vec2(13,29)));
		float stone=1.0-smoothstep(radius*.5,radius,max(abs(p.x+p.y*.26),abs(p.y)*1.18));
		float shadow=1.0-smoothstep(radius*.5,radius*1.25,length(p-vec2(.04,.06)));
		float visible=1.0-smoothstep(.5,1.2,length(fwidth(grid)));
		vec3 aggregate_color=mix(vec3(.44,.45,.46),vec3(.61,.62,.63),broad);
		aggregate_color+=(stone*.24-shadow*.13)*visible*step(.13,hash21(index));
		aggregate_color+=(loose-.5)*.035;
		vec3 soil=vec3(.43,.32,.21);
		vec3 sand_color=vec3(.76,.65,.43);
		aggregate_color-=vec3(.105)*gravel_edge;
		if(max(dirt,sand)>.01){
		// Use the same metre-space palette and noise scales as mountain_ground.
		// Roads are compacted versions of the surrounding natural material.
		vec2 at=world_pixel/20.0;
		float terrain_broad=grain(at*.027);
		float terrain_medium=grain(at*.16);
		float grit=(grain(at*10.0)-.5)*(1.0-smoothstep(.4,1.2,length(fwidth(at*10.0))));
		float micro=(grain(at*22.0)-.5)*(1.0-smoothstep(.38,1.15,length(fwidth(at*22.0))));
		float detail=(grain(at*2.6+vec2(18.1,7.3))-.5)*(1.0-smoothstep(.38,1.15,length(fwidth(at*2.6))));
		soil=mix(vec3(.35,.25,.16),vec3(.52,.39,.25),terrain_broad);
		soil+=vec3(grit*.085+micro*.045+detail*.045);
		soil+=vec3(.035,.027,.018)*stone*visible*step(.72,hash21(index+vec2(19.0,71.0)));
		soil-=vec3(.045,.034,.023)*shadow*visible*step(.72,hash21(index+vec2(19.0,71.0)));
		soil*=mix(.94,1.0,dirt_edge);
		float dune_phase=at.y*1.15+at.x*.32+terrain_medium*1.7;
		float ripple_fade=1.0-smoothstep(.65,1.6,fwidth(dune_phase));
		sand_color=mix(vec3(.70,.58,.37),vec3(.87,.77,.55),terrain_broad);
		sand_color+=vec3(.028,.023,.014)*sin(dune_phase)*ripple_fade*.45;
		sand_color+=vec3(grit*.065+micro*.035)+vec3(.05,.037,.022)*detail;
		sand_color*=vec3(1.08,.95,.82);
		sand_color*=mix(.94,1.0,sand_edge);
		// Match broad terrain hill shading, but soften relief on compact roads.
		vec2 h0=at*.012+vec2(19.0,7.0);
		vec2 h1=at*.038+vec2(5.0,38.0);
		vec2 delta=vec2(.012,0.0);
		vec2 slope=vec2(grain(h0+delta.xy)-grain(h0-delta.xy),grain(h0+delta.yx)-grain(h0-delta.yx))/.024*.88;
		slope+=vec2(grain(h1+delta.xy)-grain(h1-delta.xy),grain(h1+delta.yx)-grain(h1-delta.yx))/.024*.49;
		vec3 sun=normalize(vec3(-motor_sky.xy,.75));
		float soil_light=clamp(1.0+(dot(normalize(vec3(-slope*.70,1.0)),sun)-sun.z)*.69,.59,1.25);
		float sand_light=clamp(1.0+(dot(normalize(vec3(-slope*.58,1.0)),sun)-sun.z)*.69,.59,1.25);
		soil*=mix(1.0,soil_light,.82);
		sand_color*=mix(1.0,sand_light,.82);
		}
		vec3 material=mix(mix(aggregate_color,soil,dirt),sand_color,sand);
		COLOR.rgb=mix(COLOR.rgb,material,clamp(loose_mask*road_detail,0.0,1.0));
	}
	}
	COLOR.rgb += vec3(toolkit_delta);
	if (max(paved,concrete)>.01 && world_detail>.0) {
        vec3 relief=material_relief(world_pixel/20.0);
        vec3 finish=weathered_paving(COLOR.rgb,relief,paved,0.0);
        // Cool, dense bitumen and warm, chalky concrete. Paint is a separate pass.
        finish-=vec3(.047,.056,.055)*paved;
        finish-=vec3(.052,.054,.047)*concrete;
        COLOR.rgb=mix(COLOR.rgb,finish,clamp(max(paved,concrete)*road_detail,0.0,1.0));
    }
    if (loose_mask>.01) {
        vec3 chips=material_relief(world_pixel/20.0);
        COLOR.rgb+=vec3(chips.b)*(.055*dirt+.033*sand+.16*gravel)*road_detail;
        float shoulder=max(gravel_edge,max(dirt_edge,sand_edge));
        // Irregular boundary only where the geometry supplied a fade.
        COLOR.a=clamp(COLOR.a+chips.b*COLOR.a*(1.0-COLOR.a)*2.3,0.0,1.0);
        COLOR.a*=1.0-shoulder*clamp(.15+chips.b*.65,.0,.52);
    }
    // Film and irregular standing water on road material only. Paint is
	// intentionally left readable. No screen copy or extra render pass.
	float wet_mask=max(max(paved,concrete),max(sand*.18,max(gravel*.25,dirt*.38)));
	if (surface_wetness>.005 && wet_mask>.005) {
		float film=surface_wetness*wet_mask;
		float patch=grain(world_pixel*vec2(.016,.031))*.65+grain(world_pixel*.007)*.35;
		float pool=smoothstep(.49,.72,patch)*smoothstep(.18,.79,surface_wetness)*max(paved,concrete);
		float edge=smoothstep(.47,.53,patch)*(1.0-smoothstep(.55,.62,patch))*smoothstep(.28,.85,surface_wetness)*max(paved,concrete);
		COLOR.rgb*=1.0-film*.25-pool*.12;
		COLOR.rgb+=vec3(.085,.115,.145)*film*(.25+pool*1.15);
		COLOR.rgb+=vec3(.030,.039,.049)*edge;
		float sky_band=smoothstep(.23,.77,sin(world_pixel.x*.011+world_pixel.y*.004+patch*.43));
		COLOR.rgb+=mix(vec3(.058,.094,.14),vec3(.08,.095,.125),motor_sky.z)*pool*sky_band;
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
