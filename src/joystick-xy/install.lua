-- Grid Editor page library. Add its Code Block after the stock touch zones.
return function(pad, left, top, size, zones)
  assert(size >= 3 and size <= 9 and size % 2 == 1 and left >= 0 and top >= 0
    and left % 1 == 0 and top % 1 == 0 and left + size <= 9 and top + size <= 9)
  pad:touch_x_min(0)
  pad:touch_y_min(0)
  pad:touch_x_max(1023)
  pad:touch_y_max(1023)
  local onTouch = touch(control(left, top, size, display(left, top, size), makeSenders))
  if not zones then pad.touch_cb = onTouch return end
  -- zona.touch normally drains the hardware queue. Let the firmware deliver
  -- each event to both handlers instead, so neither misses a queued release.
  local noQueue = {}
  pad.touch_cb = function(self, id, event, x, y, area)
    zones.touch(noQueue, id, event, x, y, area)
    onTouch(self, id, event, x, y)
  end
end
