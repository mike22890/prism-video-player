//!HOOK MAIN
//!BIND HOOKED
//!DESC volta hologram v1 dynamic (scan sweep + slice jitter + ghost depth + interference)

float vh21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec4 hook()
{
    float T  = float(frame) / 30.0;
    vec2  pos = HOOKED_pos;
    vec2  px  = 1.0 / HOOKED_size;

    // 持续横向切片错位（全息投影不稳）
    pos.x += sin(pos.y * 70.0 + T * 4.0) * 0.0010
           + sin(pos.y * 210.0 - T * 11.0) * 0.0005;

    // 每 ~2 秒一次强故障块
    float gb = floor(T * 0.5);
    float glOn = step(0.78, vh21(vec2(gb, 2.3)));
    float row = floor(pos.y * 32.0);
    pos.x += glOn * step(0.80, vh21(vec2(row, gb))) * (vh21(vec2(row + 1.0, gb)) - 0.5) * 0.015;

    // 全息重影（轻微双重像）
    vec3 c  = HOOKED_tex(pos).rgb;
    vec3 gh = HOOKED_tex(pos + vec2(3.0 * px.x, 1.5 * px.y)).rgb;
    vec3 col = mix(c, gh, 0.10);

    // 亮度→冷青单色全息色
    float l = dot(col, vec3(0.25, 0.60, 0.15));
    vec3 holo = mix(vec3(0.02, 0.10, 0.14), vec3(0.55, 0.95, 1.0), pow(clamp(l, 0.0, 1.0), 0.85));
    holo += col * 0.18;

    // 辉光
    vec3 glow = vec3(0.0);
    glow += HOOKED_tex(pos + vec2( 5.0, 0.0) * px).rgb;
    glow += HOOKED_tex(pos + vec2(-5.0, 0.0) * px).rgb;
    glow += HOOKED_tex(pos + vec2(0.0,  5.0) * px).rgb;
    glow += HOOKED_tex(pos + vec2(0.0, -5.0) * px).rgb;
    glow *= 0.25;
    holo += max(glow - 0.20, vec3(0.0)) * vec3(0.30, 0.80, 1.0) * 0.7;

    // 细扫描线 + 向上扫的亮带
    float sl = 0.82 + 0.18 * sin(pos.y * HOOKED_size.y * 3.14159 / 1.5);
    float sweepPos = 1.0 - fract(T * 0.28);
    float sweep = exp(-pow((pos.y - sweepPos) * 14.0, 2.0));
    holo *= sl + sweep * 0.45;

    // 干扰条纹（时隐时现）
    float inter = step(0.97, vh21(vec2(floor(pos.y * 110.0), floor(T * 14.0))));
    holo += inter * vec3(0.10, 0.35, 0.40) * 0.6;

    // 边缘暗角 + 上下渐隐
    vec2 d = pos * 2.0 - 1.0;
    holo *= 1.0 - dot(d, d) * 0.18;
    holo *= smoothstep(0.0, 0.05, pos.y) * smoothstep(1.0, 0.95, pos.y);

    // 闪烁
    holo *= 0.965 + 0.035 * random;
    return vec4(holo, 1.0);
}
