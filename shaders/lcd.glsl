//!HOOK MAIN
//!BIND HOOKED
//!DESC volta gameboy lcd v3 dynamic (row refresh sweep + ghost drift + backlight flicker + row glitch)

float vh21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec4 hook()
{
    float T    = float(frame) / 30.0;
    vec2  pos  = HOOKED_pos;
    vec2  grid = vec2(160.0, 144.0);

    // 偶发一行错位（排线/响应小故障）
    float rg = step(0.93, vh21(vec2(floor(T * 0.45), 5.3)));
    float rowId = floor(pos.y * grid.y);
    if (rg > 0.5 && vh21(vec2(rowId, floor(T * 0.45))) > 0.93)
        pos.x += (vh21(vec2(rowId, 3.1)) - 0.5) * 2.0 / grid.x;

    vec2 p = floor(pos * grid) / grid + (0.5 / grid);

    vec3 c = HOOKED_tex(p).rgb;
    float g = dot(c, vec3(0.299, 0.587, 0.114));

    // 四阶 DMG 绿
    vec3 dark   = vec3(0.06, 0.22, 0.06);
    vec3 mdark  = vec3(0.19, 0.47, 0.16);
    vec3 mlight = vec3(0.45, 0.70, 0.30);
    vec3 light  = vec3(0.68, 0.88, 0.44);
    vec3 col;
    if (g < 0.25)      col = dark;
    else if (g < 0.5)  col = mdark;
    else if (g < 0.75) col = mlight;
    else               col = light;

    // 残影（LCD 响应慢）：偏移量随帧缓慢漂 = 相位拖尾
    vec2 drift = vec2(sin(T * 1.7), cos(T * 1.3)) * 1.4;
    vec3 ghost = HOOKED_tex(p + drift / grid).rgb;
    float gg = dot(ghost, vec3(0.299, 0.587, 0.114));
    col = mix(col, col * (0.82 + 0.36 * gg), 0.28);

    // 像素栅格
    vec2 cell = fract(pos * grid);
    float mask = (cell.x > 0.92 || cell.y > 0.92) ? 0.86 : 1.0;
    col *= mask;

    // 逐行刷新扫描：一条亮行自上而下
    float scanRow = fract(T * 0.35) * grid.y;
    float sweep = exp(-pow((rowId - scanRow) * 0.55, 2.0));
    col *= 1.0 + sweep * 0.10;

    // 背光呼吸（很轻）
    col *= 0.96 + 0.04 * sin(T * 2.0) + 0.02 * random;

    return vec4(col, 1.0);
}
