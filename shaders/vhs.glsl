//!HOOK MAIN
//!BIND HOOKED
//!DESC volta vhs v3 dynamic (rolling tracking tear + head-switch noise + dropouts + chroma bleed)

float vh21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec4 hook()
{
    float T  = float(frame) / 30.0;
    vec2  pos = HOOKED_pos;
    vec2  px  = 1.0 / HOOKED_size;

    // 行抖动（磁带拉扯感）
    pos.x += sin(pos.y * 230.0 + T * 38.0) * 0.0009 + sin(pos.y * 47.0 - T * 17.0) * 0.0006;

    // 慢慢向上滚的跟踪噪声带
    float bp   = 1.0 - fract(T * 0.23 + 0.15);
    float bw   = exp(-pow((pos.y - bp) * 13.0, 2.0));
    pos.x += bw * sin(pos.y * 310.0 + T * 90.0) * 0.006;

    // 底部磁头切换噪声带
    float hsRow = smoothstep(0.962, 1.0, pos.y);
    float hsN   = vh21(vec2(floor(pos.y * 420.0), floor(T * 24.0)));
    pos.x += hsRow * (0.002 + 0.006 * hsN);

    // 色度渗漏（红蓝错位）+ 纵向柔化
    float r = HOOKED_tex(pos + vec2( 2.0 * px.x, 0.0)).r;
    float b = HOOKED_tex(pos - vec2( 2.0 * px.x, 0.0)).b;
    vec4  c = HOOKED_tex(pos);
    vec3  soft = (HOOKED_tex(pos + vec2(0.0, 2.0 * px.y)).rgb
                + HOOKED_tex(pos - vec2(0.0, 2.0 * px.y)).rgb) * 0.25 + c.rgb * 0.5;

    // 信号丢失：偶尔一行横条闪白
    float ry = floor(pos.y * 230.0);
    float rx = floor(pos.x * 80.0);
    float tb = floor(T * 12.0);
    float rowOn = step(0.992, vh21(vec2(ry, tb)));
    float seg   = step(0.55, vh21(vec2(rx, ry * 1.371 + tb)));
    float drop  = rowOn * seg;

    // 动态颗粒 + 跟踪带亮噪
    float grain = (vh21(pos * HOOKED_size + T * 61.0) - 0.5) * 0.10;
    float bandNoise = bw * (0.06 + 0.10 * vh21(vec2(pos.y * 200.0, floor(T * 24.0))));

    vec3 col = vec3(r, soft.g, b);
    col = mix(col, col * vec3(1.04, 0.97, 1.06), 0.5);
    col += grain + bandNoise;
    col += drop * 0.30;
    col += hsRow * vh21(vec2(floor(pos.x * HOOKED_size.x), floor(T * 30.0))) * 0.55;

    // 稍微提饱和
    float l = dot(col, vec3(0.299, 0.587, 0.114));
    col = mix(vec3(l), col, 1.12);

    col *= 0.985 + 0.015 * random;
    return vec4(clamp(col, 0.0, 1.4), 1.0);
}
