#include <flutter/runtime_effect.glsl>

uniform vec2 u_res;
uniform vec2 u_lensCenter;
uniform vec2 u_lensHalf;
uniform float u_press;
uniform float u_dark;
uniform float u_hideOuter;
uniform vec2 u_barHalf;   // half size shape (bar / fab)
uniform float u_time;     // detik
uniform float u_energy;   // 0..1.3 liquid energy (press + velocity)
uniform float u_vel;      // -1..1 arah drag
uniform float u_dpr;
uniform sampler2D u_tex;

out vec4 fragColor;

vec3 rainbow(float h) {
  return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 p = px - u_lensCenter;
  float radius = max(1.0, min(u_lensHalf.x, u_lensHalf.y));
  float d = sdRoundedBox(p, u_lensHalf, radius);

  if (d > 0.0) {
    // ---- Layer 2: liquid glass outer shell (bar / fab) ----
    vec2 barCenter = u_res * 0.5;
    float shrink = max(0.86, 1.0 - 0.065 * max(u_press, 0.0));
    vec2 bh = u_barHalf * shrink;
    float br = min(bh.x, bh.y);
    vec2 q = px - barCenter;

    // Jelly wobble (travelling wave) + velocity lean
    float wobAmp = u_energy * 1.6 * u_dpr;
    float wave = sin(q.x * 0.055 / u_dpr - u_time * 7.0) * 0.6 + sin(q.x * 0.021 / u_dpr + u_time * 4.3) * 0.4;
    vec2 qw = q + vec2(0.0, wave * wobAmp * sign(q.y));
    qw.x -= u_vel * 2.5 * u_dpr * (q.y / max(1.0, bh.y));

    float bd = sdRoundedBox(qw, bh, br);
    float aa = smoothstep(0.9, -0.9, bd);
    if (aa <= 0.0) { fragColor = vec4(0.0); return; }

    vec2 e = vec2(1.0, 0.0);
    vec2 nrm = normalize(vec2(
      sdRoundedBox(qw + e.xy, bh, br) - sdRoundedBox(qw - e.xy, bh, br),
      sdRoundedBox(qw + e.yx, bh, br) - sdRoundedBox(qw - e.yx, bh, br)
    ) + vec2(1e-5));

    float t = clamp(-bd / max(1.0, br * 0.55), 0.0, 1.0);
    float rim = pow(1.0 - t, 2.6);

    // Rim di dekat bubble yang sedang bergerak lebih bengkok & terang
    float lx = (px.x - u_lensCenter.x) / max(1.0, u_lensHalf.x * 1.9);
    float near = exp(-lx * lx) * clamp(u_press, 0.0, 1.0) * (1.0 - u_hideOuter);

    float refr = (1.4 + 3.2 * u_energy + 2.0 * near) * u_dpr;
    vec2 warped = barCenter + q / shrink - nrm * rim * refr;
    float ca = rim * (0.6 + 1.8 * u_energy + 1.2 * near) * u_dpr;

    vec4 sR = texture(u_tex, clamp((warped + nrm * ca) / u_res, 0.0, 1.0));
    vec4 sG = texture(u_tex, clamp(warped / u_res, 0.0, 1.0));
    vec4 sB = texture(u_tex, clamp((warped - nrm * ca) / u_res, 0.0, 1.0));
    vec3 iconRgb = vec3(sR.r, sG.g, sB.b);
    float iconA = max(sG.a, max(sR.a, sB.a));

    // Specular lembut + garis cahaya tipis di pinggir (ala iOS 26)
    float topSpec = pow(rim, 1.6) * smoothstep(-0.2, 0.9, -nrm.y) * mix(0.10, 0.08, u_dark);
    float botSpec = pow(rim, 2.2) * smoothstep(-0.2, 0.9, nrm.y) * mix(0.05, 0.04, u_dark);
    float sheen = rim * (0.01 + 0.10 * u_energy + 0.16 * near);
    float edgeLine = smoothstep(-1.6 * u_dpr, -0.2 * u_dpr, bd);
    float keyL = pow(max(0.0, dot(nrm, normalize(vec2(-0.55, -0.85)))), 2.0);
    float fillL = pow(max(0.0, dot(nrm, normalize(vec2(0.55, 0.85)))), 3.0);
    float edgeLight = edgeLine * (0.07 + 0.42 * keyL + 0.22 * fillL);
    float hl = clamp((topSpec + botSpec + sheen + edgeLight) * aa, 0.0, 0.85);
    // Pelangi di bibir bar, makin kuat di dekat lensa yang sedang digeser
    vec3 prism = rainbow(fract(px.x / max(1.0, u_res.x) * 1.4 + u_time * 0.2)) *
                 rim * (0.10 * u_energy + 0.30 * near * smoothstep(0.22, 1.0, u_press)) * aa;

    vec3 rgb = iconRgb * aa * (1.0 - hl) + vec3(hl) + prism * (1.0 - hl);
    float a = clamp(iconA * aa * (1.0 - hl) + hl + prism.b * 0.5, 0.0, 1.0);
    fragColor = vec4(min(rgb, vec3(a)), a);
    return;
  }

  // ---- Layer 3: active lens / bubble ----
  vec3 tabBubbleCol = mix(vec3(1.0), vec3(0.26, 0.26, 0.28), u_dark);
  vec3 fabBubbleCol = mix(vec3(0.96, 0.96, 0.97), vec3(0.22, 0.22, 0.24), u_dark);
  vec3 bubbleCol = mix(tabBubbleCol, fabBubbleCol, u_hideOuter);

  if (u_press < 0.02) {
    vec4 icon = texture(u_tex, px / u_res);
    float aa = smoothstep(1.2, -1.2, d);
    // Lensa diam: bening (ala iOS 26), bukan bubble padat.
    float bAlpha = mix(mix(0.30, 0.16, u_dark), mix(0.26, 0.14, u_dark), u_hideOuter) * aa;
    float edgeGlow = smoothstep(-2.0, -0.4, d) * mix(0.12, 0.16, u_dark) * aa;
    vec3 premulBubble = mix(bubbleCol, vec3(1.0), edgeGlow) * bAlpha;
    vec3 outRgb = premulBubble * (1.0 - icon.a) + icon.rgb;
    float outA = clamp(max(bAlpha, icon.a), 0.0, 1.0);
    fragColor = vec4(min(outRgb, vec3(outA)), outA);
    return;
  }

  // ---- Lensa aktif (enhanced, ala navbar iOS 26 di video) ----
  // Bening di tengah, garis tipis di pinggir, ikon sedikit diperbesar;
  // saat ditekan/digeser: lensa membesar, pinggir membengkok kuat
  // dengan pelangi (chromatic aberration).
  float pr = clamp(u_press, 0.0, 1.0);
  // Efek kuat cuma saat benar-benar ditekan (diam = press 0.18).
  float pr2 = smoothstep(0.22, 1.0, pr);
  float edgeDist = clamp(-d / radius, 0.0, 1.0);
  float rim = pow(1.0 - edgeDist, 3.2);
  vec2 radialDir = normalize(p + vec2(0.0001));
  vec2 lensN = normalize(p / max(u_lensHalf, vec2(1.0)) + vec2(0.0001));

  vec2 zoomedPx = px - p * (0.04 + 0.13 * pr2);
  vec2 warpedPx = zoomedPx - radialDir * rim * (1.0 + 8.0 * pr2);

  float ca = rim * (0.25 + 5.0 * pr2);
  vec4 sR = texture(u_tex, clamp((warpedPx + radialDir * ca) / u_res, vec2(0.0), vec2(1.0)));
  vec4 sG = texture(u_tex, clamp(warpedPx / u_res, vec2(0.0), vec2(1.0)));
  vec4 sB = texture(u_tex, clamp((warpedPx - radialDir * ca) / u_res, vec2(0.0), vec2(1.0)));

  // Garis cahaya tipis (terang kiri-atas & kanan-bawah) + garis gelap dalam
  float aaL = smoothstep(1.0, -1.0, d);
  float edgeLine = smoothstep(-1.8, -0.3, d) * aaL;
  float keyL = pow(max(0.0, dot(lensN, normalize(vec2(-0.55, -0.85)))), 2.0);
  float fillL = pow(max(0.0, dot(lensN, normalize(vec2(0.55, 0.85)))), 3.0);
  float edgeLight = edgeLine * (0.10 + 0.55 * keyL + 0.30 * fillL);
  float darkLine = smoothstep(-5.0, -3.0, d) * (1.0 - smoothstep(-2.4, -1.4, d)) *
                   mix(0.12, 0.38, u_dark) * aaL;

  // Specular lebar halus saat ditekan
  float topSpec = smoothstep(0.42, 1.0, rim) * smoothstep(0.3, -0.85, p.y / max(1.0, u_lensHalf.y)) * 0.30 * pr2;
  float botSpec = smoothstep(0.52, 1.0, rim) * smoothstep(-0.3, 0.85, p.y / max(1.0, u_lensHalf.y)) * 0.20 * pr2;

  // Pelangi di pinggir lensa
  float ang = atan(lensN.y, lensN.x) / 6.2831853;
  float prismBand = smoothstep(-6.0, -0.5, d) * aaL;
  vec3 prism = rainbow(fract(ang + u_time * 0.25)) * prismBand * (0.04 + 0.40 * pr2);

  float bAlpha = mix(0.16, 0.08, u_dark) * aaL;
  vec3 premulGlass = bubbleCol * bAlpha;
  premulGlass *= (1.0 - darkLine);
  float baseA = bAlpha + darkLine * (1.0 - bAlpha);

  vec3 iconAlpha = vec3(sR.a, sG.a, sB.a) * aaL;
  vec3 iconPremul = vec3(sR.r, sG.g, sB.b) * aaL;

  float light = edgeLight + topSpec + botSpec;
  vec3 outRgb = premulGlass * (vec3(1.0) - iconAlpha) + iconPremul + vec3(light) + prism;
  float outA = clamp(max(baseA, sG.a * aaL) + light + max(prism.r, max(prism.g, prism.b)) * 0.6, 0.0, 1.0);
  fragColor = vec4(min(outRgb, vec3(outA)), outA);
}
