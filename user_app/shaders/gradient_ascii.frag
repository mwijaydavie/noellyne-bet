#version 460 core
#include <flutter/runtime_effect.glsl>

// Ported from React Bits <GradientASCII /> (OKLab horizon/pinch/rise/eclipse field + film grain)
uniform vec2 uSize;
uniform float uTime;
uniform float uIntro;
uniform float uShape;
uniform float uSoftness;
uniform float uScale;
uniform float uFlow;
uniform float uGrain;
uniform float uFrame;
uniform float uGradientOp;
uniform float uLightMode;
uniform vec3 uC0;
uniform vec3 uC1;
uniform vec3 uC2;
uniform vec3 uC3;

out vec4 fragColor;

float hash12(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

vec2 hash22(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.103, 0.0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.xx + q.yz) * q.zy) * 2.0 - 1.0;
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float a = dot(hash22(i), f);
  float b = dot(hash22(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
  float c = dot(hash22(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
  float d = dot(hash22(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));
  return 0.5 + 0.5 * mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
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

vec3 horizonShape(vec2 p, float aspect, float time, out float order) {
  float span = 0.5 * max(aspect, 1.0);
  float x = p.x / span;
  float arch = -0.17 - 0.2 * x * x + 0.02 * sin(time * 0.6);
  float soft = mix(0.05, 0.22, uSoftness);
  float edge = p.y - arch;
  float rim = 0.38 * smoothstep(-soft, 0.42, edge);
  vec2 sun = vec2(0.08 * sin(time * 0.31) * span, 0.58);
  float spread = length((p - sun) / vec2(0.95 * span, 0.75));
  float sky = mix(0.55, 1.0, smoothstep(0.2, 0.95, spread));
  order = clamp(edge * 1.3, 0.0, 1.0);
  return vec3(rim, sky, smoothstep(0.18, 0.62, edge));
}

vec3 pinchShape(vec2 p, float aspect, float time, out float order) {
  float span = 0.5 * max(aspect, 0.75);
  float x = p.x / span;
  float sway = 0.02 * sin(x * 1.7 + time * 0.55);
  float breathe = 1.0 + 0.06 * sin(time * 0.8);
  float width = (0.13 + 0.22 * x * x) * breathe * mix(0.85, 1.2, uSoftness);
  float y = abs(p.y - sway) / width;
  float t = exp(-pow(y, 2.2)) * (0.42 + 0.58 * exp(-x * x * 1.8));
  order = clamp(abs(p.y - sway) * 2.4 + abs(x) * 0.3, 0.0, 1.0);
  return vec3(t, t, 0.0);
}

vec3 riseShape(vec2 p, float aspect, float time, out float order) {
  float wide = max(aspect, 0.9);
  vec2 center = vec2(0.05 * sin(time * 0.45) * wide, -0.7);
  vec2 radius = vec2(0.82 * wide, 0.64 * (1.0 + 0.04 * sin(time * 0.8)));
  float d = length((p - center) / radius);
  float soft = mix(0.6, 1.15, uSoftness);
  float t = clamp(pow(clamp(1.0 - d, 0.0, 1.0), soft) * 1.35, 0.0, 1.0);
  order = clamp((d - 0.2) * 1.3, 0.0, 1.0);
  return vec3(t, t, 0.0);
}

vec3 eclipseShape(vec2 p, float aspect, float time, out float order) {
  float fit = min(1.0, aspect * 1.25);
  float r = 0.23 * fit * (1.0 + 0.015 * sin(time * 0.9));
  float angle = atan(p.y, p.x);
  float rays = noise(vec2(cos(angle), sin(angle)) * 2.2 + time * 0.08) * 0.8 + 0.6;
  float d = length(p) - r;
  float reach = mix(0.07, 0.15, uSoftness) * rays * fit;
  float t = smoothstep(-0.006, 0.006 + 0.02 * uSoftness, d) * exp(-max(d, 0.0) / reach);
  order = clamp(d * 2.0, 0.0, 1.0);
  return vec3(t, t, 0.0);
}

vec4 tone(float t) {
  float x = smoothstep(0.3, 1.0, t) * 3.0;
  float idx = floor(x);
  float fr = fract(x);
  vec3 a = uC0;
  vec3 b = uC1;
  if (idx >= 2.0) {
    a = uC2; b = uC3;
  } else if (idx >= 1.0) {
    a = uC1; b = uC2;
  }
  return vec4(mix(a, b, fr), smoothstep(0.0, 0.38, t));
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 uv = vec2(px.x / max(uSize.x, 1.0), 1.0 - px.y / max(uSize.y, 1.0));
  float aspect = max(uSize.x, 1.0) / max(uSize.y, 1.0);
  vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
  vec2 q = p / max(uScale, 0.4);
  vec2 warp = vec2(
    noise(q * 1.6 + vec2(0.0, uTime * 0.3)),
    noise(q * 1.6 + vec2(4.3, -uTime * 0.24))
  ) - 0.5;
  q += warp * uFlow * (uShape > 2.5 ? 0.04 : 0.18);

  float order = 0.0;
  vec3 shape;
  if (uShape < 0.5) shape = horizonShape(q, aspect, uTime, order);
  else if (uShape < 1.5) shape = pinchShape(q, aspect, uTime, order);
  else if (uShape < 2.5) shape = riseShape(q, aspect, uTime, order);
  else shape = eclipseShape(q, aspect, uTime, order);

  float reveal = clamp((uIntro * 1.45 - order) / 0.45, 0.0, 1.0);
  reveal = reveal * reveal * (3.0 - 2.0 * reveal);

  vec2 t = clamp(shape.xy * mix(0.7, 1.0, reveal), 0.0, 1.0);
  vec4 mixed = mix(tone(t.x), tone(t.y), shape.z);
  vec3 color = encodeSrgb(labToRgb(mixed.rgb));
  float alpha = mixed.a * reveal * uGradientOp;

  float grain = (hash12(px + uFrame * vec2(17.0, 59.0)) + hash12(px * 1.31 + uFrame * 7.0) - 1.0) * uGrain;
  color = clamp(color + grain * (0.25 + alpha) * 0.5, 0.0, 1.0);
  alpha = clamp(alpha, 0.0, 1.0);

  // Premultiplied alpha output for Flutter Impeller/Skia
  fragColor = vec4(color * alpha, alpha);
}
