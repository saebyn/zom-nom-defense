shader_type spatial;
render_mode unshaded, depth_draw_never;

instance uniform float damage_amount : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D placement_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D fracture_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float placement_scale : hint_range(0.1, 8.0, 0.05) = 1.0;
uniform float fracture_scale : hint_range(0.1, 8.0, 0.05) = 1.0;

uniform vec4 fracture_color : source_color = vec4(0.223529, 0.211765, 0.2, 0.9);
uniform float initial_fracture_width : hint_range(0.0, 0.25, 0.001) = 0.03;
uniform float max_fracture_width : hint_range(0.0, 0.35, 0.001) = 0.115;
uniform float fracture_softness : hint_range(0.001, 0.15, 0.001) = 0.022;
uniform float placement_softness : hint_range(0.001, 0.2, 0.001) = 0.06;

uniform vec4 exposed_color : source_color = vec4(0.721569, 0.682353, 0.6, 0.82);
uniform float exposure_start : hint_range(0.0, 1.0, 0.01) = 0.45;
uniform float exposure_full : hint_range(0.0, 1.0, 0.01) = 0.85;
uniform float chip_width : hint_range(0.0, 0.4, 0.001) = 0.17;

void fragment() {
  float damage = clamp(damage_amount, 0.0, 1.0);
  if (damage <= 0.0) {
    discard;
  }

  float placement = texture(placement_noise, UV * placement_scale).r;
  float reveal = mix(0.2, 0.86, damage);
  float coverage = 1.0 - smoothstep(reveal - placement_softness, reveal + placement_softness, placement);

  // Distance2 Sub is lowest near the boundaries where the two nearest cell distances agree.
  float edge_distance = texture(fracture_noise, UV * fracture_scale).r;
  float width = mix(initial_fracture_width, max(initial_fracture_width, max_fracture_width), damage);
  float fracture_mask = 1.0 - smoothstep(width, width + fracture_softness, edge_distance);

  // Widen the chipped rim more in the regions that fractured first.
  float exposure = smoothstep(exposure_start, max(exposure_start + 0.001, exposure_full), damage);
  float rim_width = width + chip_width * exposure * mix(0.3, 1.0, 1.0 - placement);
  float rim_mask = 1.0 - smoothstep(rim_width, rim_width + fracture_softness, edge_distance);

  // Composite the dark fracture over the exposed material, then blend over the base surface.
  float fracture_alpha = fracture_color.a * fracture_mask;
  float exposed_alpha = exposed_color.a * rim_mask * exposure * (1.0 - fracture_alpha);
  float alpha = fracture_alpha + exposed_alpha;
  ALBEDO = (fracture_color.rgb * fracture_alpha + exposed_color.rgb * exposed_alpha) / max(alpha, 0.0001);
  ALPHA = alpha * coverage * smoothstep(0.0, 0.15, damage);
}
