self:touch_x_min(0)
self:touch_y_min(0)
self:touch_x_max(127)
self:touch_y_max(127)

local id_a, id_b, blocked
local held, ignored = {}, {}

self.touch_cb = function(_, id, event, x, y)
  local down = (event == 4 or event == 9) and not held[id] and not ignored[id]
  local up = event == 3 or event >= 5
  if down then
    if blocked then
      ignored[id] = true
    else
      held[id] = true
      local pick = XYPick(id_a, id_b, x, y)
      if pick == XYA then id_a = id elseif pick == XYB then id_b = id end
      if pick and not XYLatch then XYTap() end
    end
  end

  local v = id == id_a and XYA or id == id_b and not XYLinked and XYB
  if v and (down or event == 1) then XYMove(v, x, y, down) end

  -- In Momentary only a spare finger can tap; in Latch any finger can.
  local toggle
  if held[id] and (XYLatch or id_a and (XYLinked or id_b) and id ~= id_a and id ~= id_b) then
    toggle = XYTap(id, down, up, x, y)
  end

  if up then
    held[id], ignored[id] = nil
    if toggle then
      XYMode()
      if not XYLatch then
        for contact in next, held do ignored[contact] = true end
        held, id_a, id_b, blocked = {}
      end
    end
    if v and not XYLatch then XYTap() end
    if id == id_a then
      XYLift(XYA)
      if not XYLatch and id_b then XYLift(XYB) id_b = nil end
      id_a = nil
      blocked = not XYLatch
    elseif id == id_b then
      XYLift(XYB)
      id_b = nil
    end
    blocked = blocked and next(held)
  end
end
