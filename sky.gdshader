shader_type sky;

// Clouds come from a pre-made noise texture (2-4 texture reads) instead of per-pixel math.
// The sky is intentionally static (no TIME): an animated sky forces Godot to rebuild its
// reflection cubemap every frame, which is very expensive on mobile GPUs.
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 sun_dir = vec3(0.9, 0.4, -0.16);
uniform vec3 top_color : source_color = vec3(0.20, 0.30, 0.62);
uniform vec3 mid_color : source_color = vec3(0.86, 0.50, 0.56);
uniform vec3 horizon_color : source_color = vec3(1.0, 0.72, 0.46);
uniform vec3 ground_color : source_color = vec3(0.30, 0.22, 0.22);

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

    if (!AT_CUBEMAP_PASS) {
        float hh = max(h, 0.0);
        vec2 uv = d.xz / (hh + 0.12);
        vec2 q = uv * 0.10 + vec2(0.37, 0.19);
        vec2 q2 = q * 2.7 + vec2(0.31, 0.77);
        float c = texture(cloud_tex, q).r * 0.62 + texture(cloud_tex, q2).r * 0.38;
        float cov = smoothstep(0.50, 0.74, c);

        // light direction offset -> bright sun-facing edges, darker bellies (fake volume)
        vec2 sh = normalize(sd3.xz + vec2(0.001)) * 0.010;
        float c2 = texture(cloud_tex, q + sh).r * 0.62 + texture(cloud_tex, q2 + sh * 2.7).r * 0.38;
        float lit = clamp(0.5 + (c - c2) * 7.0, 0.0, 1.0);
        vec3 shade = vec3(0.46, 0.34, 0.54);
        vec3 bright = vec3(1.0, 0.80, 0.62);
        vec3 ccol = mix(shade, bright, lit);
        ccol += vec3(1.0, 0.6, 0.3) * pow(sd, 6.0) * 0.5;
        float fade = smoothstep(0.0, 0.18, h);
        col = mix(col, ccol, cov * fade * 0.95);

        // thin high cirrus streaks
        float ci = texture(cloud_tex, uv * vec2(0.025, 0.09) + vec2(0.6, 0.2)).r;
        col += vec3(1.0, 0.78, 0.60) * smoothstep(0.55, 0.78, ci) * 0.16 * smoothstep(0.02, 0.25, h) * (1.0 - cov * 0.7);
    }
    COLOR = col;
}
