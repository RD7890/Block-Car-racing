shader_type sky;

// Golden-hour sky: clear blue zenith, warm amber haze toward the sun, cool haze away from it.
// Clouds are NOT drawn here: they live on a separate cloud dome (clouds.gdshader) so this sky
// stays static (no TIME) and Godot does not rebuild its reflection cubemap every frame.

uniform vec3 sun_dir = vec3(0.9, 0.3, -0.16);
uniform vec3 zenith_color : source_color = vec3(0.12, 0.30, 0.68);
uniform vec3 mid_color : source_color = vec3(0.42, 0.62, 0.88);
uniform vec3 haze_color : source_color = vec3(0.92, 0.80, 0.64);
uniform vec3 sun_horizon_color : source_color = vec3(1.0, 0.68, 0.32);
uniform vec3 ground_color : source_color = vec3(0.40, 0.33, 0.26);

void sky() {
    vec3 d = normalize(EYEDIR);
    vec3 sd3 = normalize(sun_dir);
    float h = d.y;
    float sd = max(dot(d, sd3), 0.0);

    // horizon is amber on the sun's side, pale and cool on the opposite side
    vec2 dxz = normalize(d.xz + vec2(0.0001));
    vec2 sxz = normalize(sd3.xz + vec2(0.0001));
    float side = pow(max(dot(dxz, sxz), 0.0), 2.0);
    vec3 horizon = mix(haze_color, sun_horizon_color, side);

    vec3 col;
    if (h >= 0.0) {
        float t = pow(clamp(h, 0.0, 1.0), 0.45);
        col = mix(horizon, mid_color, smoothstep(0.0, 0.45, t));
        col = mix(col, zenith_color, smoothstep(0.35, 1.0, t));
    } else {
        col = mix(horizon, ground_color, smoothstep(0.0, 0.25, -h));
    }

    // wide golden glow, bright halo and hot sun core
    col += vec3(1.0, 0.72, 0.38) * pow(sd, 6.0) * 0.55;
    col += vec3(1.0, 0.86, 0.60) * pow(sd, 48.0) * 0.9;
    col += vec3(1.0, 0.95, 0.80) * pow(sd, 700.0) * 4.0;
    COLOR = col;
}
