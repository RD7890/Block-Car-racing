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

    // 2 fast mipmapped lookups instead of 4 for 60+ FPS mobile fragment fill
    float n_macro = texture(noise_macro, p * vec2(0.036, 0.014)).r;
    float n_fine = texture(noise_fine, p * 0.40).r;

    vec3 col = mix(vec3(0.075, 0.077, 0.085), vec3(0.155, 0.155, 0.165), n_macro);
    col *= 0.91 + n_fine * 0.18;

    // Polished rubber tire tracks inside all 3 lanes
    float lx = p.x - round(p.x / LANE) * LANE;
    float track = smoothstep(0.45, 0.05, abs(abs(lx) - 0.85)) * smoothstep(HALF + 0.05, HALF - 0.55, abs(p.x));
    col *= 1.0 - track * 0.20;

    // Subtle outer gutter darkening near curb
    float gutter = smoothstep(HALF - 0.45, HALF, abs(p.x));
    col *= 1.0 - gutter * 0.18;

    // Anti-aliased dashed white lane dividers
    float dd = abs(abs(p.x) - LANE * 0.5);
    float dash_x = 1.0 - smoothstep(0.075, 0.075 + df.x, dd);
    float z_phase = fract(p.y / 9.0) * 9.0;
    float dash_z = smoothstep(0.0, 0.08 + df.y, z_phase) * (1.0 - smoothstep(3.0, 3.08 + df.y, z_phase));
    float dash = dash_x * dash_z;

    // Crisp outer solid amber shoulder lines
    float edge_dist = abs(abs(p.x) - (HALF - 0.42));
    float edge_line = 1.0 - smoothstep(0.095, 0.095 + df.x, edge_dist);

    float wear = 0.72 + 0.28 * n_fine;
    col = mix(col, vec3(0.92, 0.90, 0.86), clamp(dash, 0.0, 1.0) * wear);
    col = mix(col, vec3(0.95, 0.76, 0.24), clamp(edge_line, 0.0, 1.0) * wear);

    ALBEDO = col;
    float paint_mask = max(dash, edge_line) * wear;
    ROUGHNESS = mix(mix(0.84, 0.48, track * 0.85), 0.52, paint_mask);
    SPECULAR = mix(0.42, 0.62, track);
}
