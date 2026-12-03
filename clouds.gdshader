shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

// Discrete fluffy cumulus (flat-ish base, cauliflower top, bright sun-lit billows, blue-grey
// bellies) drawn on a dome that follows the camera.
// Every cloud is a cluster of "puffs" (soft discs) laid out in (azimuth, elevation) space, and
// every puff is lit like a little sphere -> that is what gives the 3D look.
// Clouds slowly orbit the horizon. quality 0 = cheaper (no top puffs, no edge wobble).

uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir = vec3(0.9, 0.3, -0.2);
uniform float quality = 1.0;
uniform float coverage = 0.75;      // share of cloud slots that hold a cloud
uniform float drift = 0.003491;     // rad/s = exactly 2 turns per 3600 s, so TIME rollover is seamless

const float K_PI = 3.14159265;
const float K_TAU = 6.2831853;
const float SLOTS = 9.0;

varying vec3 dir;
varying vec2 sun_ang;

float hash1(float n) {
    n = fract(n * 0.1031);
    n *= n + 33.33;
    n *= n + n;
    return fract(n);
}

void vertex() {
    dir = VERTEX;
    vec3 s = normalize(sun_dir);
    sun_ang = vec2(atan(s.x, -s.z), asin(clamp(s.y, -1.0, 1.0)));
}

void fragment() {
    vec3 shadow_c = vec3(0.46, 0.53, 0.72);
    vec3 lit_c = vec3(1.00, 0.93, 0.80);

    vec3 d = normalize(dir);
    float el = asin(clamp(d.y, -1.0, 1.0));
    if (el <= 0.0 || el > 0.56) {
        ALBEDO = vec3(0.0);
        ALPHA = 0.0;
        return;
    }
    float waz = atan(d.x, -d.z);                              // world azimuth, 0 = straight down the road
    float u = mod(waz + K_PI - TIME * drift, K_TAU);          // drifting cloud space
    float slot_w = K_TAU / SLOTS;
    float ce = cos(el);

    // light direction in the (azimuth, elevation) plane as seen from this pixel
    float sdx = sun_ang.x - waz;
    sdx = sdx - K_TAU * floor((sdx + K_PI) / K_TAU);
    vec2 l2 = vec2(sdx * ce, sun_ang.y - el);
    float back = 1.0 - smoothstep(0.5, 1.6, abs(sdx));
    vec2 ln = l2 / max(length(l2), 0.001);
    vec3 L3 = normalize(vec3(ln * 0.85, mix(0.55, -0.15, back)));

    // fluffy edge wobble (1 texture read, no derivatives so there are no seams)
    vec2 wob = vec2(0.0);
    if (quality > 0.5) {
        float nz = textureLod(cloud_tex, vec2(u * 0.31831, el * 6.0), 1.0).r;
        wob = vec2(nz - 0.5, fract(nz * 11.7) - 0.5) * 0.03;
    }
    vec2 p = vec2(u, el) + wob;

    float wsum = 0.0;
    float wbase = 0.0;
    float lam = 0.0;
    float ny = 0.0;

    float s0 = floor(u / slot_w);
    float frac_in = u / slot_w - s0;

    for (int k = 0; k < 2; k++) {
        float sk = s0;
        if (k == 1) {
            sk = s0 + (frac_in < 0.5 ? -1.0 : 1.0);
        }
        float id = mod(sk, SLOTS) + 1.0;
        if (hash1(id * 1.7 + 3.1) > coverage) {
            continue;
        }
        float base = 0.05 + 0.27 * hash1(id * 2.3 + 7.7);
        float R = 0.040 + 0.20 * base * (0.75 + 0.5 * hash1(id * 3.1 + 1.3));
        float cu = (sk + 0.5 + (hash1(id * 4.7 + 9.1) - 0.5) * 0.4) * slot_w;
        float W = R * 6.5;
        // cheap bounding box: most sky pixels leave here immediately
        if (abs(p.x - cu) * ce > W * 0.75 || p.y < base - 0.03 || p.y > base + R * 3.0) {
            continue;
        }
        for (int j = 0; j < 9; j++) {
            float fj = float(j);
            float hj = hash1(id * 5.3 + fj * 1.91 + 2.0);
            float t = 0.0;
            float r = R;
            float cy = base;
            float spread = 1.0;
            if (j < 5) {
                t = (fj + 0.5) / 5.0 - 0.5;
                float prof = 1.0 - pow(abs(2.0 * t), 2.0);
                r = R * (0.50 + 0.50 * prof) * (0.85 + 0.30 * hj);
                cy = base + r * 0.85;
            } else {
                if (quality < 0.5) {
                    continue;
                }
                t = (fj - 5.0 + 0.5) / 4.0 - 0.5;
                float prof = 1.0 - pow(abs(2.0 * t), 2.0) * 0.7;
                r = R * 0.52 * prof * (0.8 + 0.4 * hj);
                cy = base + R * (0.95 + 0.55 * prof) * 0.9;
                spread = 0.65;
            }
            r *= 1.0 + 0.04 * sin(TIME * 0.2 + hj * 6.28);        // gentle breathing
            float cx = cu + t * W * spread;
            vec2 dp = vec2((p.x - cx) * ce, p.y - cy);
            float sq = dot(dp, dp) / (r * r);
            if (sq < 1.0) {
                float w = 1.0 - sq;
                w *= w;
                vec3 nrm = vec3(dp / r, sqrt(1.0 - sq));
                wsum += w;
                wbase += w * base;
                lam += w * dot(nrm, L3);
                ny += w * nrm.y;
            }
        }
    }

    if (wsum > 0.001) {
        float bs = wbase / wsum;
        float flat_b = smoothstep(bs - 0.006, bs + 0.018, p.y);       // flat cloud base
        float dens = smoothstep(0.26, 0.60, wsum) * flat_b;

        float lm = lam / wsum;
        float shade = clamp(0.62 * (lm * 0.5 + 0.5) + 0.38 * (ny / wsum * 0.5 + 0.5), 0.0, 1.0);
        shade = smoothstep(0.20, 0.90, shade);
        float under = 1.0 - smoothstep(bs, bs + 0.05, p.y);
        shade *= 1.0 - 0.45 * under;                                    // darker belly
        vec3 col = mix(shadow_c, lit_c, shade);

        float sd = max(dot(d, normalize(sun_dir)), 0.0);
        float thin = 1.0 - smoothstep(0.3, 0.9, wsum);
        col += vec3(1.0, 0.85, 0.55) * thin * pow(sd, 4.0) * 1.2;       // gold lining toward the sun
        col += vec3(1.0, 0.70, 0.35) * pow(sd, 10.0) * 0.35 * dens;

        float haze = 1.0 - smoothstep(0.0, 0.14, el);                   // distant clouds melt into haze
        col = mix(col, vec3(0.95, 0.76, 0.54), haze * 0.55);

        ALBEDO = col;
        ALPHA = dens * smoothstep(0.0, 0.03, el) * 0.98;
    } else {
        ALBEDO = vec3(0.0);
        ALPHA = 0.0;
    }
}
