shader_type canvas_item;
render_mode unshaded;
// Floor in logical dashboard pixels. One clipped draw behind the workshop.
float tile_noise(vec2 xy){
	vec3 p=fract(xy.xyx*.1031);
	p+=dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
void fragment(){
	vec2 p=(UV-vec2(.5))*vec2(707.,284.);
	vec2 q=abs(p);
	vec2 seam=abs(fract((p+vec2(43.,0.))/86.)-.5)*86.;
	float layer=tile_noise(floor((p+vec2(43.,0.))/86.));
	vec3 c=vec3(.18,.212,.248)+.024*layer;
	c+=.035*(tile_noise(floor(p*.6))-.5);
	c*=.71+.29*smoothstep(.4,1.8,min(seam.x,seam.y));
	c*=1.-.45*smoothstep(185.,360.,q.x);
	// Black lift runners, brushed edges and broken amber safety chevrons.
	if(q.x<107. && q.y<133.){
		c*=.71;
		if(abs(q.x-51.)<21.) c*=.49+.23*smoothstep(.2,.6,fract(p.y*.16));
		if(abs(q.x-96.)<5.) c=mix(vec3(.075),vec3(.80,.51,.15),step(.5,fract((p.y+q.x)*.052)));
	}
	float lamp=abs(q.x-126.);
	float panel=1.-smoothstep(104.,113.,q.y);
	c+=vec3(.30,.46,.58)*exp(-lamp*.037)*panel;
	c+=vec3(.65,.84,1.)*(1.-smoothstep(1.6,3.5,lamp))*panel;
	c*=1.-.73*(1.-smoothstep(.65,1.1,length(p/vec2(89.,157.))));
	if(abs(q.x-267.)<63. && p.y>7. && p.y<85.){
		float grid=step(.72,fract((q.x+3.)*.093));
		c=mix(c,vec3(.08,.10,.12)+grid*.07,.68);
	}
	COLOR=vec4(c,1.);
}
