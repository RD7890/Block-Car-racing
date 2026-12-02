shader_type spatial;

varying vec3 wpos;

const float LANE = 3.7;
const float HALF = 5.55;

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise(p);
        p = p * 2.03 + vec2(7.1, 3.7);
        a *= 0.5;
    }
    return v;
}

void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    vec2 p = wpos.xz;
    vec2 df = fwidth(p);
    float fw = length(df);
    float fade = clamp(1.0 - fw / 0.85, 0.0, 1.0);

    // Multi-scale weathered asphalt base
    float n_macro = fbm(p * vec2(0.45, 0.11));
    float n_med = fbm(p * 0.85);
    vec3 dark_asp = vec3(0.068, 0.070, 0.078);
    vec3 light_asp = vec3(0.165, 0.162, 0.172);
    vec3 col = mix(dark_asp, light_asp, n_macro * 0.62 + n_med * 0.38);

    // Fine stone aggregate speckle (fades smoothly with distance to stop moire)
    float sp1 = hash(floor(p * 42.0));
    float sp2 = hash(floor(p * 19.0) + 13.0);
    col *= 1.0 + ((sp1 - 0.5) * 0.32 + (sp2 - 0.5) * 0.14) * fade;

    // Subtle longitudinal paving machine seams between the 3 lanes
    float seam_x = abs(abs(p.x) - LANE * 0.5);
    float p_seam = (1.0 - smoothstep(0.0, 0.03 + df.x, seam_x)) * fade;
    col = mix(col, col * 0.72, p_seam * 0.35);

    // Transverse expansion tar seams every 18m
    float tz = abs(fract(p.y / 18.0) - 0.5) * 18.0;
    float t_seam = (1.0 - smoothstep(0.01, 0.035 + df.y, tz)) * fade;
    col = mix(col, vec3(0.035, 0.035, 0.04), t_seam * 0.55);

    // Polished rubber tire tracks inside each of the 3 lanes
    float lx = p.x - round(p.x / LANE) * LANE;
    float track = smoothstep(0.44, 0.04, abs(abs(lx) - 0.85));
    float shoulder_fade = smoothstep(HALF + 0.1, HALF - 0.5, abs(p.x));
    track *= shoulder_fade;
    col = mix(col, col * 0.70, track * 0.7);

    // Occasional dark asphalt repair patches
    float patch_mask = smoothstep(0.64, 0.67, noise(p * 0.21 + 5.0));
    col = mix(col, col * 0.62, patch_mask * 0.45);

    // Subtle hairline cracks
    float cr = fbm(p * 0.95);
    float crack = 1.0 - smoothstep(0.0, 0.012 + fw * 0.45, abs(cr - 0.5));
    float cmask = smoothstep(0.54, 0.74, noise(p * 0.12 + 11.0));
    col = mix(col, vec3(0.03), crack * cmask * 0.75 * fade);

    // Gutter darkening right along outer asphalt edge near curb
    float gutter = smoothstep(HALF - 0.45, HALF, abs(p.x));
    col = mix(col, col * 0.68, gutter * 0.7);

    // Anti-aliased dashed lane dividers (smooth on both X and Z to prevent shimmer)
    float dd = abs(abs(p.x) - LANE * 0.5);
    float dash_x = 1.0 - smoothstep(0.075, 0.075 + df.x, dd);
    float z_phase = fract(p.y / 9.0) * 9.0;
    float dash_z = smoothstep(0.0, 0.08 + df.y, z_phase) * (1.0 - smoothstep(3.0, 3.08 + df.y, z_phase));
    float dash = dash_x * dash_z;

    // Crisp outer solid shoulder lines + rumble grooves
    float edge_dist = abs(abs(p.x) - (HALF - 0.42));
    float edge_line = 1.0 - smoothstep(0.095, 0.095 + df.x, edge_dist);

    // Grooved shoulder rumble indentations between edge line and curb
    float in_rumble = smoothstep(HALF - 0.30, HALF - 0.25, abs(p.x)) * (1.0 - smoothstep(HALF - 0.04, HALF, abs(p.x)));
    float rumble_z = sin(p.y * 10.5);
    float rumble = in_rumble * smoothstep(0.2, 0.8, rumble_z) * fade;
    col = mix(col, col * 0.68, rumble * 0.65);

    // Realistic paint wear on markings
    float wear = smoothstep(0.14, 0.62, noise(p * vec2(4.0, 1.5) + 3.0)) * 0.42 + 0.58;
    vec3 white_paint = vec3(0.92, 0.90, 0.85);
    vec3 amber_paint = vec3(0.96, 0.72, 0.20);
    col = mix(col, white_paint, clamp(dash, 0.0, 1.0) * wear);
    col = mix(col, amber_paint, clamp(edge_line, 0.0, 1.0) * wear);

    ALBEDO = col;
    float paint_mask = max(dash, edge_line) * wear;
    ROUGHNESS = mix(mix(0.86, 0.48, track * 0.85), 0.55, paint_mask);
    SPECULAR = mix(0.45, 0.65, track);
}
