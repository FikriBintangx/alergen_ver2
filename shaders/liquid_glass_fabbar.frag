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

  // Outer Bar Shrink: entire pill bar shrinks cleanly inside padded canvas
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

  // Resting glass capsule when not pressed
  if (u_press < 0.02) {
    vec4 base = texture(u_tex, px / u_res);
    vec3 tintTarget = mix(vec3(0.49, 0.23, 0.93), vec3(0.75, 0.75, 0.82), u_dark);
    vec3 tinted = mix(base.rgb, tintTarget, 0.14);
    float rimRest = smoothstep(-2.0, 0.0, d) * 0.18;
    tinted = mix(tinted, vec3(1.0), rimRest);
    float restAlpha = max(base.a, 0.14);
    fragColor = vec4(tinted * restAlpha, restAlpha);
    return;
  }

  // Optical Liquid Glass Lens (allows offside protrusion outside pill bounds)
  float edgeDist = clamp(-d / radius, 0.0, 1.0);
  float rim = pow(1.0 - edgeDist, 4.0);

  vec2 horizDir = vec2(clamp(p.x / max(1.0, u_lensHalf.x), -1.0, 1.0), 0.0);
  vec2 radialDir = normalize(p + vec2(0.0001));
  vec2 zoomedPx = px - p * (0.16 * u_press);
  vec2 warpedPx = zoomedPx - horizDir * (rim * 6.5 * u_press) - radialDir * (rim * 2.0 * u_press);

  // Horizontal-only Chromatic Aberration (RGB split along lens edges)
  float ca = rim * 3.8 * u_press;
  vec2 uvR = clamp((warpedPx + horizDir * ca) / u_res, vec2(0.0), vec2(1.0));
  vec2 uvG = clamp(warpedPx / u_res, vec2(0.0), vec2(1.0));
  vec2 uvB = clamp((warpedPx - horizDir * ca) / u_res, vec2(0.0), vec2(1.0));

  vec4 sR = texture(u_tex, uvR);
  vec4 sG = texture(u_tex, uvG);
  vec4 sB = texture(u_tex, uvB);

  // Translucent crystal glass base for offside region (where texture alpha is 0)
  vec3 offsideGlass = mix(vec3(0.95, 0.96, 0.99), vec3(0.14, 0.15, 0.20), u_dark);
  vec3 col = vec3(
    mix(offsideGlass.r, sR.r, sR.a),
    mix(offsideGlass.g, sG.g, sG.a),
    mix(offsideGlass.b, sB.b, sB.a)
  );

  // Prismatic rim tint + top/bottom specular reflections
  float topSpec = smoothstep(0.45, 1.0, rim) * smoothstep(0.3, -0.85, p.y / max(1.0, u_lensHalf.y)) * 0.60 * u_press;
  float botSpec = smoothstep(0.55, 1.0, rim) * smoothstep(-0.3, 0.85, p.y / max(1.0, u_lensHalf.y)) * 0.42 * u_press;
  vec3 prism = vec3(rim * 0.12, rim * 0.05, rim * 0.16) * u_press;
  col += vec3(topSpec + botSpec) + prism;

  float border = smoothstep(-2.4, 0.0, d) * 0.55 * u_press;
  col = mix(col, vec3(1.0), border);

  // Offside region remains semi-translucent glass over content; pill area stays crisp
  float outA = clamp(max(sG.a, 0.26 * u_press + (topSpec + botSpec + border) * 0.72), 0.0, 1.0);
  fragColor = vec4(col * outA, outA);
}
