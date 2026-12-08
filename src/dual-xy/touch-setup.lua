self:touch_x_min(0)
self:touch_y_min(0)
self:touch_x_max(127)
self:touch_y_max(127)

local id_a, id_b, blocked
local held, ignored = {}, {}

self.touch_cb = function(_, id, event, x, y)
  local down = (event == 4 or event == 9) and not held[id] and not ignored[id]
  local up = event == 3 or event >= 5
  local can_tap = true
  if down then
    if blocked then
      ignored[id] = true
    else
      held[id] = true
      local pick, empty = XYPick(id_a, id_b, x, y)
      if pick == XYA then id_a = id elseif pick == XYB then id_b = id end
      if pick or XYLatch and not empty then
        XYTap()
        can_tap = false
      end
    end
  end

  local v = id == id_a and XYA or id == id_b and not XYLinked and XYB
  if v and (down or event == 1) then XYMove(v, x, y, down) end

  -- Enter with a spare finger; exit only with two empty-space taps.
  local toggle
  if can_tap and held[id] and (XYLatch or id_a and (XYLinked or id_b) and id ~= id_a and id ~= id_b) then
    toggle = XYTap(id, down, up, x, y)
  end

  if up then
    held[id], ignored[id] = nil
    if toggle then
      if XYLatch then
        -- The tapping finger just lifted; a linked B contact never owns a control.
        if id == id_a then id_a = nil end
        if id == id_b or XYLinked then id_b = nil end
        for contact in next, held do
          if contact ~= id_a and contact ~= id_b then
            held[contact], ignored[contact] = nil, true
          end
        end
      end
      XYMode(id_a, id_b)
      return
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
