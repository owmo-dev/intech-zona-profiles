if not XYRendering then return end

if XYSync then
  local x, y = XYA.rawX, XYA.rawY
  if XYSync == 2 then x, y = (XYB.rawX + x) // 2, (XYB.rawY + y) // 2 end
  XYB.send(x, y)
  XYSync = XYSync == 2 and 1
end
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
