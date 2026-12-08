if XYA and XYB and XYTicking then
  local function decay(level)
    local next_level = level < 0 and -level // 3 or level * TRAIL_RETAIN // 100
    return next_level >= TRAIL_CUTOFF and next_level or 0
  end
  XYPhase = (XYPhase + 1) % 3
  local fade = XYPhase == 0
  local more = not fade
  if fade and XYWhite > 0 then
    XYWhite = decay(XYWhite)
    for cell = 0, 80 do
      local level = XYWhite
      if XYLatch and (cell < 9 or cell >= 72 or cell % 9 == 0 or cell % 9 == 8) then
        level = math.max(level, 40)
      end
      led_value(led_address_get(0, cell), 0, level)
    end
    more = XYWhite > 0
  end
  for _, v in ipairs({XYA, XYB}) do
    if v.radius then
      local edge = math.max(v.ox, 8 - v.ox) + math.max(v.oy, 8 - v.oy)
      v.radius = v.radius < edge and v.radius + 1 or nil
      XYPaint(v)
      more = more or v.radius
    end
    for cell = 0, 80 do
      local level = v.pixels[cell]
      if v.ink[cell] == 0 and (level < 0 or fade and level > 0) then
        level = decay(level)
        v.pixels[cell] = level
        led_value(led_address_get(0, cell), v.layer, level)
        more = more or level > 0
      end
    end
  end
  XYTicking = more
  if more then timer_start(0, 10) end
end
