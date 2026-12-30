//!HOOK MAIN
//!BIND HOOKED
//!DESC volta crt v3 dynamic (rolling scan bar + aperture grille + halation + sync glitch)

float vh21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec3 crtSample(vec2 pos)
{
    vec2  d  = pos * 2.0 - 1.0;
    vec2  p  = pos + d * dot(d, d) * 0.045;
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) return vec3(0.0);
    return HOOKED_tex(p).rgb;
}

vec4 hook()
{
    float T  = float(frame) / 30.0;
    vec2  pos = HOOKED_pos;

    // 每 ~4 秒偶尔来一次水平同步抖动
    float gs   = floor(T * 0.25);
    float glOn = step(0.80, vh21(vec2(gs, 3.7)));
    float glLine = fract(T * 0.7);
    float gl = exp(-pow((pos.y - glLine) * 16.0, 2.0)) * glOn;
    pos.x += sin(pos.y * 190.0 + T * 60.0) * 0.0012 + gl * sin(pos.y * 27.0 + T * 40.0) * 0.014;

    vec2  d  = pos * 2.0 - 1.0;
    float r2 = dot(d, d);
    float ca = 0.0014 + 0.0016 * r2;
    vec3  c  = crtSample(pos);
    vec3  cr = crtSample(pos + vec2(-ca, 0.0));
    vec3  cb = crtSample(pos + vec2( ca, 0.0));
    vec3  col = vec3(cr.r, c.g, cb.b);

    // halation：8 点辉光 + 暖色溢光
    vec2 px = 1.0 / HOOKED_size;
    vec3 glow = vec3(0.0);
    glow += crtSample(pos + vec2( 2.5, 0.0) * px);
    glow += crtSample(pos + vec2(-2.5, 0.0) * px);
    glow += crtSample(pos + vec2(0.0,  2.5) * px);
    glow += crtSample(pos + vec2(0.0, -2.5) * px);
    glow += crtSample(pos + vec2( 1.8, 1.8) * px);
    glow += crtSample(pos + vec2(-1.8, 1.8) * px);
    glow += crtSample(pos + vec2( 1.8,-1.8) * px);
    glow += crtSample(pos + vec2(-1.8,-1.8) * px);
    glow *= 0.125;
    col += max(glow - 0.16, 0.0) * vec3(1.15, 0.82, 0.66) * 0.9;

    // 扫描线 + 缓慢下扫的亮带（刷新束）
    float row  = pos.y * HOOKED_size.y;
    float scan = 0.78 + 0.22 * sin(row * 2.0944);
    float barPos = fract(T * 0.12);
    float bar = exp(-pow((pos.y - barPos) * 10.0, 2.0));
    col *= scan + bar * 0.22;

    // 荫栅（aperture grille）：RGB 细竖纹
    float m = fract(pos.x * HOOKED_size.x / 3.0);
    vec3 mask = vec3(m < 0.3333 ? 1.10 : 0.93,
                     (m >= 0.3333 && m < 0.6666) ? 1.10 : 0.93,
                     m >= 0.6666 ? 1.10 : 0.93);
    col *= mix(vec3(1.0), mask, 0.55);

    // 褪色 + 黑位抬升
    col = mix(col, col * 0.88 + vec3(0.045, 0.050, 0.045), 0.45);

    // 暗角 + 圆角显像管遮罩
    float vig = 1.0 - dot(d, d) * 0.20;
    vec2  cd  = abs(d);
    float rr  = length(max(cd - vec2(0.86), vec2(0.0)));
    float mask2 = 1.0 - smoothstep(0.10, 0.17, rr);
    col *= vig * mask2;

    // 轻微闪烁
    col *= 0.975 + 0.025 * random;

    return vec4(col, 1.0);
}
