shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

// Fluffy, slowly moving cumulus on a big dome that follows the camera.
// Look: billowy shapes (domain-warped noise), sun-facing edges lit gold, cool blue-grey
// undersides, gold lining on thin edges, hazy near the horizon, optional high cirrus.
// quality 0 = cheaper (no edge erosion, no cirrus).

uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir = vec3(0.9, 0.3, -0.2);
uniform float quality = 1.0;
uniform float coverage = 0.55;
uniform vec2 wind = vec2(0.0056, 0.0022);

varying vec3 dir;

void vertex() {
    dir = VERTEX;
}

float dens_at(vec2 p) {
    float wv = texture(cloud_tex, p * 0.55 + vec2(0.17, 0.43)).r - 0.5;
    p += vec2(wv, -wv) * 0.10;
    float a = texture(cloud_tex, p).r;
    float b = texture(cloud_tex, p * 2.3 + vec2(0.31, 0.77)).r;
    return a * 0.62 + b * 0.38;
}

void fragment() {
    vec3 d = normalize(dir);
    float h = d.y;
    vec3 sd3 = normalize(sun_dir);
    float sd = max(dot(d, sd3), 0.0);

    vec2 uv = d.xz / (max(h, 0.0) + 0.09);
    vec2 p = uv * 0.30 + wind * TIME;

    float base = dens_at(p);
    float thr = 0.64 - coverage * 0.24;
    float dens = smoothstep(thr, thr + 0.17, base);
    float core = smoothstep(thr, thr + 0.34, base);

    // lighting: if there is less cloud toward the sun, this spot faces the sun
    vec2 sdir = normalize(sd3.xz + vec2(0.0001)) * 0.030;
    float base_s = dens_at(p + sdir);
    float lit = clamp(0.55 + (base - base_s) * 6.0, 0.0, 1.0);

    if (quality > 0.5) {
        // roughen the edges so the clouds look puffy instead of smooth blobs
        float fine = texture(cloud_tex, p * 5.5 + vec2(0.61, 0.09) + wind * TIME * 0.6).r;
        dens = clamp(dens * mix(0.35 + fine * 1.1, 1.0, core), 0.0, 1.0);
    }

    vec3 shadow_c = vec3(0.30, 0.34, 0.48);
    vec3 lit_c = vec3(1.00, 0.84, 0.58);
    vec3 col = mix(shadow_c, lit_c, lit);
    col *= mix(1.05, 0.72, core * (1.0 - lit));

    // gold lining on thin sun-facing edges + warm bloom close to the sun
    float edge = (1.0 - core) * smoothstep(0.02, 0.35, dens);
    col += vec3(1.0, 0.82, 0.50) * edge * pow(sd, 3.0) * 1.1;
    col += vec3(1.0, 0.66, 0.30) * pow(sd, 8.0) * 0.5;

    // distant clouds melt into the warm horizon haze
    float haze = 1.0 - smoothstep(0.0, 0.22, h);
    col = mix(col, vec3(0.95, 0.72, 0.48), haze * 0.6);

    float a = dens * smoothstep(0.0, 0.12, h) * 0.97;

    if (quality > 0.5) {
        float ci = texture(cloud_tex, uv * vec2(0.04, 0.16) + vec2(0.6, 0.2) + wind * TIME * 1.6).r;
        float cir = smoothstep(0.56, 0.80, ci) * 0.35 * smoothstep(0.03, 0.30, h);
        vec3 cc = vec3(1.0, 0.80, 0.55);
        float a2 = a + cir * (1.0 - a);
        col = (col * a + cc * cir * (1.0 - a)) / max(a2, 0.001);
        a = a2;
    }

    ALBEDO = col;
    ALPHA = a;
}
