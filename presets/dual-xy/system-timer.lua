local abs = math.abs

function XYPaint(v, reset)
  for cell = 0, 80 do
    local x, y = cell % 9, cell // 9
    local level = 0
    local dist = v.x and (abs(x - v.x) + abs(y - v.y)) or 2 -- Outside the five-pixel star.
    if dist <= 1 then
      level = (255 - 40 * dist) // XYDivisor
    elseif v.radius and abs(x - v.ox) + abs(y - v.oy) == v.radius then
      level = 204 - (v.radius - 2) * 164 // 14
    end
    v.ink[cell] = level
    local previous = v.pixels[cell] or 0
    -- When a beat ends, decay to the playing brightness rather than snapping down.
    if level > previous or (reset or XYDivisor == 1 or dist > 1) and level > 0 and level < previous then
      v.draw(cell, level)
    end
  end
  XYWake()
end

function XYPick(a, b, x, y)
  if not XYLatch then return not a and XYA or not b and XYB end
  local da, db = XYA.distance(x, y, PICKUP_SQUARED), XYB.distance(x, y, PICKUP_SQUARED)
  if da and not a and (b or not db or da <= db) then return XYA end
  if not b and (db or XYLinked and a) then return XYB, not da and not db end
  return nil, not da and not db
end

function XYMove(v, x, y, first)
  v.rawX, v.rawY = x, y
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
  if not XYLatch and not XYReturning then XYMerge(MOMENTARY_MERGE_LIMIT) end
end

function XYMerge(limit)
  local a, b = XYA, XYB
  if b.x and a.distance(b.rawX, b.rawY, limit) then
    XYLinked = true
    XYSync = 2
    b.x = nil
    XYPaint(b)
    XYWave(a, a.x, a.y)
    XYPaint(a)
  end
end
