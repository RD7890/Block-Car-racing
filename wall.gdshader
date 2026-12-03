shader_type spatial;
render_mode specular_disabled;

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

    vec3 concrete = mix(vec3(0.50, 0.48, 0.45), vec3(0.74, 0.72, 0.68), n_macro * 0.65 + n_fine * 0.35);

    float joint = abs(fract(wpos.z / 4.0) - 0.5) * 4.0;
    concrete *= mix(0.74, 1.0, smoothstep(0.0, 0.12, abs(joint - 2.0)));

    float is_side = 1.0 - step(0.65, abs(wnrm.y));
    float band = smoothstep(0.88, 0.90, wpos.y) * (1.0 - smoothstep(1.06, 1.08, wpos.y)) * is_side;
    vec3 accent = mix(vec3(0.92, 0.64, 0.14), vec3(0.98, 0.72, 0.22), n_fine);
    vec3 col = mix(concrete, accent, band);

    float grime = 1.0 - smoothstep(0.05, 0.44, wpos.y);
    col = mix(col, vec3(0.15, 0.14, 0.14), grime * (0.28 + 0.28 * n_macro));
    col *= mix(0.66, 1.0, smoothstep(0.0, 0.20, wpos.y));

    ALBEDO = col;
    ROUGHNESS = 0.86;
}
