local abs = math.abs

function XYPaint(v)
  for cell = 0, GRID_LAST_CELL do
    local x, y = cell % GRID_SIDE, cell // GRID_SIDE
    local level = 0
    if v.x and (x == v.x or x == v.x + 1) and (y == v.y or y == v.y + 1) then
      level = 255
    else
      for _, wave in ipairs(v) do
        -- A one-LED annulus: squared distance lies between (r - 0.5)² and (r + 0.5)².
        local radius = wave.radius
        local dx, dy = x - wave.x, y - wave.y
        if abs(dx * dx + dy * dy - radius * radius - 0.25) < radius then
          level = math.max(level, 80 - (radius - RIPPLE_START) * 60 // RIPPLE_SPAN)
        end
      end
    end
    v.ink[cell] = level
    local previous = v.pixels[cell] or 0
    if level > previous then
      v.draw(cell, level)
    end
  end
  XYWake()
end

function XYPick(a, b, x, y)
  b = b or XYLinked -- A linked B has no independent pickup.
  if not XYLatch then return not a and XYA or not b and XYB end
  local da, db = XYA.distance(x, y), XYB.distance(x, y)
  if da and not a and (b or not db or da <= db) then return XYA end
  if not b and db then return XYB end
  return nil, not (da or db) -- Only empty space may start an exit tap.
end

function XYMove(v, x, y, first)
  v.rawX, v.rawY = x, y
  v.send(x, y, first)
  -- Each 16-value band selects one of eight adjacent LED pairs on that axis.
  x, y = x // 16, y // 16
  if first and not XYLatch then
    XYWave(v, x + 0.5, y + 0.5)
  end
  if first or x ~= v.x or y ~= v.y then
    v.x, v.y = x, y
    XYPaint(v)
  end
  if not XYLatch then XYMerge() end
end

function XYMerge()
  local a, b = XYA, XYB
  if b.x and a.distance(b.rawX, b.rawY) then
    if not XYLatch then XYTap() end
    XYLinked = true
    XYSync = 2
    b.x = nil
    XYPaint(b)
    XYWave(a, a.x + 0.5, a.y + 0.5)
    XYPaint(a)
  end
end
