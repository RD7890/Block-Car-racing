shader_type spatial;

uniform sampler2D noise_macro : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_fine : filter_linear_mipmap, repeat_enable;

varying vec3 wpos;

void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    vec2 p = wpos.xz;
    float n1 = texture(noise_macro, p * 0.012).r;
    float n2 = texture(noise_macro, p * 0.048 + vec2(0.25, 0.71)).r;
    float n3 = texture(noise_fine, p * 0.24).r;

    vec3 a = vec3(0.18, 0.29, 0.09);
    vec3 b = vec3(0.36, 0.42, 0.13);
    vec3 c = vec3(0.52, 0.39, 0.18);

    vec3 col = mix(a, b, n1 * 0.65 + n2 * 0.35);
    col = mix(col, c, smoothstep(0.56, 0.84, n2) * 0.35);
    col *= 0.90 + n3 * 0.20;

    // slow moving cloud shadows drifting over the world
    float cs_n = texture(noise_macro, wpos.xz * 0.0016 + vec2(TIME * 0.0042, TIME * 0.0021)).r;
    col *= 1.0 - 0.30 * smoothstep(0.50, 0.68, cs_n);

    ALBEDO = col;
    ROUGHNESS = 1.0;
    SPECULAR = 0.08;
}
