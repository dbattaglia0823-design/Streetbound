// Linear packed relief. The two world-aligned projections never restart at a chunk edge.
// R = sealed cracks and aggregate, G = clustered blades, B = chipped stone.
uniform sampler2D surface_fields : repeat_enable, filter_linear_mipmap;
global uniform float world_detail;
global uniform float world_wetness;

vec3 material_relief(vec2 metres) {
    if (world_detail < .01) { return vec3(0.0); }
    vec3 fine = texture(surface_fields, metres / 14.0).rgb - vec3(.49);
    if (world_detail < .75) { return fine * .72; }
    vec2 rotated = vec2(.8*metres.x-.6*metres.y, .6*metres.x+.8*metres.y);
    vec3 broad = texture(surface_fields, rotated / 31.7).rgb - vec3(.49);
    return fine + broad * .48;
}

vec3 weathered_paving(vec3 base, vec3 relief, float asphalt, float wet) {
    float repaired = smoothstep(.16, .36, -relief.r);
    // Fine restrained aggregate; retain rare sealed repair marks without
    // exaggerating the packed material relief into gravel-sized speckle.
    float grit = mix(relief.b*.048, relief.r*.075 + relief.b*.022, asphalt);
    vec3 albedo = base + vec3(grit - repaired*.035*asphalt);
    // Grazing sky light collects on smooth sealed patches first.
    return albedo*(1.0-wet*.19) + vec3(.026,.047,.065)*wet*(.58+repaired);
}
