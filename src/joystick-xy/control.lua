-- Coordinates use the same 0..1023 surface as Grid Editor's touch zones.
return function(left, top, size, draw, direction)
  local function axis(cell)
    local lo = (cell * 1024 + 8) // 9
    local hi = ((cell + size) * 1024 + 8) // 9 - 1
    local held = (lo + hi) / 2
    return function(raw, probe)
      if probe then
        if raw < lo or raw > hi then return 1024^2 end
        return (raw - held)^2
      end
      held = math.max(lo, math.min(hi, raw))
      local span = hi - lo
      local signed = ((held - lo) * 508 + span) // (2 * span) - 127
      -- Ease the inner quarter into the Dual XY curve; pickup and drawing stay unscaled.
      local n = math.abs(signed)
      local magnitude = math.floor((n * n / (127 - n * (127 - n) / 63.5) + 0.5) * math.min(1, n * n / 1024))
      return (held * 9) // 1024 - cell, magnitude, signed > 0
    end
  end
  local xAxis, yAxis = axis(left), axis(top)
  local sendX = direction(RIGHT_CH, RIGHT_CC, LEFT_CH, LEFT_CC)
  local sendY = direction(DOWN_CH, DOWN_CC, UP_CH, UP_CC)
  local owner, centred
  draw(size // 2, size // 2)
  return function(_, id, event, x, y)
    local claim = not owner and (event == 4 or event == 9)
    if claim then
      if xAxis(x, true) + yAxis(y, true) > PICKUP_SQUARED then return end
      owner = id
    end
    if id ~= owner then return end
    if claim or event == 1 then
      local col, xValue, right = xAxis(x)
      local row, yValue, down = yAxis(y)
      local neutral = xValue == 0 and yValue == 0
      local force = claim or (neutral and not centred)
      sendX(right, xValue, force)
      sendY(down, yValue, force)
      centred = neutral
      draw(col, row)
    end
    if event == 3 or event >= 5 then owner = nil end
  end
end
