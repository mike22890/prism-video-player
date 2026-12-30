//!HOOK MAIN
//!BIND HOOKED
//!DESC volta neon v3 dynamic (anamorphic bloom + pulsing chroma + rolling shimmer + glitch slices)

float vh21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec4 hook()
{
    float T  = float(frame) / 30.0;
    vec2  pos = HOOKED_pos;
    vec2  px  = 1.0 / HOOKED_size;

    // 每 ~1.6 秒一次切条故障
    float gb   = floor(T * 0.62);
    float glOn = step(0.90, vh21(vec2(gb, 9.1)));
    float slice = floor(pos.y * 40.0);
    pos.x += glOn * (vh21(vec2(slice, gb)) - 0.5) * 0.012;

    // 轻微桶形
    vec2  d = pos * 2.0 - 1.0;
    vec2  p = pos + d * dot(d, d) * 0.020;
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0)
        return vec4(0.05, 0.02, 0.09, 1.0);

    // 脉动色差
    float ca = 0.0012 + 0.0007 * sin(T * 1.3);
    vec3  c  = HOOKED_tex(p).rgb;
    vec3  cr = HOOKED_tex(p + vec2( ca, 0.0)).rgb;
    vec3  cb = HOOKED_tex(p - vec2( ca, 0.0)).rgb;
    vec3  col = vec3(mix(c.r, cr.r, 0.6), c.g, mix(c.b, cb.b, 0.6));

    // 八点辉光
    vec3 glow = vec3(0.0);
    glow += HOOKED_tex(p + vec2( 4.0, 0.0) * px).rgb;
    glow += HOOKED_tex(p + vec2(-4.0, 0.0) * px).rgb;
    glow += HOOKED_tex(p + vec2(0.0,  4.0) * px).rgb;
    glow += HOOKED_tex(p + vec2(0.0, -4.0) * px).rgb;
    glow += HOOKED_tex(p + vec2( 2.8, 2.8) * px).rgb;
    glow += HOOKED_tex(p + vec2(-2.8, 2.8) * px).rgb;
    glow += HOOKED_tex(p + vec2( 2.8,-2.8) * px).rgb;
    glow += HOOKED_tex(p + vec2(-2.8,-2.8) * px).rgb;
    glow *= 0.125;
    col += max(glow - 0.30, vec3(0.0)) * 0.65;

    // 横向变形镜头光斑（anamorphic streak）
    vec3 streak = vec3(0.0);
    streak += HOOKED_tex(p + vec2( 10.0, 0.0) * px).rgb * 0.30;
    streak += HOOKED_tex(p + vec2(-10.0, 0.0) * px).rgb * 0.30;
    streak += HOOKED_tex(p + vec2( 22.0, 0.0) * px).rgb * 0.20;
    streak += HOOKED_tex(p + vec2(-22.0, 0.0) * px).rgb * 0.20;
    col += max(streak - 0.25, vec3(0.0)) * vec3(0.35, 0.55, 1.15) * (0.9 + 0.2 * sin(T * 0.9));

    // 扫描线 + 慢速亮带
    float sl = 0.90 + 0.10 * sin(p.y * HOOKED_size.y * 3.14159 / 1.5);
    float rb = exp(-pow((p.y - fract(T * 0.17)) * 9.0, 2.0));
    col *= sl + rb * 0.18;

    // 配色：上冷紫下暖粉，整体缓慢色温呼吸
    float warm = smoothstep(0.30, 0.95, p.y);
    vec3 tint = mix(vec3(0.92, 0.86, 1.08), vec3(1.10, 0.90, 1.05), warm);
    tint *= vec3(0.97 + 0.06 * sin(T * 0.5), 0.97, 1.03 - 0.05 * sin(T * 0.5));
    col *= tint;

    // 细颗粒
    col += (vh21(p * 913.0 + T * 37.0) - 0.5) * 0.025;
    col *= 0.988 + 0.012 * random;
    return vec4(col, 1.0);
}
