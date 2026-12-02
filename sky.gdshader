shader_type sky;

uniform vec3 sun_dir = vec3(0.9, 0.4, -0.16);
uniform vec3 top_color : source_color = vec3(0.20, 0.30, 0.62);
uniform vec3 mid_color : source_color = vec3(0.86, 0.50, 0.56);
uniform vec3 horizon_color : source_color = vec3(1.0, 0.72, 0.46);
uniform vec3 ground_color : source_color = vec3(0.30, 0.22, 0.22);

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
    for (int i = 0; i < 3; i++) {
        v += a * noise(p);
        p = p * 2.02 + vec2(3.1, 1.7);
        a *= 0.5;
    }
    return v;
}

void sky() {
    vec3 d = normalize(EYEDIR);
    float h = d.y;
    vec3 sd3 = normalize(sun_dir);
    vec3 col;
    if (h >= 0.0) {
        float t = pow(clamp(h, 0.0, 1.0), 0.5);
        col = mix(horizon_color, mid_color, smoothstep(0.0, 0.35, t));
        col = mix(col, top_color, smoothstep(0.25, 1.0, t));
    } else {
        col = mix(horizon_color, ground_color, smoothstep(0.0, 0.3, -h));
    }
    float sd = max(dot(d, sd3), 0.0);
    col += vec3(1.0, 0.82, 0.52) * pow(sd, 8.0) * 0.38;
    col += vec3(1.0, 0.92, 0.75) * pow(sd, 320.0) * 2.2;

    if (!AT_CUBEMAP_PASS && h > 0.0) {
        vec2 uv = d.xz / (h + 0.12) * 0.9;
        float t = TIME * 0.015;
        vec2 q = uv * 0.9 + vec2(t, t * 0.4);
        float c = fbm(q);
        float cov = smoothstep(0.48, 0.78, c);
        float c2 = fbm(q + normalize(sd3.xz + vec2(0.001)) * 0.12);
        float lit = clamp(0.5 + (c - c2) * 4.0, 0.0, 1.0);
        vec3 shade = vec3(0.50, 0.38, 0.58);
        vec3 bright = vec3(1.0, 0.80, 0.62);
        vec3 ccol = mix(shade, bright, lit);
        ccol += vec3(1.0, 0.6, 0.3) * pow(sd, 6.0) * 0.5;
        float fade = smoothstep(0.0, 0.18, h);
        col = mix(col, ccol, cov * fade * 0.95);
    }
    COLOR = col;
}
