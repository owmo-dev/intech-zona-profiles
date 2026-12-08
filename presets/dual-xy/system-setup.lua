XYDivisor, XYBeat, XYWhite, XYLatch, XYPhase, XYLinked, XYReturning, XYSync, XYPeak = 1
self:map()
self:tim()

local function voice(layer, red, green, blue, x_channel, x_cc, y_channel, y_cc)
  local v = {pixels = {}, ink = {}}
  local last_x, last_y = 0, 127
  v.color = function(r, g, b)
    for cell = 0, 80 do
      led_color(led_address_get(0, cell), layer, r, g, b, 1)
    end
  end
  v.color(red, green, blue)
  for cell = 0, 80 do
    led_animation_phase_rate_type(led_address_get(0, cell), layer, 0, 0, 0)
  end
  v.draw = function(cell, level)
    v.pixels[cell] = level > 0 and level or nil -- Dark cells need no more fade ticks.
    led_value(led_address_get(0, cell), layer, level)
  end
  if layer == 0 then return v end -- The white layer draws but has no MIDI voice.
  v.distance = function(x, y, limit)
    if v.x then
      local dx, dy = x - v.rawX, y - v.rawY
      local squared = dx * dx + dy * dy
      if squared <= limit then return squared end
    end
  end
  v.send = function(x, y, first, halfway)
    if halfway then x, y = (v.rawX + x) // 2, (v.rawY + y) // 2 end
    if first or x ~= last_x then midi_send(x_channel, 176, x_cc, x) end
    if first or y ~= last_y then midi_send(y_channel, 176, y_cc, 127 - y) end
    last_x, last_y = x, y
    if XYLinked and layer == 1 then
      XYSync = nil
      XYB.send(x, y, first)
    end
  end
  return v
end

XYWhite = voice(0, 255, 255, 255)
XYA = voice(1, 0, 160, 220, A_X_CH, A_X_CC, A_Y_CH, A_Y_CC)
XYB = voice(2, 220, 100, 0, B_X_CH, B_X_CC, B_Y_CH, B_Y_CC)
XYLayers = {XYA, XYB, XYWhite}

function XYLift(v)
  if XYLatch then
    XYMerge(LATCH_MERGE_LIMIT)
  elseif v.x then
    v.send(0, 127)
    XYLinked, v.x = nil
    XYPaint(v)
  end
end

-- Timer events at 10, 15, 20 and 30 ms serve both cadences without idle ticks.
function XYWake(rearm)
  if rearm or not XYPhase then
    XYPhase = XYPhase or 0
    timer_start(0, XYPhase % 3 == 0 and 10 or 5)
  end
end
