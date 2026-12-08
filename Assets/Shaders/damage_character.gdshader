shader_type spatial;
render_mode unshaded, depth_draw_never;

instance uniform float damage_amount : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D placement_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_noise : filter_linear_mipmap, repeat_enable;
uniform float placement_scale : hint_range(0.1, 8.0, 0.05) = 1.0;
uniform float detail_scale : hint_range(0.1, 8.0, 0.05) = 1.0;
uniform float detail_strength : hint_range(0.0, 0.5, 0.01) = 0.22;

uniform vec4 wound_color : source_color = vec4(0.4, 0.113725, 0.105882, 0.88);
uniform vec4 stain_color : source_color = vec4(0.639216, 0.243137, 0.207843, 0.48);
// Upper threshold of the UV noise mask, not an exact percentage of mesh surface.
uniform float max_coverage : hint_range(0.0, 1.0, 0.01) = 0.53;
uniform float wound_inset : hint_range(0.0, 0.3, 0.01) = 0.10;
uniform float edge_softness : hint_range(0.001, 0.15, 0.001) = 0.04;

void fragment() {
  float damage = clamp(damage_amount, 0.0, 1.0);
  if (damage <= 0.0 || max_coverage <= 0.0) {
    discard;
  }

  float placement = texture(placement_noise, UV * placement_scale).r;
  float detail = texture(detail_noise, UV * detail_scale).r - 0.5;
  // Fine noise breaks up the edges without moving the wound as it grows.
  float field = clamp(placement + detail * detail_strength, 0.0, 1.0);
  float stain_threshold = mix(min(0.2, max_coverage * 0.5), max_coverage, damage);
  float wound_threshold = stain_threshold - wound_inset;
  float stain_mask = 1.0 - smoothstep(stain_threshold - edge_softness, stain_threshold, field);
  float wound_mask = 1.0 - smoothstep(wound_threshold - edge_softness, wound_threshold, field);

  float wound_alpha = wound_color.a * wound_mask;
  float stain_alpha = stain_color.a * stain_mask * (1.0 - wound_alpha);
  float alpha = wound_alpha + stain_alpha;
  ALBEDO = (wound_color.rgb * wound_alpha + stain_color.rgb * stain_alpha) / max(alpha, 0.0001);
  ALPHA = alpha * smoothstep(0.0, 0.15, damage);
}
