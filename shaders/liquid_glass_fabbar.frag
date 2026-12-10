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
  vec2 uv = px / u_res;

  vec2 p = px - u_lensCenter;
  float radius = max(1.0, min(u_lensHalf.x, u_lensHalf.y));
  float d = sdRoundedBox(p, u_lensHalf, radius);

  // Outer Bar Shrink when lens is pressed/dragged
  if (d > 0.0) {
    vec2 barCenter = u_res * 0.5;
    float shrink = max(0.90, 1.0 - 0.035 * u_press);
    vec2 shrunkPx = barCenter + (px - barCenter) / shrink;
    vec2 suv = shrunkPx / u_res;
    if (suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0) {
      fragColor = vec4(0.0);
      return;
    }
    fragColor = texture(u_tex, suv);
    return;
  }

  // Resting glass pill tint when not pressed
  if (u_press < 0.02) {
    vec4 base = texture(u_tex, uv);
    vec3 tintTarget = mix(vec3(0.49, 0.23, 0.93), vec3(0.75, 0.75, 0.80), u_dark);
    vec3 tinted = mix(base.rgb, tintTarget, 0.12);
    float rimRest = smoothstep(-2.0, 0.0, d) * 0.16;
    tinted = mix(tinted, vec3(1.0), rimRest);
    fragColor = vec4(tinted, max(base.a, 0.16));
    return;
  }

  // Optical Liquid Glass Lens: convex magnification + horizontal edge pinch
  float edgeDist = clamp(-d / radius, 0.0, 1.0);
  float rim = pow(1.0 - edgeDist, 4.5);

  vec2 horizDir = vec2(clamp(p.x / max(1.0, u_lensHalf.x), -1.0, 1.0), 0.0);
  vec2 zoomedPx = px - p * (0.12 * u_press);
  vec2 warpedPx = zoomedPx - horizDir * (rim * 5.5 * u_press);

  // Horizontal-only Chromatic Aberration (RGB split)
  float ca = rim * 2.5 * u_press;
  vec2 uvR = clamp((warpedPx + horizDir * ca) / u_res, vec2(0.0), vec2(1.0));
  vec2 uvG = clamp(warpedPx / u_res, vec2(0.0), vec2(1.0));
  vec2 uvB = clamp((warpedPx - horizDir * ca) / u_res, vec2(0.0), vec2(1.0));

  vec4 sR = texture(u_tex, uvR);
  vec4 sG = texture(u_tex, uvG);
  vec4 sB = texture(u_tex, uvB);

  // Alpha-safe background mixing (prevents black edge artifacts)
  vec3 bg = mix(vec3(0.97, 0.97, 0.98), vec3(0.06, 0.06, 0.07), u_dark);
  vec3 col = vec3(
    mix(bg.r, sR.r, sR.a),
    mix(bg.g, sG.g, sG.a),
    mix(bg.b, sB.b, sB.a)
  );

  // Top & bottom specular reflection + crisp glass border
  float topSpec = smoothstep(0.55, 1.0, rim) * smoothstep(0.2, -0.8, p.y / max(1.0, u_lensHalf.y)) * 0.55 * u_press;
  float botSpec = smoothstep(0.65, 1.0, rim) * smoothstep(-0.2, 0.8, p.y / max(1.0, u_lensHalf.y)) * 0.35 * u_press;
  col += vec3(topSpec + botSpec);

  float border = smoothstep(-2.0, 0.0, d) * 0.45 * u_press;
  col = mix(col, vec3(1.0), border);

  fragColor = vec4(col, max(sG.a, 0.92));
}
