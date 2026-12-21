float hash21(vec2 p) {
	vec3 h = fract(vec3(p.xyx) * 0.1031);
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

// Analytic derivatives of the smooth world-space height noise. The same
// hill normal is obtained regardless of zoom, frame or chunk partition.
vec2 hill_gradient(vec2 p) {
    vec2 cell=floor(p);
    vec2 f=fract(p);
    vec2 t=f*f*(3.0-2.0*f);
    vec2 dt=6.0*f*(1.0-f);
    float a=hash21(cell);
    float b=hash21(cell+vec2(1.0,0.0));
    float c=hash21(cell+vec2(0.0,1.0));
    float d=hash21(cell+vec2(1.0,1.0));
    return vec2(mix(b-a,d-c,t.y)*dt.x,mix(c-a,d-b,t.x)*dt.y);
}

vec2 terrain_slope(vec2 at) {
    // Two distinct scales: broad rolling hills and smaller folds/valleys.
    vec2 gradient=hill_gradient(at*.012+vec2(19.0,7.0))*.88;
    gradient+=hill_gradient(at*.038+vec2(5.0,38.0))*.49;
    return gradient;
}

// Identical metre-space pigments on both sides of a graded verge.
vec3 soil_base(float f) { return mix(vec3(.35,.25,.16),vec3(.52,.39,.25),f); }
vec3 gravel_base(float f) { return mix(vec3(.39,.39,.35),vec3(.57,.55,.47),f); }
vec3 sand_base(float f) { return mix(vec3(.70,.58,.37),vec3(.87,.77,.55),f); }
