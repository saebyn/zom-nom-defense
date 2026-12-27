shader_type spatial;

uniform vec4 base_color : source_color = vec4(0.44, 0.61, 0.27, 1.0);
uniform float contrast : hint_range(0.0, 2.0, 0.01) = 1.0;
// Frequencies are in noise cells per world metre.
uniform float patch_frequency : hint_range(0.01, 2.0, 0.01) = 0.27;
uniform float detail_frequency : hint_range(0.01, 4.0, 0.01) = 1.2;
uniform float detail_weight : hint_range(0.0, 1.0, 0.01) = 0.3;

varying vec2 ground_xz;
varying flat vec3 base_srgb;

// The six colours are spaced evenly in sRGB. In linear renderers Godot
// converts source_color on upload, so undo that once per vertex.
vec3 to_srgb(vec3 color) {
  return mix(12.92 * color, 1.055 * pow(color, vec3(1.0 / 2.4)) - 0.055,
      step(vec3(0.0031308), color));
}

vec3 to_linear(vec3 color) {
  return mix(color / 12.92, pow((color + 0.055) / 1.055, vec3(2.4)),
      step(vec3(0.04045), color));
}

void vertex() {
  // Keep the pattern continuous across adjacent or rotated ground meshes.
  ground_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
  base_srgb = OUTPUT_IS_SRGB ? base_color.rgb : to_srgb(base_color.rgb);
}

float corner_value(vec2 cell) {
  vec3 p = fract(cell.xyx * vec3(0.1031, 0.11369, 0.13787));
  p += dot(p, p.yzx + 19.19);
  return fract((p.x + p.y) * p.z);
}

float value_noise(vec2 position) {
  vec2 cell = floor(position);
  vec2 weight = smoothstep(vec2(0.0), vec2(1.0), fract(position));
  float top = mix(corner_value(cell), corner_value(cell + vec2(1.0, 0.0)), weight.x);
  float bottom = mix(corner_value(cell + vec2(0.0, 1.0)), corner_value(cell + vec2(1.0)), weight.x);
  return mix(top, bottom, weight.y);
}

void fragment() {
  float patches = value_noise(ground_xz * patch_frequency);
  float detail = value_noise(ground_xz * detail_frequency);
  float band = floor(6.0 * mix(patches, detail, detail_weight)) - 2.5;
  vec3 color = clamp(base_srgb + vec3(0.018, 0.035, 0.02) * band * contrast, 0.0, 1.0);
  ALBEDO = OUTPUT_IS_SRGB ? color : to_linear(color);
  ROUGHNESS = 1.0;
  SPECULAR = 0.0;
}
