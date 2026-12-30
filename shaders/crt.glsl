//!HOOK MAIN
//!BIND HOOKED
//!DESC volta crt v6 smooth (linear light, output-pixel scanlines, rolling beam, gentle brightness)

// 配方：Lottes crt-lottes（线性光里做扫描线/掩膜/bloom，ToLinear→运算→ToSrgb）
//      + CRT-Royale scanline-functions（beam sigma 随亮度/颜色变宽）
//      + guest.r CRT-Guest-Advanced（beam_min/max、brightboost 思路）
// v6 要点：所有图案改用 target_size（输出像素）定周期 → 不再随缩放摩尔纹发抖；
//          去掉 abrupt 抖动/随机闪烁，全部改连续滚动函数 → 丝滑；
//          整体亮度按屏幕均值校准（约原画面 0.92），不刺眼。

vec3 lin(vec3 c) { return pow(max(c, 0.0), vec3(2.2)); }
vec3 gam(vec3 c) { return pow(max(c, 0.0), vec3(1.0 / 2.2)); }

vec2 crtWarp(vec2 pos)
{
    pos = pos * 2.0 - 1.0;
    float c = 0.25;
    vec2 w = vec2(0.042, 0.052) / c;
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
    float T  = float(frame) / 30.0;   // 连续时间（帧/30）
    vec2  px = 1.0 / HOOKED_size;     // 源视频 texel
    vec2  pw = crtWarp(HOOKED_pos);
    vec2  d  = pw * 2.0 - 1.0;
    float r2 = dot(d, d);

    // ── 径向色差（边缘明显、中心干净，幅度降到不刺眼）
    vec2  dir = d / max(length(d), 0.0001);
    float ca  = 0.0004 + 0.0017 * r2;
    vec3  c   = crtAt(pw);
    vec3  cr  = crtAt(pw + dir * ca);
    vec3  cb  = crtAt(pw - dir * ca);
    vec3  col = vec3(cr.r, c.g, cb.b);

    // 横向轻锐化（线性光，保住清晰度）
    vec3 cl  = crtAt(pw - vec2(px.x, 0.0));
    vec3 crr = crtAt(pw + vec2(px.x, 0.0));
    col += (col - 0.5 * (cl + crr)) * 0.26;
    col = max(col, vec3(0.0));

    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));

    // ── 辉光：亮部 halation（橙红）+ 柔 bloom，都只加不减、温和
    vec3 g1 = vec3(0.0);
    g1 += crtAt(pw + vec2( 2.2, 0.0) * px);
    g1 += crtAt(pw + vec2(-2.2, 0.0) * px);
    g1 += crtAt(pw + vec2(0.0,  2.2) * px);
    g1 += crtAt(pw + vec2(0.0, -2.2) * px);
    g1 += crtAt(pw + vec2( 1.6, 1.6) * px);
    g1 += crtAt(pw + vec2(-1.6, 1.6) * px);
    g1 += crtAt(pw + vec2( 1.6,-1.6) * px);
    g1 += crtAt(pw + vec2(-1.6,-1.6) * px);
    g1 *= 0.125;
    col += max(g1 - 0.14, vec3(0.0)) * vec3(1.45, 1.00, 0.68) * 0.40;

    vec3 g2 = vec3(0.0);
    g2 += crtAt(pw + vec2( 6.0, 0.0) * px);
    g2 += crtAt(pw + vec2(-6.0, 0.0) * px);
    g2 += crtAt(pw + vec2(0.0,  6.0) * px);
    g2 += crtAt(pw + vec2(0.0, -6.0) * px);
    g2 *= 0.25;
    col += max(g2 - 0.22, vec3(0.0)) * 0.30;

    // ── 扫描线：输出像素定周期（3px，绝无缩放摩尔纹），相位随时间缓慢下滚
    float scPhase = pw.y * target_size.y / 3.0 - T * 0.55;      // 慢速滚动扫描线
    float phase   = 0.5 + 0.5 * sin(scPhase * 6.2831853);        // 0..1
    float beam    = mix(0.52, 0.80, smoothstep(0.02, 0.55, lum));// 暗部深、亮部浅
    float scan    = mix(beam, 1.0, phase);
    col *= scan * 1.30;                                          // 线性亮度补偿（温和）

    // ── 荫栅（输出像素 3px RGB 条；暗部明显、亮部轻）
    float m = fract(pw.x * target_size.x / 3.0);
    vec3 mask = vec3(m < 0.3333 ? 1.30 : 0.80,
                     (m >= 0.3333 && m < 0.6666) ? 1.30 : 0.80,
                     m >= 0.6666 ? 1.30 : 0.80);
    float maskAmt = mix(0.50, 0.18, smoothstep(0.10, 0.60, lum));
    col *= mix(vec3(1.0), mask, maskAmt);

    // ── 经典“滚动扫描线”：一条亮扫描带自上而下匀速扫过（宽柔光 + 细亮线），两端渐隐
    float edgeFade = smoothstep(0.0, 0.10, pw.y) * smoothstep(1.0, 0.90, pw.y);
    float barPos = fract(T * 0.10);
    float dBand  = pw.y - barPos;
    float wideBar = exp(-pow(dBand * 8.5, 2.0));
    float thinBar = exp(-pow((pw.y - barPos + 0.030) * 52.0, 2.0));
    float trailBar = exp(-pow((pw.y - barPos - 0.05) * 16.0, 2.0));
    float bandLift = edgeFade * (wideBar + thinBar);
    col *= 1.0 + edgeFade * (wideBar * 0.34 + thinBar * 0.52 + trailBar * 0.22);
    col += vec3(0.30, 0.42, 0.58) * (edgeFade * thinBar) * 0.16;

    // ── 慢速 hum 波（很大周期的亮度起伏，像老电视电源哼声压出的明暗带）
    float hum = 0.5 + 0.5 * sin((pw.y * 2.0 - T * 0.22) * 6.2831853);
    col *= 0.985 + 0.030 * hum;

    // ── 平滑呼吸闪烁（无随机跳变）
    col *= 1.0 + 0.012 * sin(T * 5.0);

    // ── 暖色管味 + 轻微玻璃斜向反光
    col *= vec3(1.025, 1.0, 0.965);
    float glare = smoothstep(0.55, 0.0, abs(pw.x * 0.65 + pw.y - 0.30));
    col += vec3(0.55, 0.70, 0.95) * glare * 0.012;

    // 回 gamma（不加对比度，避免刺眼）
    vec3 outc = gam(col);

    // ── 褪色（老显像管/旧磁带味：压对比抬黑位、去饱和 20%、暖黄偏色）
    vec3 faded = outc * 0.85 + vec3(0.055, 0.052, 0.042);
    outc = mix(outc, faded, 0.65);
    float lumaF = dot(outc, vec3(0.299, 0.587, 0.114));
    outc = mix(vec3(lumaF), outc, 0.85);
    outc *= vec3(1.02, 0.99, 0.94);

    // ── 暗角 + 圆角管罩
    float vig = 1.0 - dot(d, d) * 0.15;
    vec2  cd  = abs(d);
    float rr  = length(max(cd - vec2(0.88), vec2(0.0)));
    float mask2 = 1.0 - smoothstep(0.09, 0.17, rr);
    outc *= vig * mask2;

    return vec4(clamp(outc, 0.0, 1.0), 1.0);
}
