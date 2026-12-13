shader_type canvas_item;
varying vec2 world_pixel;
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
	float concrete=1.0-smoothstep(.006,.016,distance(COLOR.rgb,vec3(215.0,212.0,201.0)/255.0));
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
	float dirt=1.0-smoothstep(0.008,0.026,distance(COLOR.rgb,vec3(0.54510,0.41176,0.27451)));
	// Sidewalks, paint, concrete, walls and props need no asphalt noise.
	// Branch before all grain/hash work; preserve original asphalt output.
	if (max(paved,max(gravel,dirt)) > 0.0) {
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
	if(max(gravel,dirt)>.01){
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
		vec3 soil=vec3(.49,.36,.23)+(broad-.5)*.10+(loose-.5)*.04;
		COLOR.rgb=mix(COLOR.rgb,mix(aggregate_color,soil,dirt),clamp(max(gravel,dirt)*road_detail,0.0,1.0));
	}
	}
	COLOR.rgb += vec3(toolkit_delta);
	// Film and irregular standing water on road material only. Paint is
	// intentionally left readable. No screen copy or extra render pass.
	float wet_mask=max(max(paved,concrete),max(gravel*.25,dirt*.38));
	if (surface_wetness>.005 && wet_mask>.005) {
		float film=surface_wetness*wet_mask;
		float patch=grain(world_pixel*vec2(.016,.031))*.65+grain(world_pixel*.007)*.35;
		float pool=smoothstep(.52,.73,patch)*smoothstep(.23,.85,surface_wetness)*max(paved,concrete);
		COLOR.rgb*=1.0-film*.25-pool*.12;
		COLOR.rgb+=vec3(.085,.115,.145)*film*(.24+pool*.9);
		vec2 cell=world_pixel/46.0;
		vec2 id=floor(cell);
		vec2 center=vec2(hash21(id+3.7),hash21(id+19.2))*.60+.20;
		float cycle=fract(TIME*.72+hash21(id+27.0));
		float ring=1.0-smoothstep(.014,.043,abs(length(fract(cell)-center)-cycle*.34));
		float fade=(1.0-cycle)*rainfall*pool*(1.0-smoothstep(.2,.55,length(fwidth(cell))));
		COLOR.rgb+=vec3(.09,.12,.14)*ring*fade;
	}
}
