shader_type spatial;

uniform sampler2D noise_macro : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_fine : filter_linear_mipmap, repeat_enable;

varying vec3 wpos;

const float LANE = 3.7;
const float HALF = 5.55;

void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    vec2 p = wpos.xz;
    vec2 df = fwidth(p);

    // Hardware-mipmapped seamless asphalt noise (fast on mobile, zero shimmer)
    float n_macro = texture(noise_macro, p * vec2(0.032, 0.012)).r;
    float n_med = texture(noise_macro, p * 0.085 + vec2(0.37, 0.61)).r;
    float n_fine = texture(noise_fine, p * 0.42).r;

    vec3 dark_asp = vec3(0.072, 0.074, 0.082);
    vec3 light_asp = vec3(0.160, 0.158, 0.168);
    vec3 col = mix(dark_asp, light_asp, n_macro * 0.58 + n_med * 0.42);
    col *= 0.90 + n_fine * 0.20;

    // Subtle longitudinal paving pass seams between lanes
    float seam_x = abs(abs(p.x) - LANE * 0.5);
    float p_seam = 1.0 - smoothstep(0.0, 0.025 + df.x, seam_x);
    col = mix(col, col * 0.80, p_seam * 0.30);

    // Polished rubber tire tracks inside all 3 lanes
    float lx = p.x - round(p.x / LANE) * LANE;
    float track = smoothstep(0.45, 0.05, abs(abs(lx) - 0.85));
    track *= smoothstep(HALF + 0.05, HALF - 0.55, abs(p.x));
    col = mix(col, col * 0.72, track * 0.65);

    // Subtle outer gutter darkening near the curb
    float gutter = smoothstep(HALF - 0.45, HALF, abs(p.x));
    col = mix(col, col * 0.72, gutter * 0.65);

    // Anti-aliased dashed white lane dividers
    float dd = abs(abs(p.x) - LANE * 0.5);
    float dash_x = 1.0 - smoothstep(0.075, 0.075 + df.x, dd);
    float z_phase = fract(p.y / 9.0) * 9.0;
    float dash_z = smoothstep(0.0, 0.08 + df.y, z_phase) * (1.0 - smoothstep(3.0, 3.08 + df.y, z_phase));
    float dash = dash_x * dash_z;

    // Crisp outer solid white shoulder lines + grooved rumble edge
    float edge_dist = abs(abs(p.x) - (HALF - 0.42));
    float edge_line = 1.0 - smoothstep(0.095, 0.095 + df.x, edge_dist);

    float in_rumble = smoothstep(HALF - 0.30, HALF - 0.25, abs(p.x)) * (1.0 - smoothstep(HALF - 0.04, HALF, abs(p.x)));
    float rumble_fade = clamp(1.0 - df.y * 0.6, 0.0, 1.0);
    float rumble = in_rumble * smoothstep(0.25, 0.75, sin(p.y * 10.5)) * rumble_fade;
    col = mix(col, col * 0.72, rumble * 0.55);

    // Subtle realistic paint wear
    float wear = 0.68 + 0.32 * smoothstep(0.25, 0.75, n_fine);
    vec3 line_white = vec3(0.92, 0.90, 0.86);
    vec3 line_amber = vec3(0.95, 0.76, 0.24);
    col = mix(col, line_white, clamp(dash, 0.0, 1.0) * wear);
    col = mix(col, line_amber, clamp(edge_line, 0.0, 1.0) * wear);

    // slow moving cloud shadows drifting over the world
    float cs_n = texture(noise_macro, wpos.xz * 0.0016 + vec2(TIME * 0.0042, TIME * 0.0021)).r;
    col *= 1.0 - 0.30 * smoothstep(0.50, 0.68, cs_n);

    ALBEDO = col;
    float paint_mask = max(dash, edge_line) * wear;
    ROUGHNESS = mix(mix(0.86, 0.46, track * 0.85), 0.52, paint_mask);
    SPECULAR = mix(0.45, 0.65, track);
}
