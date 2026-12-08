-- Touch Setup calls the timer once to install the helpers.
if XYMode == false or not XYPhase then
  function XYMode()
    XYLatch = not XYLatch
    for cell = 0, GRID_LAST_CELL do
      XYWhite.ink[cell] = XYLatch and (cell < GRID_SIDE or cell >= GRID_LAST_ROW_START or
        cell % GRID_SIDE == 0 or cell % GRID_SIDE == GRID_LAST_AXIS) and 20 or 0
      XYWhite.draw(cell, 255)
    end
    XYWake()
  end

  return
end

XYPhase = (XYPhase + 1) % 4
local motion = XYPhase ~= 2
local fade = XYPhase % 2 == 0
if XYSync and motion then
  XYB.send(XYA.rawX, XYA.rawY, false, XYSync == 2)
  XYSync = XYSync == 2 and 1
end
if XYPeak and micros() - XYPeak >= XYBeat * 2500 then XYStars(2) end
local more, n, d = not fade or XYSync or XYPeak
if motion and XYReturning then n, d = XYReturning() end
for _, v in ipairs(XYLayers) do
  if n and v.x then
    local x, y = v.rawX, 127 - v.rawY
    XYMove(v, (x * n + d - 1) // d, 127 - (y * n + d - 1) // d)
    if n == 0 then XYLift(v) end
  end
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
        wave.radius = math.min(RIPPLE_END, RIPPLE_START + (micros() - wave.start) // wave.interval)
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
if n == 0 then XYReturning = nil end
if more or XYReturning then XYWake(true) else XYPhase = nil end
