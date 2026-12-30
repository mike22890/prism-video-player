//!HOOK MAIN
//!BIND HOOKED
//!DESC volta crt v5 strong (linear-light beam + visible triad mask + radial RGB fringe + bloom + curvature + glass)

// 配方来源：Timothy Lottes crt-lottes.slang（线性光里做扫描线/掩膜/加色 bloom，Gaus 形状）
//           + guest.r CRT-Guest-Advanced（光束宽度随亮度变化、brightboost 亮度补偿）
//           全部在线性光空间运算，最后 gamma 回 sRGB —— 扫描线/辉光才压得出层次。

vec3 lin(vec3 c) { return pow(max(c, 0.0), vec3(2.2)); }
vec3 gam(vec3 c) { return pow(max(c, 0.0), vec3(1.0 / 2.2)); }

vec2 crtWarp(vec2 pos)
{
    pos = pos * 2.0 - 1.0;
    float c = 0.25;
    vec2 w = vec2(0.052, 0.066) / c;
    pos = mix(pos, vec2(pos.x * inversesqrt(1.0 - c * pos.y * pos.y),
                        pos.y * inversesqrt(1.0 - c * pos.x * pos.x)), w);
    return pos * 0.5 + 0.5;
}

vec3 crtAt(vec2 p)
{
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) return vec3(0.0);
    return lin(HOOKED_tex(p).rgb);
}

vec4 hook()
{
    float T  = float(frame) / 30.0;
    vec2  px = 1.0 / HOOKED_size;

    // 偶发水平同步抖线（约 7 秒一次）
    float gs   = floor(T * 0.14);
    float glOn = step(0.90, fract(sin(dot(vec2(gs, 3.7), vec2(127.1, 311.7))) * 43758.5453));
    float glLine = fract(T * 0.45);
    float gl = exp(-pow((HOOKED_pos.y - glLine) * 20.0, 2.0)) * glOn;
    vec2 pos = HOOKED_pos;
    pos.x += gl * sin(HOOKED_pos.y * 30.0 + T * 20.0) * 0.006;

    vec2 pw = crtWarp(pos);
    vec2 d  = pw * 2.0 - 1.0;
    float r2 = dot(d, d);

    // ── 径向色差（明显，但中心干净保字）：外圈 r 往外、b 往里
    vec2  dir = d / max(length(d), 0.0001);
    float ca  = 0.0005 + 0.0030 * r2;
    vec3  c   = crtAt(pw);
    vec3  cr  = crtAt(pw + dir * ca);
    vec3  cb  = crtAt(pw - dir * ca);
    vec3  col = vec3(cr.r, c.g, cb.b);

    // 横向轻锐化（线性，补偿采样软度）
    vec3 cl  = crtAt(pw - vec2(px.x, 0.0));
    vec3 crr = crtAt(pw + vec2(px.x, 0.0));
    col += (col - 0.5 * (cl + crr)) * 0.32;
    col = max(col, vec3(0.0));

    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));

    // ── 亮部 halation（橙红光晕）+ 大范围柔 bloom，都只加不减
    vec3 g1 = vec3(0.0);
    g1 += crtAt(pw + vec2( 2.4, 0.0) * px);
    g1 += crtAt(pw + vec2(-2.4, 0.0) * px);
    g1 += crtAt(pw + vec2(0.0,  2.4) * px);
    g1 += crtAt(pw + vec2(0.0, -2.4) * px);
    g1 += crtAt(pw + vec2( 1.8, 1.8) * px);
    g1 += crtAt(pw + vec2(-1.8, 1.8) * px);
    g1 += crtAt(pw + vec2( 1.8,-1.8) * px);
    g1 += crtAt(pw + vec2(-1.8,-1.8) * px);
    g1 *= 0.125;
    col += max(g1 - 0.10, vec3(0.0)) * vec3(1.60, 1.05, 0.65) * 0.55;

    vec3 g2 = vec3(0.0);
    g2 += crtAt(pw + vec2( 7.0, 0.0) * px);
    g2 += crtAt(pw + vec2(-7.0, 0.0) * px);
    g2 += crtAt(pw + vec2(0.0,  7.0) * px);
    g2 += crtAt(pw + vec2(0.0, -7.0) * px);
    g2 *= 0.25;
    col += max(g2 - 0.16, vec3(0.0)) * 0.55;

    // ── 扫描线（线性空间，亮度自适应光束）：暗部线深，亮部仍保留纹理
    float row   = pw.y * HOOKED_size.y;
    float phase = 0.5 + 0.5 * sin(row * 2.0944);              // 3px 周期
    float beam  = mix(0.32, 0.68, smoothstep(0.0, 0.55, lum));
    float scan  = mix(beam, 1.0, phase);
    col *= scan * 1.78;                                        // 线性亮度补偿

    // ── 荫栅 RGB 三色条（线性、可见；亮部弱一点但依然在）
    float m = fract(pw.x * HOOKED_size.x / 3.0);
    vec3 mask = vec3(m < 0.3333 ? 1.45 : 0.70,
                     (m >= 0.3333 && m < 0.6666) ? 1.45 : 0.70,
                     m >= 0.6666 ? 1.45 : 0.70);
    float maskAmt = mix(0.58, 0.24, smoothstep(0.10, 0.60, lum));
    col *= mix(vec3(1.0), mask, maskAmt);

    // ── 下扫亮带 + 极轻呼吸闪烁
    float bar = exp(-pow((pw.y - fract(T * 0.12)) * 11.0, 2.0));
    col *= 1.0 + bar * 0.35;
    col *= 0.985 + 0.020 * random;

    // ── 暖色偏管味 + 玻璃斜向反光
    col *= vec3(1.03, 1.0, 0.955);
    float glare = smoothstep(0.55, 0.0, abs(pw.x * 0.65 + pw.y - 0.30));
    col += vec3(0.55, 0.70, 0.95) * glare * 0.020;

    // ── 回 gamma + 对比度微调
    vec3 outc = gam(col);
    outc = (outc - 0.5) * 1.03 + 0.5;

    // ── 暗角 + 圆角显像管遮罩
    float vig = 1.0 - dot(d, d) * 0.18;
    vec2  cd  = abs(d);
    float rr  = length(max(cd - vec2(0.86), vec2(0.0)));
    float mask2 = 1.0 - smoothstep(0.10, 0.18, rr);
    outc *= vig * mask2;

    return vec4(clamp(outc, 0.0, 1.0), 1.0);
}
