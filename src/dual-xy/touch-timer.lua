if not XYPhase then return end

XYPhase = (XYPhase + 1) % 4
local motion = XYPhase ~= 2
local fade = XYPhase % 2 == 0
if XYSync and motion then
  XYB.send(XYA.rawX, XYA.rawY, false, XYSync == 2)
  XYSync = XYSync == 2 and 1
end
local more = not fade or XYSync
for _, v in ipairs(XYLayers) do
  if motion then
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
  end
  more = more or v[1]
  if fade then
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
end
if more then XYWake(true) else XYPhase = nil end
