shader_type canvas_item;
// Screen-space lighting over the actual cropped body. No dependence on
// texture orientation or guesses about where each model's glass begins.
global uniform vec4 motor_sky;
global uniform float motor_finish;
uniform bool studio=false;
uniform vec4 respray : source_color = vec4(0.0);
varying vec2 pos;
void vertex(){
	pos=(MODEL_MATRIX*vec4(VERTEX,0.,1.)).xy;
}
void fragment(){
	vec3 c=COLOR.rgb;
	float y=dot(c,vec3(.2126,.7152,.0722));
	vec2 gradient=vec2(dFdx(y),dFdy(y));
	if (respray.a>.0 && COLOR.a>.02) {
		// Preserve transparent borders, tires, bright chrome and low-chroma glass.
		float paint_mask=smoothstep(.16,.38,y)*(1.-smoothstep(.79,.96,y));
		float saturation=max(max(c.r,c.g),c.b)-min(min(c.r,c.g),c.b);
		paint_mask=max(paint_mask,smoothstep(.17,.41,saturation)*smoothstep(.09,.3,y));
		c=mix(c,respray.rgb*(.38+1.19*y),paint_mask*respray.a);
		COLOR.rgb=c;
	}
	if (motor_finish>.0 && COLOR.a>.02){
		vec4 sky=studio?vec4(.8,.6,0.,0.):motor_sky;
		float chroma=max(max(c.r,c.g),c.b)-min(min(c.r,c.g),c.b);
		float glass=(1.-smoothstep(.09,.24,chroma))*smoothstep(.035,.16,y)*(1.-smoothstep(.27,.44,y));
		float body=smoothstep(.045,.29,y)*(1.-smoothstep(.75,1.,y));
		float facing=clamp(dot(gradient,sky.xy)*2.7,-.14,.16);
		float phase=dot(pos,vec2(.026,.011))+(studio?TIME*.65:0.);
		float stripe=smoothstep(.46,.92,sin(phase))*.56+smoothstep(.97,1.,sin(phase+.8))*.44;
		vec3 reflection=mix(vec3(.68,.85,1.),vec3(.99,.73,.46),sky.z*stripe);
		vec3 pearl=mix(vec3(.65,.89,1.),vec3(1.,.87,.78),.5+.5*cos(phase));
		c=(c-.28)*1.064+.28;
		c+=pearl*body*(facing+.13*stripe)+reflection*glass*(.05+stripe*.23);
		c+=sky.z*body*vec3(.085,.109,.155);
		if(sky.w>.01){
			vec2 cell=UV/ max(TEXTURE_PIXEL_SIZE,vec2(.00001))*.065;
			float bead=1.-smoothstep(.03,.19,length(fract(cell)-.5));
			float mask=fract(52.982*fract(dot(floor(cell),vec2(.06711,.00584))));
			c+=sky.w*(body+glass)*reflection*(.14*stripe+.25*bead*step(.68,mask));
		}
		COLOR.rgb=clamp(c,0.,1.);
	}
}
