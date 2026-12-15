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
		// Packed earth: multiple physical scales, muted clay and dry dust,
		// broken clods and embedded stones with small directional relief.
		// World coordinates keep the detail seamless between streamed cells.
		vec3 soil=vec3(.48,.345,.225);
		if(dirt>.01){
			float mottling=grain(world_pixel*.027);
			float medium=grain(world_pixel*.065);
			float medium_aa=1.0-smoothstep(.65,1.8,length(fwidth(world_pixel*.065)));
			float coarse_aa=1.0-smoothstep(.7,2.0,length(fwidth(world_pixel*.027)));
			float dust=smoothstep(.46,.79,mottling)*coarse_aa;
			float clods=smoothstep(.57,.86,medium)*medium_aa;
			float relief=(grain((world_pixel-vec2(2.0,3.0))*.065)-medium)*medium_aa;
			float compact=(broad-.5)*.050+(mottling-.5)*.045*coarse_aa;
			soil=mix(vec3(.435,.305,.193),vec3(.477,.345,.223),.42+dust*.26);
			soil+=vec3(compact+(loose-.5)*.045*visible+(fine-.5)*.045*anti_alias);
			soil-=vec3(.047,.036,.025)*clods;
			soil+=vec3(.035,.026,.017)*relief;
			float embedded=step(.72,hash21(index+vec2(19.0,71.0)));
			soil+=vec3(.035,.027,.018)*stone*embedded*visible;
			soil-=vec3(.065,.048,.034)*shadow*embedded*visible;
		}
		soil-=vec3(.075,.058,.037)*dirt_edge;
		aggregate_color-=vec3(.105)*gravel_edge;
		float ripple=sin(world_pixel.x*.085+world_pixel.y*.044+broad*2.6)*.014*anti_alias;
		vec3 sand_color=vec3(.76,.65,.43)+(broad-.5)*.045+(fine-.5)*.038*anti_alias+ripple;
		sand_color-=vec3(.11,.095,.065)*sand_edge;
		vec3 material=mix(mix(aggregate_color,soil,dirt),sand_color,sand);
		COLOR.rgb=mix(COLOR.rgb,material,clamp(loose_mask*road_detail,0.0,1.0));
	}
	}
	COLOR.rgb += vec3(toolkit_delta);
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
		vec2 cell=world_pixel/34.0;
		vec2 id=floor(cell);
		vec2 center=vec2(hash21(id+3.7),hash21(id+19.2))*.60+.20;
		float cycle=fract(TIME*mix(.86,1.65,hash21(id+27.0))+hash21(id+63.0));
		float dist=length(fract(cell)-center);
		float radius=cycle*.34;
		float aa=max(.012,length(fwidth(cell))*.5);
		float ring=1.0-smoothstep(aa,aa+.024,abs(dist-radius));
		float inner=1.0-smoothstep(aa,aa+.018,abs(dist-radius*.64));
		float fade=pow(1.0-cycle,1.5)*rainfall*pool*(1.0-smoothstep(.15,.48,length(fwidth(cell))));
		COLOR.rgb+=vec3(.12,.16,.19)*(ring+inner*.28)*fade;
	}
}
