shader_type spatial;
render_mode specular_disabled;

uniform sampler2D noise_macro : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_fine : filter_linear_mipmap, repeat_enable;

varying vec3 wpos;

void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    vec2 p = wpos.xz;
    float n1 = texture(noise_macro, p * 0.014).r;
    float n2 = texture(noise_fine, p * 0.20).r;

    vec3 a = vec3(0.18, 0.29, 0.09);
    vec3 b = vec3(0.36, 0.42, 0.13);
    vec3 c = vec3(0.50, 0.38, 0.17);

    vec3 col = mix(a, b, n1);
    col = mix(col, c, smoothstep(0.58, 0.85, n1) * 0.35);
    col *= 0.88 + n2 * 0.22;

    ALBEDO = col;
    ROUGHNESS = 1.0;
}
