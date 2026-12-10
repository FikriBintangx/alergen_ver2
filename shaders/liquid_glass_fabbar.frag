#include <flutter/runtime_effect.glsl>

uniform vec2 u_res;
uniform vec2 u_lensCenter;
uniform vec2 u_lensHalf;
uniform float u_press;
uniform float u_dark;
uniform sampler2D u_tex;

out vec4 fragColor;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 p = px - u_lensCenter;
  float radius = max(1.0, min(u_lensHalf.x, u_lensHalf.y));
  float d = sdRoundedBox(p, u_lensHalf, radius);

  // Outer icons/labels shrink cleanly with the outer bar container when pressed
  if (d > 0.0) {
    vec2 barCenter = u_res * 0.5;
    float shrink = max(0.86, 1.0 - 0.065 * u_press);
    vec2 shrunkPx = barCenter + (px - barCenter) / shrink;
    vec2 suv = shrunkPx / u_res;
    if (suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0) {
      fragColor = vec4(0.0);
      return;
    }
    fragColor = texture(u_tex, suv);
    return;
  }

  // Swapped active/drag bubble fill (brighter luminous glass vs muted outer bar)
  vec3 bubbleCol = mix(vec3(1.0, 1.0, 1.0), vec3(0.24, 0.25, 0.34), u_dark);

  // Resting active bubble capsule
  if (u_press < 0.02) {
    vec4 icon = texture(u_tex, px / u_res);
    float bAlpha = mix(0.92, 0.78, u_dark);
    float restRim = smoothstep(-2.0, 0.0, d) * mix(0.18, 0.26, u_dark);
    vec3 premulBubble = mix(bubbleCol, vec3(1.0), restRim) * bAlpha;
    vec3 outRgb = premulBubble * (1.0 - icon.a) + icon.rgb;
    float outA = clamp(max(bAlpha, icon.a), 0.0, 1.0);
    fragColor = vec4(min(outRgb, vec3(outA)), outA);
    return;
  }

  // Active / Dragging Optical Liquid Glass Lens (wide horizontal capsule + offside bulge)
  float edgeDist = clamp(-d / radius, 0.0, 1.0);
  float rim = pow(1.0 - edgeDist, 4.0);

  vec2 horizDir = vec2(clamp(p.x / max(1.0, u_lensHalf.x), -1.0, 1.0), 0.0);
  vec2 radialDir = normalize(p + vec2(0.0001));
  vec2 zoomedPx = px - p * (0.16 * u_press);
  vec2 warpedPx = zoomedPx - horizDir * (rim * 7.5 * u_press) - radialDir * (rim * 2.0 * u_press);

  // Horizontal-only Chromatic Aberration (RGB split on refracted icons & rim)
  float ca = rim * 4.0 * u_press;
  vec2 uvR = clamp((warpedPx + horizDir * ca) / u_res, vec2(0.0), vec2(1.0));
  vec2 uvG = clamp(warpedPx / u_res, vec2(0.0), vec2(1.0));
  vec2 uvB = clamp((warpedPx - horizDir * ca) / u_res, vec2(0.0), vec2(1.0));

  vec4 sR = texture(u_tex, uvR);
  vec4 sG = texture(u_tex, uvG);
  vec4 sB = texture(u_tex, uvB);

  // Specular reflection + prismatic rainbow edge + glass border
  float topSpec = smoothstep(0.45, 1.0, rim) * smoothstep(0.3, -0.85, p.y / max(1.0, u_lensHalf.y)) * 0.58 * u_press;
  float botSpec = smoothstep(0.55, 1.0, rim) * smoothstep(-0.3, 0.85, p.y / max(1.0, u_lensHalf.y)) * 0.40 * u_press;
  float border = smoothstep(-2.4, 0.0, d) * 0.55 * u_press;
  vec3 prism = vec3(rim * 0.14, rim * 0.06, rim * 0.18) * u_press;

  float bAlpha = mix(0.68, 0.58, u_dark);
  vec3 glassCol = clamp(bubbleCol + prism, 0.0, 1.0);
  vec3 premulGlass = glassCol * bAlpha;

  vec3 iconAlpha = vec3(sR.a, sG.a, sB.a);
  vec3 iconPremul = vec3(sR.r, sG.g, sB.b);

  float outA = clamp(max(bAlpha, max(sG.a, topSpec + botSpec + border)), 0.0, 1.0);
  vec3 outRgb = premulGlass * (vec3(1.0) - iconAlpha) + iconPremul + vec3(topSpec + botSpec + border * 0.75) * outA;

  fragColor = vec4(min(outRgb, vec3(outA)), outA);
}
