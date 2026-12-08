-- Touch Setup calls the timer once to install the helpers.
if not XYPhase then
  function XYMode()
    XYLatch = not XYLatch
    local white = XYWhite
    for cell = 0, 80 do
      local edge = cell < 9 or cell >= 72 or cell % 9 == 0 or cell % 9 == 8
      white.ink[cell] = XYLatch and edge and 20 or 0
      white.draw(cell, 255)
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
local function decay(level)
  local next_level = level * TRAIL_RETAIN // 100
  return next_level >= TRAIL_CUTOFF and next_level or 0
end
if XYPeak and micros() - XYPeak >= XYBeat * 2500 then XYStars(2) end
local more = not fade or XYSync or XYPeak
local n, d
if motion and XYReturning then n, d = XYReturning() end
for _, v in ipairs(XYLayers) do
  if n and v.x then
    local x, y = v.fromX, 127 - v.fromY
    XYMove(v, (x * n + d - 1) // d, 127 - (y * n + d - 1) // d)
    if n == 0 then XYLift(v) end
  end
  if motion and v.radius then
    local radius = v.radius < 16 and math.min(16, 2 + (micros() - v.start) // v.interval) or nil
    if radius ~= v.radius then
      v.radius = radius
      XYPaint(v)
    end
  end
  more = more or v.radius
  if fade then
    for cell, level in next, v.pixels do
      local baseline = v.ink[cell]
      if level > baseline then
        level = math.max(baseline, decay(level))
        v.draw(cell, level)
        more = more or level > baseline
      end
    end
  end
end
if n == 0 then XYReturning = nil end
if more or XYReturning then XYWake(true) else XYPhase = nil end
