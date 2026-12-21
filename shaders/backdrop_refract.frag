#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform vec2 u_origin;
uniform vec2 u_box;
uniform float u_strength;
uniform sampler2D u_tex;

out vec4 fragColor;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 localPx = px - u_origin;
  vec2 halfSize = max(u_box * 0.5, vec2(1.0));
  vec2 p = localPx - halfSize;
  float r = min(halfSize.x, halfSize.y);
  float d = sdRoundedBox(p, halfSize, r);

  float edgeDist = clamp(-d / max(r, 1.0), 0.0, 1.0);
  float rim = pow(1.0 - edgeDist, 3.0);

  vec2 dir = normalize(p + vec2(0.0001));
  vec2 warpedPx = px - dir * (rim * u_strength);

  float ca = rim * (u_strength * 0.32);
  vec2 texSz = max(u_size, vec2(1.0));
  vec2 uvR = clamp((warpedPx + dir * ca) / texSz, vec2(0.0), vec2(1.0));
  vec2 uvG = clamp(warpedPx / texSz, vec2(0.0), vec2(1.0));
  vec2 uvB = clamp((warpedPx - dir * ca) / texSz, vec2(0.0), vec2(1.0));

  float rCh = texture(u_tex, uvR).r;
  float gCh = texture(u_tex, uvG).g;
  float bCh = texture(u_tex, uvB).b;
  float aCh = texture(u_tex, uvG).a;

  fragColor = vec4(rCh, gCh, bCh, aCh);
}
