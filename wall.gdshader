shader_type spatial;

uniform sampler2D noise_macro : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_fine : filter_linear_mipmap, repeat_enable;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
    vec2 uv_side = vec2(wpos.z * 0.14 + wpos.x * 0.12, wpos.y * 0.35);
    float n_macro = texture(noise_macro, uv_side).r;
    float n_fine = texture(noise_fine, uv_side * 3.5).r;

    vec3 concrete = mix(vec3(0.50, 0.48, 0.45), vec3(0.75, 0.73, 0.69), n_macro * 0.65 + n_fine * 0.35);

    // Subtle expansion joint shading every 4.0m aligned cleanly with block seams
    float joint = abs(fract(wpos.z / 4.0) - 0.5) * 4.0;
    float joint_ao = smoothstep(0.0, 0.12, abs(joint - 2.0));
    concrete *= mix(0.72, 1.0, joint_ao);

    // Clean sleek highway safety accent band near top shoulder (no candy-cane clash with curb)
    float is_side = 1.0 - step(0.65, abs(wnrm.y));
    float band = smoothstep(0.88, 0.90, wpos.y) * (1.0 - smoothstep(1.06, 1.08, wpos.y)) * is_side;
    vec3 accent = mix(vec3(0.92, 0.64, 0.14), vec3(0.98, 0.72, 0.22), n_fine) * (0.88 + n_macro * 0.18);
    vec3 col = mix(concrete, accent, band);

    // Tire scuff and road grime gradient along lower flared base
    float grime = 1.0 - smoothstep(0.05, 0.44, wpos.y);
    col = mix(col, vec3(0.15, 0.14, 0.14), grime * (0.30 + 0.30 * n_macro));

    // Base ambient occlusion
    col *= mix(0.64, 1.0, smoothstep(0.0, 0.20, wpos.y));

    // slow moving cloud shadows drifting over the world
    float cs_n = texture(noise_macro, wpos.xz * 0.0016 + vec2(TIME * 0.0042, TIME * 0.0021)).r;
    col *= 1.0 - 0.30 * smoothstep(0.50, 0.68, cs_n);

    ALBEDO = col;
    ROUGHNESS = mix(0.88, 0.56, band * 0.5);
    SPECULAR = 0.25;
}
