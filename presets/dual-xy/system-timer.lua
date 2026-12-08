local abs = math.abs

function XYPaint(v)
  for cell = 0, 80 do
    local x, y = cell % 9, cell // 9
    local level = 0
    if v.x then
      local dist = abs(x - v.x) + abs(y - v.y)
      if dist <= 1 then
        level = 255 - 40 * dist
      elseif v.radius and abs(x - v.ox) + abs(y - v.oy) == v.radius then
        local crest = 204 - (v.radius - 2) * 164 // 14
        level = -crest
      end
    end
    v.ink[cell] = level
    if level ~= 0 and level ~= v.pixels[cell] then
      v.draw(cell, level)
    end
  end
  if not XYPhase then
    XYPhase = 0
    timer_start(0, 10)
  end
end

local function nearest(value)
  local eighths = (value * 64 + 63) // 127
  return (eighths + 4) // 8
end

function XYPick(a, b, x, y)
  if not XYLatch and not (a and b) then
    return not a and XYA or XYB
  end
  local da, db = XYA.pickupDistance(x, y), XYB.pickupDistance(x, y)
  if da and not a and (b or not db or da <= db) then return XYA end
  if db and not b then return XYB end
  return nil, not da and not db
end

function XYMove(v, x, y, first)
  v.send(x, 127 - y, first)
  x, y = nearest(x), nearest(y)
  if not first and x == v.x and y == v.y then return end
  v.x, v.y = x, y
  if first and not XYLatch then
    v.ox, v.oy, v.radius = x, y, 2
    XYPhase = nil
  end
  XYPaint(v)
end
