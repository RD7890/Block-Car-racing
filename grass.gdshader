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
    vec2 p = wpos.xz;
    float fw = length(fwidth(p));
    float fade = clamp(1.0 - fw / 0.8, 0.0, 1.0);
    float n1 = noise(p * 0.05) * 0.6 + noise(p * 0.2) * 0.4;
    float n2 = noise(p * 0.45);
    float n3 = hash(floor(p * 9.0)) * fade;
    vec3 a = vec3(0.20, 0.30, 0.10);
    vec3 b = vec3(0.38, 0.43, 0.14);
    vec3 c = vec3(0.58, 0.42, 0.20);
    vec3 col = mix(a, b, n1);
    col = mix(col, c, smoothstep(0.55, 0.85, n2) * 0.35);
    col *= 0.92 + (n3 - 0.5) * 0.2;
    ALBEDO = col;
    ROUGHNESS = 1.0;
    SPECULAR = 0.1;
}
