shader_type spatial;

varying vec3 wpos;
varying vec3 wnrm;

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

void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
    // Tri-axis concrete noise
    vec2 uv_side = vec2(wpos.z * 1.8 + wpos.x * 0.8, wpos.y * 5.2);
    float n1 = noise(uv_side) * 0.55 + noise(uv_side * 4.2) * 0.30 + noise(uv_side * 12.0) * 0.15;
    float streak = noise(vec2(wpos.z * 2.5, wpos.y * 0.4));

    vec3 concrete = mix(vec3(0.46, 0.44, 0.41), vec3(0.73, 0.71, 0.67), n1);
    concrete *= 0.88 + streak * 0.18;

    // Concrete block joint darkening every 4.0m
    float joint = abs(fract(wpos.z / 4.0) - 0.5) * 4.0;
    float joint_ao = smoothstep(0.0, 0.10, abs(joint - 2.0));
    concrete *= mix(0.62, 1.0, joint_ao);

    // Diagonal red-and-white racing safety band near upper wall (y = 0.82 .. 1.08)
    float band = smoothstep(0.81, 0.83, wpos.y) * (1.0 - smoothstep(1.07, 1.09, wpos.y));
    float chev_coord = wpos.z + sign(wpos.x) * wpos.y * 0.9;
    float stripe = smoothstep(0.48, 0.52, fract(chev_coord / 2.0));
    vec3 paint = mix(vec3(0.84, 0.11, 0.10), vec3(0.95, 0.94, 0.91), stripe);
    float paint_wear = 0.84 + n1 * 0.22;
    paint *= paint_wear;

    vec3 col = mix(concrete, paint, band * (1.0 - step(0.65, abs(wnrm.y))));

    // Tire scuffing and road grime along lower barrier slope
    float grime = 1.0 - smoothstep(0.04, 0.46, wpos.y);
    float scuff = noise(vec2(wpos.z * 0.7, wpos.y * 4.0));
    col = mix(col, vec3(0.14, 0.13, 0.13), grime * (0.35 + 0.35 * scuff));

    // Ambient occlusion at very bottom base
    col *= mix(0.58, 1.0, smoothstep(0.0, 0.22, wpos.y));

    ALBEDO = col;
    ROUGHNESS = mix(0.88, 0.58, band * 0.5);
    SPECULAR = 0.25;
}
