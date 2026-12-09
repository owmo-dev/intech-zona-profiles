XYLayers, XYRendering, XYLatch, XYLinked, XYSync = nil
self:map()
self:tim()
ele[0]:tim() -- Install the LED brush before drawing the startup ripples.

-- Only start an idle renderer. Input must not replace an outstanding frame.
function XYWake()
  if not XYRendering then
    XYRendering = true
    timer_start(0, FRAME_MS)
  end
end

function XYSyncStep()
  local x, y = XYA.rawX, XYA.rawY
  if XYSync == 2 then x, y = (XYB.rawX + x) // 2, (XYB.rawY + y) // 2 end
  XYB.send(x, y)
  XYSync = XYSync == 2 and 1
end

-- Round toward zero near the bottom; resume nearest-value rounding from raw 32 up.
local function curve(value)
  -- The denominator is (value² + (127 - value)²) / 127, expanded for the slot budget.
  return math.floor(value * value / (127 - value * (127 - value) / 63.5) + math.min(value, 32) / 64)
end

local function voice(layer, red, green, blue, x_channel, x_cc, y_channel, y_cc, top_x)
  local v = {pixels = {}, ink = {}}
  XYBrush(v, layer, top_x)
  v.color(red, green, blue, 1)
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
    function v.send(x, y, first)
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
