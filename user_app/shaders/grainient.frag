#version 460 core
#include <flutter/runtime_effect.glsl>

// Ported from React Bits <Grainient /> (OKLab satin-folded drifting silk + film grain)
uniform vec2 uSize;
uniform float uTime;
uniform float uReveal;
uniform float uFlow;
uniform float uScale;
uniform float uSilk;
uniform float uGrain;
uniform float uFrame;
uniform float uAngleRad;
uniform float uBands;
uniform float uSoftness;
uniform float uContrast;
uniform float uSaturation;
uniform float uLightMode;
uniform vec4 uTouch;
uniform vec4 uSwirl;
uniform vec3 uC0;
uniform vec3 uC1;
uniform vec3 uC2;
uniform vec3 uC3;
uniform vec3 uC4;

out vec4 fragColor;

vec2 hash2(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.103, 0.0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.xx + q.yz) * q.zy) * 2.0 - 1.0;
}

float hash1(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float a = dot(hash2(i), f);
  float b = dot(hash2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
  float c = dot(hash2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
  float d = dot(hash2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));
  return 0.5 + 0.5 * mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

vec2 drift(vec2 p, float t) {
  vec2 w1 = vec2(
    noise(p * 0.85 + vec2(t * 0.11, t * 0.07)),
    noise(p * 0.85 + vec2(4.1, 1.7) - vec2(t * 0.08, t * 0.12))
  );
  vec2 w2 = vec2(
    noise(p * 1.55 + w1 * 1.8 + vec2(1.3, 7.1) + t * 0.05),
    noise(p * 1.55 + w1 * 1.8 + vec2(6.4, 2.2) - t * 0.06)
  );
  return (w1 - 0.5) * 1.1 + (w2 - 0.5) * 0.55;
}

vec2 warp(vec2 p, vec2 dir, float settle) {
  vec2 q = p / max(uScale, 0.25);
  q += vec2(-dir.y, dir.x) * uTime * 0.45;
  return p + drift(q, uTime) * uFlow * uScale * settle;
}

float fieldCoord(vec2 p, vec2 dir, float extent, float settle) {
  vec2 w = warp(p, dir, settle);
  return dot(w, dir) / max(extent, 0.001) + 0.5;
}

vec3 labToRgb(vec3 lab) {
  float l = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
  float m = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
  float s = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;
  l = l * l * l;
  m = m * m * m;
  s = s * s * s;
  return vec3(
    4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
  );
}

vec3 encodeSrgb(vec3 c) {
  c = clamp(c, 0.0, 1.0);
  return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

vec3 sampleRamp(float s) {
  float scaled = clamp(s, 0.0, 1.0) * 4.0;
  float idx = min(floor(scaled), 3.0);
  float f = scaled - idx;
  float edge = max(uSoftness * 0.5, 0.002);
  float shaped = smoothstep(0.5 - edge, 0.5 + edge, f);
  vec3 a = uC0;
  vec3 b = uC1;
  if (idx >= 2.5) {
    a = uC3; b = uC4;
  } else if (idx >= 1.5) {
    a = uC2; b = uC3;
  } else if (idx >= 0.5) {
    a = uC1; b = uC2;
  }
  return mix(a, b, shaped);
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 uv = vec2(px.x / max(uSize.x, 1.0), 1.0 - px.y / max(uSize.y, 1.0));
  float aspect = max(uSize.x, 1.0) / max(uSize.y, 1.0);
  vec2 p = (uv - 0.5) * vec2(aspect, 1.0);

  // Interactive finger stir
  if (length(uTouch.zw) > 0.0001) {
    vec2 d = p - uTouch.xy;
    p -= uTouch.zw * exp(-dot(d, d) / 0.055);
  }

  // Interactive click/tap swirl
  if (abs(uSwirl.z) > 0.0001) {
    vec2 d = p - uSwirl.xy;
    float a = uSwirl.z * exp(-dot(d, d) / max(uSwirl.w * uSwirl.w, 0.001));
    float cs = cos(a);
    float sn = sin(a);
    p = uSwirl.xy + mat2(cs, -sn, sn, cs) * d;
  }

  vec2 dir = vec2(sin(uAngleRad), cos(uAngleRad));
  float extent = aspect * abs(dir.x) + abs(dir.y);
  float settle = uReveal * uReveal * (3.0 - 2.0 * uReveal);

  float raw = fieldCoord(p, dir, extent, settle);
  float s = raw;
  if (uBands > 1.0) {
    s *= uBands;
    float cycle = floor(s);
    s = fract(s);
    if (mod(cycle, 2.0) > 0.5) s = 1.0 - s;
  }

  vec3 lab = sampleRamp(s);

  if (uSilk > 0.001) {
    float dx = fieldCoord(p + vec2(0.004, 0.0), dir, extent, settle) - raw;
    float dy = fieldCoord(p + vec2(0.0, 0.004), dir, extent, settle) - raw;
    vec2 grad = vec2(dx, dy) / 0.004;
    vec2 slope = grad * sin(3.14159265 * clamp(raw, 0.0, 1.0) * uBands) * uSilk * 4.0;
    vec3 normal = normalize(vec3(-slope, 1.0));
    vec3 light = normalize(vec3(-dir.y, dir.x, 1.2));
    float diffuse = dot(normal, light) - light.z;
    lab = uC0 + (lab - uC0) * (1.0 + (diffuse * 0.35 + max(diffuse, 0.0) * diffuse * 0.6) * uSilk);
  }

  lab = mix(uC0, lab, smoothstep(0.0, 1.0, uReveal * 1.5 - length(uv - 0.5) * 0.6));
  lab.x = (lab.x - 0.55) * uContrast + 0.55;
  lab.yz *= uSaturation;

  vec3 color = encodeSrgb(labToRgb(lab));

  // Filmic grain weighted in midtones
  vec2 pixel = px + uFrame * vec2(17.0, 59.0);
  float fine = hash1(pixel) + hash1(pixel + 7.13) - 1.0;
  float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
  color += fine * uGrain * (0.45 + 2.2 * luma * (1.0 - luma));

  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
