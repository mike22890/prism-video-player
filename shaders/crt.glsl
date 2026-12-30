//!HOOK MAIN
//!BIND HOOKED
//!DESC volta crt v4 clarity-first (Guest-Advanced style beam/mask, gentle warp, halation, rolling scan)

// 借鉴 CRT-Guest-Advanced (guest.r 2018-2025) 的思路：
//  1) 光束宽度随亮度变（暗处窄亮处宽），而不是一刀切压暗扫描线 -> 文字/亮部依然清楚
//  2) 荫栅/掩膜强度随亮度衰减：亮画面不打格，暗部才显纹理 -> 避免把字切碎
//  3) 亮度补偿（brightboost 思路）：压了扫描线就补回平均亮度，画面不发灰
//  4) 曲率用 Guest 的 inverse-sqrt warp 且调小，清晰度优先；色差只留边缘一丁点
//  5) 辉光只做加色 halation，不糊底图；亮部与暗部分开处理

float vh21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec2 crtWarp(vec2 pos)
{
    pos = pos * 2.0 - 1.0;
    float c = 0.25;
    vec2 w = vec2(0.026, 0.034) / c;
    pos = mix(pos, vec2(pos.x * inversesqrt(1.0 - c * pos.y * pos.y),
                        pos.y * inversesqrt(1.0 - c * pos.x * pos.x)), w);
    return pos * 0.5 + 0.5;
}

vec3 crtAt(vec2 pos)
{
    if (pos.x < 0.0 || pos.x > 1.0 || pos.y < 0.0 || pos.y > 1.0) return vec3(0.0);
    return HOOKED_tex(pos).rgb;
}

vec4 hook()
{
    float T  = float(frame) / 30.0;
    vec2  px = 1.0 / HOOKED_size;

    // ── 极轻微的水平同步抖动（约 7 秒一次细线，幅度小到不破坏可读性）
    float gs   = floor(T * 0.14);
    float glOn = step(0.90, vh21(vec2(gs, 3.7)));
    float glLine = fract(T * 0.45);
    float gl = exp(-pow((HOOKED_pos.y - glLine) * 22.0, 2.0)) * glOn;
    vec2 pos = HOOKED_pos;
    pos.x += gl * sin(HOOKED_pos.y * 30.0 + T * 20.0) * 0.006;

    vec2 pw = crtWarp(pos);

    // ── 边缘色差：只在外圈有一点点，而且不偏到糊字
    vec2  d  = pw * 2.0 - 1.0;
    float r2 = dot(d, d);
    float ca = (0.0004 + 0.0007 * r2) * (pw.x - 0.5) * 2.0;
    vec3  c  = crtAt(pw);
    vec3  cr = crtAt(pw + vec2(ca, 0.0));
    vec3  cb = crtAt(pw - vec2(ca, 0.0));
    vec3  col = vec3(cr.r, c.g, cb.b);

    // ── 轻锐化（横向亮度增强，抵消采样软度提高清晰度；幅度小不产生白边）
    vec3 cl = crtAt(pw - vec2(px.x, 0.0));
    vec3 crr = crtAt(pw + vec2(px.x, 0.0));
    col += (col - 0.5 * (cl + crr)) * 0.24;
    col = max(col, vec3(0.0));

    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));

    // ── Halation：高亮才溢光，只加不减，不碰底图
    vec3 glow = vec3(0.0);
    glow += crtAt(pw + vec2( 2.0, 0.0) * px);
    glow += crtAt(pw + vec2(-2.0, 0.0) * px);
    glow += crtAt(pw + vec2(0.0,  2.0) * px);
    glow += crtAt(pw + vec2(0.0, -2.0) * px);
    glow += crtAt(pw + vec2( 1.5, 1.5) * px);
    glow += crtAt(pw + vec2(-1.5, 1.5) * px);
    glow += crtAt(pw + vec2( 1.5,-1.5) * px);
    glow += crtAt(pw + vec2(-1.5,-1.5) * px);
    glow *= 0.125;
    col += max(glow - 0.45, vec3(0.0)) * vec3(1.20, 0.92, 0.74) * 0.75;

    // ── 扫描线：亮度自适应光束（Guest beam_min/max 思路）
    //    暗部线更明显、亮部线变宽变淡 —— 白字和细节不被切成黑条
    float row   = pw.y * HOOKED_size.y;
    float phase = 0.5 + 0.5 * sin(row * 2.0944);          // 0..1, 3px 周期
    float beam  = mix(0.72, 0.90, smoothstep(0.05, 0.75, lum)); // 暗处压多点，亮处保留
    float scan  = mix(beam, 1.0, phase);
    col *= scan;

    // 亮度补偿（brightboost）：把扫描线吃掉的平均亮度补回来，黑位也别死
    col = col * 1.16 + vec3(0.010, 0.012, 0.010);

    // ── 荫栅掩膜：暗部明显、亮部几乎不打格（避免把字切碎）；3px 一组 RGB
    float m = fract(pw.x * HOOKED_size.x / 3.0);
    vec3 mask = vec3(m < 0.3333 ? 1.06 : 0.96,
                     (m >= 0.3333 && m < 0.6666) ? 1.06 : 0.96,
                     m >= 0.6666 ? 1.06 : 0.96);
    float maskAmt = mix(0.55, 0.14, smoothstep(0.15, 0.80, lum));
    col *= mix(vec3(1.0), mask, maskAmt);

    // ── 慢速刷新亮带（很淡）+ 极轻闪烁
    float barPos = fract(T * 0.11);
    float bar = exp(-pow((pw.y - barPos) * 12.0, 2.0));
    col *= 1.0 + bar * 0.14;
    col *= 0.99 + 0.010 * random;

    // ── 轻微褪色（不抬太多，保持对比与锐利）
    col = mix(col, col * 0.94 + vec3(0.020, 0.022, 0.020), 0.35);

    // ── 暗角 + 显像管圆角遮罩（柔边）
    float vig = 1.0 - dot(d, d) * 0.17;
    vec2  cd  = abs(d);
    float rr  = length(max(cd - vec2(0.90), vec2(0.0)));
    float mask2 = 1.0 - smoothstep(0.08, 0.16, rr);

    col *= vig * mask2;
    return vec4(clamp(col, 0.0, 1.0), 1.0);
}
