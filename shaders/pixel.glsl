//!HOOK MAIN
//!BIND HOOKED
//!DESC volta nes pixel v3 dynamic (scanline roll + sprite-flicker slices + palette crunch)

float vh21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec4 hook()
{
    float T  = float(frame) / 30.0;
    vec2  pos = HOOKED_pos;
    vec2  grid = vec2(256.0, 224.0);

    // NES 精灵闪烁式切条：每 ~1.3 秒偶尔整条横带错位/掉落
    float sb  = floor(T * 0.75);
    float on  = step(0.86, vh21(vec2(sb, 7.7)));
    float row = floor(pos.y * 56.0);
    float hit = step(0.82, vh21(vec2(row, sb)));
    if (on * hit > 0.5)
        pos.y += (vh21(vec2(row, sb + 3.0)) - 0.5) * 0.014;
    pos.x += on * hit * (vh21(vec2(row + 5.0, sb)) - 0.5) * 0.012;

    vec2 p = floor(pos * grid) / grid + (0.5 / grid);
    vec3 c = HOOKED_tex(p).rgb;

    // 抖动 + 有限调色板压缩（6 级）
    float dith = (vh21(floor(pos * grid)) - 0.5) * 0.045;
    c = floor((c + dith) * 6.0 + 0.5) / 6.0;

    float g = dot(c, vec3(0.299, 0.587, 0.114));
    c = mix(vec3(g), c, 1.28);

    // CRT 扫描线 + 慢滚亮带（8bit 电视味）
    float scan = 0.88 + 0.12 * sin(pos.y * HOOKED_size.y * 3.14159 / 1.5);
    float rb = exp(-pow((pos.y - fract(T * 0.21)) * 11.0, 2.0));
    c *= scan + rb * 0.14;

    // 轻微闪烁
    c *= 0.97 + 0.03 * random;

    return vec4(clamp(c, 0.0, 1.0), 1.0);
}
