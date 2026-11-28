local rules, order = {}, {}
local monitor = hl.monitor
local runtime = os.getenv("XDG_RUNTIME_DIR") .. "/hypr/" .. os.getenv("HYPRLAND_INSTANCE_SIGNATURE")

-- Hyprland merges successive calls for the same selector and gives the last
-- matching selector priority. Capture the evaluated tables, including defaults
-- and user expressions, while the normal configuration runs.
hl.monitor = function(rule)
  monitor(rule)
  if type(rule) ~= "table" or type(rule.output) ~= "string" then return end
  local selector = rule.output
  local merged = rules[selector] or {}
  for key, value in pairs(rule) do merged[key] = value end
  rules[selector] = merged
  for i, existing in ipairs(order) do
    if existing == selector then table.remove(order, i); break end
  end
  order[#order + 1] = selector
end

local function base_rule(name, description)
  for index = #order, 1, -1 do
    local selector = order[index]
    local prefix = selector:match("^desc:%s*(.-)%s*$")
    if selector == name or (prefix and description:sub(1, #prefix) == prefix) then
      return rules[selector]
    end
  end
  return rules[""] or {}
end

return function(controller)
  hl.monitor = monitor

  -- The controller uses these base fields to size currently disabled outputs.
  local snapshot = io.open(runtime .. "/island-display-base.tmp", "wb")
  if snapshot then
    for _, selector in ipairs(order) do
      local rule = rules[selector]
      for _, key in ipairs({"output", "mode", "scale", "position", "transform", "disabled", "mirror"}) do
        snapshot:write(tostring(rule[key] == nil and "" or rule[key]), "\0")
      end
    end
    snapshot:close()
    os.rename(runtime .. "/island-display-base.tmp", runtime .. "/island-display-base")
  end

  -- The file is instance-scoped and written atomically by the controller.
  -- Reloading discards previous overlay rules before this function runs.
  local read = loadfile(runtime .. "/island-display-rules.lua", "t", {})
  if read then
    local ok, overlays = pcall(read)
    if ok then
      for _, overlay in ipairs(overlays) do
        local rule = {}
        for key, value in pairs(base_rule(overlay.name, overlay.description)) do rule[key] = value end
        rule.output = overlay.name
        if overlay.disabled ~= nil then rule.disabled = overlay.disabled end
        if overlay.position then rule.position = overlay.position end
        if overlay.transform then rule.transform = overlay.transform end
        -- A refresh edit supplies the current resolution with a new rate.
        if overlay.mode then rule.mode = overlay.mode end
        monitor(rule)
      end
    end
  end

  local function start()
    -- Start outside Quickshell so a compositor output removal or shell restart
    -- can't interrupt the confirmation timer. The instance lock deduplicates reloads.
    hl.exec_cmd("python3 " .. controller .. " serve")
  end
  hl.on("hyprland.start", start)
  hl.on("config.reloaded", start)
end
