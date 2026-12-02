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
    float fw = length(fwidth(p));
    float fade = clamp(1.0 - fw / 0.9, 0.0, 1.0);

    float n1 = fbm(p * vec2(0.5, 0.12));
    float n2 = fbm(p * 0.7);
    vec3 col = mix(vec3(0.075, 0.072, 0.078), vec3(0.17, 0.165, 0.17), n1 * 0.6 + n2 * 0.4);

    // aggregate speckle
    float sp = hash(floor(p * 38.0));
    float sp2 = hash(floor(p * 17.0) + 7.0);
    col *= 1.0 + ((sp - 0.5) * 0.35 + (sp2 - 0.5) * 0.15) * fade;

    // polished wheel tracks in every lane
    float lx = p.x - round(p.x / LANE) * LANE;
    float track = smoothstep(0.4, 0.0, abs(abs(lx) - 0.85));
    col = mix(col, col * 0.72, track * 0.65);

    // big darker repair patches
    float patch = smoothstep(0.62, 0.64, noise(p * 0.22));
    col = mix(col, col * 0.6, patch * 0.5);

    // cracks
    float cr = fbm(p * 0.9);
    float crack = 1.0 - smoothstep(0.0, 0.012 + fw * 0.5, abs(cr - 0.5));
    float cmask = smoothstep(0.5, 0.7, noise(p * 0.1 + 11.0));
    col = mix(col, vec3(0.03), crack * cmask * 0.8 * fade);

    // markings: dashed lane lines + solid edge lines
    float dd = abs(abs(p.x) - LANE * 0.5);
    float de = abs(abs(p.x) - (HALF - 0.45));
    float dash = (1.0 - smoothstep(0.075, 0.075 + fw, dd)) * step(fract(p.y / 9.0), 0.33);
    float edge = 1.0 - smoothstep(0.09, 0.09 + fw, de);
    float wear = smoothstep(0.15, 0.65, noise(p * vec2(4.0, 1.5) + 3.0)) * 0.55 + 0.45;
    float mark = clamp(dash + edge, 0.0, 1.0) * wear;
    col = mix(col, vec3(0.88, 0.86, 0.80), mark);

    ALBEDO = col;
    ROUGHNESS = mix(0.88, 0.55, track * 0.8);
    SPECULAR = 0.4;
}
