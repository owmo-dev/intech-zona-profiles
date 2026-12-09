-- Coordinates use the same 0..1023 surface as Grid Editor's touch zones.
return function(left, top, size, draw, makeSenders)
  local function axis(cell)
    local lo = (cell * 1024 + 8) // 9
    local hi = ((cell + size) * 1024 + 8) // 9 - 1
    local span = hi - lo
    return function(raw)
      local position = math.max(lo, math.min(hi, raw))
      local signed = ((position - lo) * 508 + span) // (2 * span) - 127
      -- Ease the inner quarter into the Dual XY curve; drawing stays unscaled.
      local n = math.abs(signed)
      local magnitude = math.floor((n * n / (127 - n * (127 - n) / 63.5) + 0.5) * math.min(1, n * n / 1024))
      return (position * 9) // 1024 - cell, magnitude, signed > 0, position == raw
    end
  end
  local xAxis, yAxis = axis(left), axis(top)
  local function output(channel, cc)
    local previous = 0
    return function(value, force)
      if force or value ~= previous then midi_send(channel, 176, cc, value) end
      previous = value
    end
  end
  local sendX, sendY = makeSenders(output)
  local owner, centred
  return function(_, id, event, x, y)
    local claim = not owner and (event == 4 or event == 9)
    if not claim and id ~= owner then return end
    if claim or event == 1 then
      local col, xValue, right, insideX = xAxis(x)
      local row, yValue, down, insideY = yAxis(y)
      if claim then
        if not (insideX and insideY) then return end
        owner = id
      end
      local neutral = xValue == 0 and yValue == 0
      local force = claim or (neutral and not centred)
      sendX(right, xValue, force)
      sendY(not down, yValue, force)
      centred = neutral
      draw(col, row)
    end
    if event == 3 or event >= 5 then owner = nil end
  end
end
