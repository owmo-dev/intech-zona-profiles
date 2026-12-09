if not XYLayers then
  function XYBrush(v, layer, colored)
    local tinted = {}
    local brush
    function v.color(r, g, b, clear)
      local peak = math.max(r, g, b)
      -- Mix one-third toward the brightest channel; custom dark colors stay dark.
      brush = function(address, ripple)
        if ripple then
          led_color(address, layer, (2 * r + peak) // 3, (2 * g + peak) // 3, (2 * b + peak) // 3, 1)
        else
          led_color(address, layer, r, g, b, 1)
        end
      end
      for cell = 0, GRID_LAST_CELL do
        local address = led_address_get(0, cell)
        brush(address, tinted[cell])
        if clear then led_animation_phase_rate_type(address, layer, 0, 0, 0) end
      end
    end
    function v.draw(cell, level)
      local address = led_address_get(0, cell)
      if colored and level > 0 and level == v.ink[cell] then
        local ripple = level < 255
        if ripple ~= tinted[cell] then
          tinted[cell] = ripple
          brush(address, ripple)
        end
      end
      if level ~= v.pixels[cell] then
        v.pixels[cell] = level > 0 and level or nil
        led_value(address, layer, level)
      end
    end
  end
  return
end

if not XYRendering then return end

if XYSync then XYSyncStep() end
local more = XYSync
for _, v in ipairs(XYLayers) do
  local changed
  for i = #v, 1, -1 do
    local wave = v[i]
    local previous = wave.radius
    if previous == RIPPLE_END then
      -- Only two slots: fill the hole with the other wave, if any.
      v[i] = v[#v]
      v[#v] = nil
      changed = true
    else
      wave.radius = math.min(RIPPLE_END, RIPPLE_START + (micros() - wave.start) // (250000 // RIPPLE_SPAN))
      changed = changed or previous ~= wave.radius
    end
  end
  if changed then XYPaint(v) end
  more = more or v[1]
  for cell, level in next, v.pixels do
    local baseline = v.ink[cell]
    if level > baseline then
      local faded = level * TRAIL_RETAIN // 100
      level = math.max(baseline, faded >= TRAIL_CUTOFF and faded or 0)
      v.draw(cell, level)
      more = more or level > baseline
    end
  end
end
if more then
  timer_start(0, FRAME_MS)
else
  XYRendering = nil
end
