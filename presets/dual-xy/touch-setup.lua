self:touch_x_min(0)
self:touch_y_min(0)
self:touch_x_max(127)
self:touch_y_max(127)

local id_a, id_b, switch, blocked
local held, missed = {}, {}
local emptyPresses = 0

self.touch_cb = function(_, id, event, x, y)
  local down = (event == 4 or event == 9) and not held[id] and not missed[id]
  if down then
    local v, outside = XYPick(id_a, id_b, x, y)
    emptyPresses = outside and emptyPresses + 1 or 0
    held[id] = true
    if not blocked then
      if not id_a or not id_b then
        if v == XYA then id_a = id
        elseif v == XYB then id_b = id
        else held[id], missed[id] = nil, true end
      elseif not switch then
        switch = id
        XYMode(not XYLatch, id_a, id_b)
      end
    end
  end

  if down or event == 1 then
    if id == id_a then XYMove(XYA, x, y, down)
    elseif id == id_b then XYMove(XYB, x, y, down) end
  end

  if event == 3 or event >= 5 then
    held[id], missed[id] = nil, nil
    if id == id_a then
      XYLift(XYA)
      if not XYLatch and id_b then
        XYLift(XYB)
        id_b = nil
      end
      id_a = nil
      blocked = not XYLatch
    elseif id == id_b then
      XYLift(XYB)
      id_b = nil
    elseif id == switch then
      switch = nil
    end
    if not next(held) then blocked = false end
  end
end

self.gesture1_cb = function(_, id, event)
  if event == 4 and XYLatch and emptyPresses >= 2 then
    XYMode(false, id_a, id_b)
    if not id_a then blocked, id_b = id_b, nil end
  end
end
