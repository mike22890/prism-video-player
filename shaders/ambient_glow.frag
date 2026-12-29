#version 440

layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;

layout(std140, binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    vec4  uTint;        // 主题主色（只做极轻染色）
    vec4  uVideoRect;   // xy=视频左上角, zw=视频宽高（格子内归一化）
    float uMotion;      // 1=播放中（呼吸），0=暂停/减动效（冻结）
    float uIntensity;   // 总强度
} ubuf;

layout(binding=1) uniform sampler2D source;

// 9-tap 高斯近似（纹理是 160x90 降采样，r 以视频 uv 为单位）
vec3 blur9(vec2 t, float r) {
    vec3 c = texture(source, t).rgb * 0.20;
    c += texture(source, clamp(t + vec2( r, 0.0), 0.0, 1.0)).rgb * 0.12;
    c += texture(source, clamp(t - vec2( r, 0.0), 0.0, 1.0)).rgb * 0.12;
    c += texture(source, clamp(t + vec2(0.0,  r ), 0.0, 1.0)).rgb * 0.12;
    c += texture(source, clamp(t - vec2(0.0,  r ), 0.0, 1.0)).rgb * 0.12;
    vec2 d = vec2(r, r) * 0.70710678;
    c += texture(source, clamp(t + d, 0.0, 1.0)).rgb * 0.08;
    c += texture(source, clamp(t - d, 0.0, 1.0)).rgb * 0.08;
    c += texture(source, clamp(t + vec2(-d.x,  d.y), 0.0, 1.0)).rgb * 0.08;
    c += texture(source, clamp(t + vec2( d.x, -d.y), 0.0, 1.0)).rgb * 0.08;
    return c;
}

vec3 saturateCol(vec3 c, float s) {
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(l), c, s);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec4 vr = ubuf.uVideoRect;
    if (vr.z <= 0.001 || vr.w <= 0.001) { fragColor = vec4(0.0); return; }

    // 视频矩形外的距离（uv 单位）
    vec2 dv = max(vr.xy - uv, uv - (vr.xy + vr.zw));
    float outside = length(max(dv, 0.0));
    if (outside <= 0.0) { fragColor = vec4(0.0); return; }

    // 画面回声：把整帧放大 1.16 倍后重度模糊 —— 黑边变成画面的延伸，不是平涂色。
    vec2 p = (uv - vr.xy) / vr.zw;
    vec2 pe = clamp(0.5 + (p - 0.5) * 0.86, 0.002, 0.998);
    vec3 echo = blur9(pe, 0.030);

    // 边缘主色：贴着视频边缘取色（方向感），大半径抹匀。
    vec2 euv = (clamp(uv, vr.xy + vec2(0.004), vr.xy + vr.zw - vec2(0.004)) - vr.xy) / vr.zw;
    vec3 edge = blur9(euv, 0.055);

    // 以画面回声为主、边缘主色定方向；贴视频边界的近处用边缘色（和画面接上，无硬缝），
    // 越往外越交给放大模糊的画面回声（黑边变成画面的延伸，不是平涂色）。
    float blendEcho = smoothstep(0.012, 0.095, outside);
    vec3 col = mix(edge, echo, 0.25 + 0.65 * blendEcho);
    col *= 0.86;                                    // 压暗一档：视频仍是主角
    col = saturateCol(col, 1.55);
    col = col * 1.12 + vec3(0.012);                 // 抬一点，暗画面不至于全黑
    col = mix(col, col * (0.78 + 0.42 * ubuf.uTint.rgb), 0.10);  // 极轻主题染色

    // 近边缘亮带（bloom rim）+ 慢呼吸（只动亮带，不动整幅画面）
    float rim = exp(-outside / 0.032);
    float breathe = 1.0 + ubuf.uMotion * 0.05 * (0.5 + 0.5 * sin(ubuf.uTime * 0.9));
    col += edge * rim * 0.45 * breathe;

    // 距离衰减：贴边最亮，向格子外缘渐隐
    float spread = max(0.10, min(vr.z, vr.w) * 0.90);
    float fall = exp(-outside / spread);
    // 到格子外缘再收一下，避免贴着面板边界出现硬切
    float border = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
    float edgeFade = smoothstep(0.0, 0.015, border);

    float a = clamp(fall * 1.25, 0.0, 1.0) * edgeFade * ubuf.uIntensity * (0.88 + 0.05 * ubuf.uMotion * breathe);
    a *= ubuf.qt_Opacity;
    col = min(col, vec3(1.2));
    fragColor = vec4(col * a, a);
}
