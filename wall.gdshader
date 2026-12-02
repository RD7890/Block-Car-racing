shader_type spatial;

varying vec3 wpos;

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
}

void fragment() {
    float n = noise(vec2(wpos.z * 2.0 + wpos.x * 3.0, wpos.y * 6.0)) * 0.6 + noise(vec2(wpos.z * 9.0, wpos.y * 9.0 + wpos.x * 9.0)) * 0.4;
    vec3 concrete = mix(vec3(0.52, 0.50, 0.47), vec3(0.74, 0.72, 0.68), n);
    float band = step(0.68, wpos.y);
    float stripe = step(fract(wpos.z / 4.0), 0.5);
    vec3 paint = mix(vec3(0.80, 0.10, 0.09), vec3(0.93, 0.92, 0.90), stripe);
    paint *= 0.85 + n * 0.25;
    vec3 col = mix(concrete, paint, band);
    col *= mix(0.6, 1.0, smoothstep(0.0, 0.4, wpos.y));
    ALBEDO = col;
    ROUGHNESS = 0.9;
    SPECULAR = 0.2;
}
