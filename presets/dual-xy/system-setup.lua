self:tim()
XYLatch, XYPhase, XYWhite = false, nil, 0

local function voice(layer, red, green, blue, x_channel, x_cc, y_channel, y_cc)
  local v = {pixels = {}, ink = {}}
  local last_x, last_y = 0, 0
  for cell = 0, 80 do
    local led = led_address_get(0, cell)
    led_color(led, layer, red, green, blue, 1)
    led_animation_phase_rate_type(led, layer, 0, 0, 0)
    if layer == 1 then led_value(led, 0, 0) end
    v.pixels[cell] = 0
  end
  v.draw = function(cell, level)
    v.pixels[cell] = level
    led_value(led_address_get(0, cell), layer, math.abs(level))
  end
  v.pickupDistance = function(x, y)
    local dx, dy = x - last_x, 127 - y - last_y
    local squared = dx * dx + dy * dy
    if squared <= PICKUP_SQUARED then return squared end
  end
  v.send = function(x, y, first)
    if first or x ~= last_x then midi_send(x_channel, 176, x_cc, x) end
    if first or y ~= last_y then midi_send(y_channel, 176, y_cc, y) end
    last_x, last_y = x, y
  end
  return v
end

XYA = voice(1, 0, 160, 220, A_X_CH, A_X_CC, A_Y_CH, A_Y_CC)
XYB = voice(2, 220, 100, 0, B_X_CH, B_X_CC, B_Y_CH, B_Y_CC)

function XYMode(on, a, b)
  XYLatch = on
  XYWhite = 255
  for cell = 0, 80 do
    local led = led_address_get(0, cell)
    led_color(led, 0, 255, 255, 255, 1)
    led_animation_phase_rate_type(led, 0, 255, 0, 0)
  end
  for _, v in ipairs({XYA, XYB}) do
    v.radius = nil
    if not on and (not a or (v == XYB and not b)) then XYLift(v) else XYPaint(v) end
  end
end

function XYLift(v)
  if XYLatch then return end
  v.send(0, 0)
  v.x, v.radius = nil, nil
  XYPaint(v)
end
