-- Frost the card while leaving the transparent, click-through surface clear.
-- Uses the desktop's existing Glassy blur settings.
hl.layer_rule({
  name = "dynamic-island-glass",
  match = { namespace = "^dynamic-island$" },
  blur = true,
  ignore_alpha = 0.3,
  no_anim = true,
})
