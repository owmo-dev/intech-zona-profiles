local abs = math.abs

function XYPaint(v, reset)
  for cell = 0, GRID_LAST_CELL do
    local x, y = cell % GRID_SIDE, cell // GRID_SIDE
    local level = 0
    local dist = v.x and (abs(x - v.x) + abs(y - v.y)) or 2 -- Outside the five-pixel star.
    if dist <= 1 then
      level = (255 - 40 * dist) // XYDivisor
    else
      for _, wave in ipairs(v) do
        if abs(x - wave.x) + abs(y - wave.y) == wave.radius then
          level = math.max(level, 80 - (wave.radius - RIPPLE_START) * 60 // RIPPLE_SPAN)
        end
      end
    end
    v.ink[cell] = level
    local previous = v.pixels[cell] or 0
    -- When a beat ends, decay to the playing brightness rather than snapping down.
    if level > previous or dist <= 1 and (reset or XYDivisor == 1) and level < previous then
      v.draw(cell, level)
    end
  end
  XYWake(reset)
end

function XYPick(a, b, x, y)
  b = b or XYLinked -- A linked B has no independent pickup.
  if not XYLatch then return not a and XYA or not b and XYB end
  local da, db = XYA.distance(x, y), XYB.distance(x, y)
  if da and not a and (b or not db or da <= db) then return XYA end
  if not b and db then return XYB end
  return nil, not (da or db)
end

function XYMove(v, x, y, first)
  -- During the glide, keep the last touch as its fixed origin.
  if not XYReturning then v.rawX, v.rawY = x, y end
  v.send(x, y, first)
  x, y = (x + 9) // 16, (y + 9) // 16
  if first and not XYLatch then
    XYWave(v, x, y)
    XYWake(true) -- Recover a dropped timer without restarting other layers’ fades.
  end
  if first or x ~= v.x or y ~= v.y then
    v.x, v.y = x, y
    XYPaint(v)
  end
  if not XYLatch and not XYReturning then XYMerge() end
end

function XYMerge()
  local a, b = XYA, XYB
  if b.x and a.distance(b.rawX, b.rawY) then
    XYLinked = true
    XYSync = 2
    b.x = nil
    XYPaint(b)
    XYWave(a, a.x, a.y)
    XYPaint(a)
  end
end
