#version 460 core
#include <flutter/runtime_effect.glsl>

// Ultra-fast single-pass GPU Grainient (OKLab satin silk + film grain + touch stir/swirl).
// Optimized for 120Hz mobile Vulkan/Impeller: only 2 fast value-noise lookups per pixel.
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

float hash1(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash1(i);
  float b = hash1(i + vec2(1.0, 0.0));
  float c = hash1(i + vec2(0.0, 1.0));
  float d = hash1(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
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
  if (dot(uTouch.zw, uTouch.zw) > 0.00001) {
    vec2 d = p - uTouch.xy;
    p -= uTouch.zw * exp(-dot(d, d) / 0.055);
  }

  // Interactive tap swirl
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

  // Single-pass 2-sample smooth silk warp (6x faster than finite-difference 12-noise)
  vec2 q = p / max(uScale, 0.25) + vec2(-dir.y, dir.x) * uTime * 0.42;
  float n1 = vnoise(q * 1.15 + vec2(uTime * 0.14, uTime * 0.09)) - 0.5;
  float n2 = vnoise(q * 1.85 + vec2(3.7 - uTime * 0.10, 1.9 + n1 * 1.6)) - 0.5;
  vec2 w = p + vec2(n1 * 1.15 + n2 * 0.45, n2 * 1.05 - n1 * 0.45) * uFlow * uScale * settle;

  float raw = dot(w, dir) / max(extent, 0.001) + 0.5;
  float s = raw;
  if (uBands > 1.0) {
    s *= uBands;
    float cycle = floor(s);
    s = fract(s);
    if (mod(cycle, 2.0) > 0.5) s = 1.0 - s;
  }

  vec3 lab = sampleRamp(s);

  // Analytic satin silk sheen along the fold (0 extra noise evaluations!)
  if (uSilk > 0.001) {
    float fold = sin(3.14159265 * clamp(raw, 0.0, 1.0) * uBands) * (n1 - n2);
    lab = uC0 + (lab - uC0) * (1.0 + fold * uSilk * 0.85);
  }

  lab = mix(uC0, lab, smoothstep(0.0, 1.0, uReveal * 1.5 - length(uv - 0.5) * 0.6));
  lab.x = (lab.x - 0.55) * uContrast + 0.55;
  lab.yz *= uSaturation;

  vec3 color = encodeSrgb(labToRgb(lab));

  // Single-sample filmic grain weighted in midtones
  float fine = hash1(px + uFrame * vec2(17.0, 59.0)) - 0.5;
  float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
  color += fine * uGrain * 1.7 * (0.45 + 2.0 * luma * (1.0 - luma));

  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
