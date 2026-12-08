XYLayers, XYPhase, XYLatch, XYLinked, XYSync = nil
self:map()
self:tim()

-- Timer events at 10, 15, 20 and 30 ms serve both cadences without idle ticks.
function XYWake(rearm)
  if rearm or not XYPhase then
    XYPhase = XYPhase or 0
    timer_start(0, XYPhase % 3 == 0 and 10 or 5)
  end
end

-- Round toward zero near the bottom; resume nearest-value rounding from raw 32 up.
local function curve(value)
  -- The denominator is (value² + (127 - value)²) / 127, expanded for the slot budget.
  return math.floor(value * value / (127 - value * (127 - value) / 63.5) + math.min(value, 32) / 64)
end

local function voice(layer, red, green, blue, x_channel, x_cc, y_channel, y_cc, top_x)
  local v = {pixels = {}, ink = {}}
  function v.color(r, g, b, clear)
    for cell = 0, GRID_LAST_CELL do
      local address = led_address_get(0, cell)
      led_color(address, layer, r, g, b, 1)
      if clear then led_animation_phase_rate_type(address, layer, 0, 0, 0) end
    end
  end
  v.color(red, green, blue, 1)
  function v.draw(cell, level)
    v.pixels[cell] = level > 0 and level or nil -- Dark cells need no more fade ticks.
    led_value(led_address_get(0, cell), layer, level)
  end
  if top_x then -- Only A and B have MIDI mappings and startup ripples.
    XYWave(v, top_x, 0)
    XYWave(v, GRID_LAST_AXIS - top_x, GRID_LAST_AXIS)
    XYPaint(v)
    function v.distance(x, y)
      if v.x then
        local squared = (x - v.rawX)^2 + (y - v.rawY)^2
        return squared <= PROXIMITY_SQUARED and squared
      end
    end
    local last_x, last_y
    function v.send(x, y, first, halfway)
      if halfway then x, y = (v.rawX + x) // 2, (v.rawY + y) // 2 end
      local out_x, out_y = curve(x), curve(127 - y)
      if first or out_x ~= last_x then midi_send(x_channel, 176, x_cc, out_x) end
      if first or out_y ~= last_y then midi_send(y_channel, 176, y_cc, out_y) end
      last_x, last_y = out_x, out_y
      if XYLinked and layer == 1 then
        XYSync = nil
        XYB.send(x, y, first)
      end
    end
  end
  return v
end

XYWhite = voice(0, 255, 255, 255)
XYA = voice(1, A_RED, A_GREEN, A_BLUE, A_X_CH, A_X_CC, A_Y_CH, A_Y_CC, GRID_LAST_AXIS)
XYB = voice(2, B_RED, B_GREEN, B_BLUE, B_X_CH, B_X_CC, B_Y_CH, B_Y_CC, 0)
XYLayers = {XYA, XYB, XYWhite}
