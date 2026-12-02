-- Hyprland layer rule for Dynamic Island's Wayland overlay namespace.
-- Frost the card while leaving the transparent, click-through surface clear.
-- Uses the desktop's existing Glassy blur settings (ignore_alpha skips low-alpha areas, no_anim disables compositor fade).
hl.layer_rule({
  name = "dynamic-island-glass",
  match = { namespace = "^dynamic-island$" },
  blur = true,
  ignore_alpha = 0.3,
  no_anim = true,
})
