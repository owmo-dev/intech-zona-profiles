self:touch_x_min(0)
self:touch_y_min(0)
self:touch_x_max(127)
self:touch_y_max(127)

-- Request helper installation, not an animation tick. System setup may already have armed the timer.
XYMode = false
self:tim()

local id_a, id_b, switch, blocked
local held, missed, emptyPresses = {}, {}, 0

function XYStars(divisor, onset, reset)
  XYDivisor, XYPeak = divisor, onset
  for _, v in ipairs(XYLayers) do
    if v.x then XYPaint(v, reset) end
  end
end

self.touch_cb = function(_, id, event, x, y)
  local down = (event == 4 or event == 9) and not held[id] and not missed[id]
  if down and XYReturning then
    missed[id] = true
  elseif down then
    held[id] = true
    if not blocked then
      local v, gesture_tap = XYPick(id_a, id_b, x, y)
      emptyPresses = gesture_tap and emptyPresses + 1 or 0
      if v == XYA then id_a = id
      elseif v == XYB then id_b = id
      elseif not (id_a and (XYLinked or id_b)) then
        held[id], missed[id] = nil, true
      elseif not switch then
        switch, emptyPresses = id, 0
        XYMode()
      end
    end
  end

  local v = id == id_a and XYA or id == id_b and not XYLinked and XYB
  if v and (down or event == 1) then XYMove(v, x, y, down) end

  if event == 3 or event >= 5 then
    held[id], missed[id] = nil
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
    blocked = blocked and next(held)
  end
end

self.gesture1_cb = function(_, id, event)
  if event == 4 and XYLatch and emptyPresses >= 2 then
    XYMode()
    XYRelease()
    emptyPresses = 0
    for contact in next, held do missed[contact] = true end
    held, id_a, id_b, switch, blocked = {}
  end
end
