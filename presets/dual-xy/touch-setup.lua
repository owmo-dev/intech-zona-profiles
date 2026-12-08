self:touch_x_min(0)
self:touch_y_min(0)
self:touch_x_max(127)
self:touch_y_max(127)

local id_a, id_b, switch, blocked
local held = {}

local function lift(v)
  if XYLatch then return end
  v.send(0, 0)
  v.x, v.radius = nil, nil
  XYPaint(v)
end

self.touch_cb = function(_, id, event, x, y)
  local down = (event == 4 or event == 9) and not held[id]
  if down then
    held[id] = true
    if not blocked then
      if not id_a and (id_b or not XYLatch or XYClosestIsA(x, y)) then
        id_a = id
      elseif not id_b then id_b = id
      elseif not switch then
        switch = id
        XYMode(not XYLatch)
      end
    end
  end

  if down or event == 1 then
    if id == id_a then XYMove(XYA, x, y, down)
    elseif id == id_b then XYMove(XYB, x, y, down) end
  end

  if event == 3 or event >= 5 then
    held[id] = nil
    if id == id_a then
      lift(XYA)
      if not XYLatch and id_b then
        lift(XYB)
        id_b = nil
      end
      id_a = nil
      blocked = not XYLatch
    elseif id == id_b then
      lift(XYB)
      id_b = nil
    elseif id == switch then
      switch = nil
    end
    if not next(held) then blocked = false end
  end
end
